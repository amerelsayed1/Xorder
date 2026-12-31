import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/domain/models/order_type_config.dart';
import 'package:shared_module/features/start/start_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// When the till cannot open its database, the person at the counter sees a
/// sentence, not an exception.
///
/// Found on the real till: after its database was deleted the start screen
/// printed `PosDbException(missingDatabase): Severity.fatal 3D000: database
/// "demo_cashier_db" does not exist` in the middle of a black screen, with no
/// way to try again. A business hits the same thing after a disk fault or a
/// reset database server, and cannot be expected to read that.
void main() {
  const en = EnStrings();
  const ar = ArStrings();

  const deployment = DeploymentConfig(
    mode: DeploymentMode.offline,
    databaseName: 'demo_cashier_db',
    databaseUser: 'pos_till',
    databasePort: 5432,
  );

  Widget screen(ProviderContainer container, {bool arabic = false}) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(),
          locale: arabic ? const Locale('ar') : null,
          localizationsDelegates: const [
            AppLocalizations(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: StartScreen(
            onStart: () {},
            onManageLicence: () {},
            onManage: (_) {},
          ),
        ),
      );

  late int attempts;

  Future<void> pump(
    WidgetTester tester, {
    required Object error,
    bool arabic = false,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    attempts = 0;

    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        sessionProvider.overrideWith((ref) async {
          attempts++;
          throw error;
        }),
      ],
    );
    addTearDown(container.dispose);
    container.read(deploymentProvider.notifier).apply(deployment);

    await tester.pumpWidget(screen(container, arabic: arabic));
    await tester.pumpAndSettle();
  }

  PosDbException db(PosDbFailure failure) => PosDbException(
    failure,
    'Severity.fatal 3D000: database "demo_cashier_db" does not exist',
  );

  group('a database that is not there', () {
    testWidgets('says so in a sentence, naming the database', (tester) async {
      await pump(tester, error: db(PosDbFailure.missingDatabase));

      expect(find.text(en.dbUnavailableTitle), findsOneWidget);
      expect(
        find.text(en.dbUnavailableMissing('demo_cashier_db')),
        findsOneWidget,
      );
    });

    testWidgets('shows no exception text outside the support line', (
      tester,
    ) async {
      await pump(tester, error: db(PosDbFailure.missingDatabase));

      // The raw text is kept, small, for whoever the person calls; nothing
      // else on screen may carry it.
      final raw = find.textContaining('PosDbException');
      expect(raw, findsNothing);
      expect(find.byKey(const Key('start-error-details')), findsOneWidget);
      expect(find.textContaining('3D000'), findsOneWidget);
    });

    testWidgets('in Arabic on an Arabic till', (tester) async {
      await pump(
        tester,
        error: db(PosDbFailure.missingDatabase),
        arabic: true,
      );

      expect(find.text(ar.dbUnavailableTitle), findsOneWidget);
      expect(
        find.text(ar.dbUnavailableMissing('demo_cashier_db')),
        findsOneWidget,
      );
    });

    testWidgets('offers Try again, which asks the database again', (
      tester,
    ) async {
      await pump(tester, error: db(PosDbFailure.missingDatabase));
      expect(attempts, 1);

      await tester.tap(find.text(en.tryAgain));
      await tester.pumpAndSettle();
      // Try again re-reads the menu and branches too (XORD-059); the fakes
      // answer after a short delay, which nothing on this screen animates.
      await tester.pump(const Duration(milliseconds: 200));

      expect(attempts, 2);
    });

    testWidgets('Try again also forgets what the first attempt cached '
        '(XORD-059)', (tester) async {
      // The manual test: the schema was behind, the start screen said so,
      // the migration was run and Try again brought the start screen back —
      // and then the sale screen still showed "relation pos_businesses does
      // not exist" until a restart, because the menu, the branches and the
      // order types had each kept their first failure.
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var broken = true;
      final missing = db(PosDbFailure.query);
      final container = ProviderContainer(
        overrides: [
          ...fakeRepositoryOverrides(),
          sessionProvider.overrideWith((ref) async {
            if (broken) throw missing;
            return ref.watch(sessionRepositoryProvider).current();
          }),
          catalogProvider.overrideWith((ref) async {
            if (broken) throw missing;
            return ref.watch(catalogRepositoryProvider).load();
          }),
          branchesProvider.overrideWith((ref) async {
            if (broken) throw missing;
            return ref.watch(branchRepositoryProvider).forTenant();
          }),
          orderTypeConfigProvider.overrideWith((ref) async {
            if (broken) throw missing;
            return OrderTypeRules.fallback;
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(deploymentProvider.notifier).apply(deployment);

      await tester.pumpWidget(screen(container));
      await tester.pumpAndSettle();
      expect(find.text(en.dbUnavailableTitle), findsOneWidget);
      expect(container.read(catalogProvider).hasError, isTrue);

      broken = false; // the migration was run
      await tester.tap(find.text(en.tryAgain));
      await tester.pumpAndSettle();

      expect(find.text(en.dbUnavailableTitle), findsNothing);
      expect(container.read(catalogProvider).hasValue, isTrue,
          reason: 'the sale screen reads the menu from here');
      expect(container.read(branchesProvider).hasValue, isTrue);
      expect(container.read(orderTypeConfigProvider).hasValue, isTrue);
    });
  });

  group('the other ways a database fails get their own plain sentence', () {
    for (final (failure, sentence) in [
      (PosDbFailure.tcp, en.dbUnavailableUnreachable),
      (PosDbFailure.dns, en.dbUnavailableUnreachable),
      // Its own sentence since slice C: a refused certificate is not a cable.
      (PosDbFailure.tls, en.dbUnavailableSecureConnection),
      (PosDbFailure.auth, en.dbUnavailableSignIn),
      (PosDbFailure.missingRole, en.dbUnavailableSignIn),
      (PosDbFailure.permissionDenied, en.dbUnavailableSignIn),
      (PosDbFailure.query, en.dbUnavailableGeneric),
    ]) {
      testWidgets('$failure', (tester) async {
        await pump(tester, error: db(failure));

        expect(find.text(sentence), findsOneWidget);
        expect(find.textContaining('PosDbException'), findsNothing);
      });
    }

    testWidgets('an error that is not a database error', (tester) async {
      await pump(tester, error: StateError('boom'));

      expect(find.text(en.dbUnavailableGeneric), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.byKey(const Key('start-error-details')), findsOneWidget);
    });
  });

  test('every sentence is worded in both languages, and they differ', () {
    for (final pair in [
      (en.dbUnavailableTitle, ar.dbUnavailableTitle),
      (en.dbUnavailableMissing('x'), ar.dbUnavailableMissing('x')),
      (en.dbUnavailableUnreachable, ar.dbUnavailableUnreachable),
      (en.dbUnavailableSecureConnection, ar.dbUnavailableSecureConnection),
      (en.dbUnavailableSignIn, ar.dbUnavailableSignIn),
      (en.dbUnavailableGeneric, ar.dbUnavailableGeneric),
      (en.dbUnavailableDetails, ar.dbUnavailableDetails),
    ]) {
      expect(pair.$1, isNotEmpty);
      expect(pair.$2, isNotEmpty);
      expect(pair.$2, isNot(pair.$1));
    }
    expect(en.dbUnavailableMissing('demo_cashier_db'), contains('demo_cashier_db'));
    expect(ar.dbUnavailableMissing('demo_cashier_db'), contains('demo_cashier_db'));
  });
}
