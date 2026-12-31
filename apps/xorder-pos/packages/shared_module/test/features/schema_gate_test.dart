import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/app/schema_providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/features/admin_mode/admin_session.dart';
import 'package:shared_module/features/start/schema_gate.dart';

import 'package:xorder_pos_test_support/fakes.dart';
import 'package:xorder_pos_test_support/fonts.dart';

/// XORD-075: a till whose build does not match its database's schema says
/// which side must be updated, and takes no sale.
///
/// Every till of an offline branch shares one PostgreSQL. Before this, a till
/// a build behind (or ahead of) the database opened as usual and failed on
/// its first query with the driver's text — `relation "pos_staff" does not
/// exist` after migration 62 — and the cashier could still try to sell.
///
/// The claims, each asserted against the assembled app: the sign-in is not
/// there to press (on Start and on the lock screen a till restarted
/// mid-shift lands on); the screen names which side to update, in English
/// and Arabic; a database it cannot read is NOT reported as a mismatch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPosFonts);

  final known = {for (final m in posMigrations) m.version};
  final newest = known.reduce((a, b) => a > b ? a : b);

  late ProviderContainer container;

  String at() => container
      .read(routerProvider)
      .routerDelegate
      .currentConfiguration
      .uri
      .path;

  Future<void> pumpTill(
    WidgetTester tester, {
    required Future<Set<int>> Function() applied,
    String language = 'en',
    Future<List<int>> Function()? upgrader,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(schemaUpgrader: upgrader),
        appliedSchemaVersionsReaderProvider.overrideWithValue(applied),
      ],
    );
    addTearDown(container.dispose);
    container.read(setupCompleteProvider.notifier).markComplete();
    container.read(localeProvider.notifier).apply(language);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const XorderPosApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('the database is current: the till opens as before', (
    tester,
  ) async {
    await pumpTill(tester, applied: () async => known);

    expect(find.byKey(SchemaScreen.screenKey), findsNothing);
    expect(find.byKey(const Key('start-sign-in')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a database a build ahead: "update this till", the versions, '
      'and no way to sign in to sell', (tester) async {
    await pumpTill(tester, applied: () async => {...known, newest + 1});
    const s = EnStrings();

    expect(find.byKey(SchemaScreen.screenKey), findsOneWidget);
    expect(find.text(s.schemaTillBehindTitle), findsOneWidget);
    expect(find.text(s.schemaTillBehindBody), findsOneWidget);
    expect(find.text(s.schemaVersions(newest + 1, newest)), findsOneWidget);
    expect(find.byKey(const Key('start-sign-in')), findsNothing);

    // Nor any screen that sells, asked for by name.
    for (final route in [PosRoutes.lock, PosRoutes.sale, PosRoutes.home]) {
      container.read(routerProvider).go(route);
      await tester.pumpAndSettle();
      expect(at(), PosRoutes.schema, reason: route);
    }
    await finish(tester);
  });

  testWidgets('a till open when another till upgrades the database is '
      'stopped at its next sign-in, the lock screen included', (tester) async {
    var applied = known;
    await pumpTill(tester, applied: () async => applied);
    expect(find.byKey(const Key('start-sign-in')), findsOneWidget);

    // Somebody updates the database from a newer build mid-shift; this till
    // locks (Lock, Switch user or the idle lock all go here).
    applied = {...known, newest + 1};
    container.read(routerProvider).go(PosRoutes.lock);
    await tester.pumpAndSettle();
    expect(at(), PosRoutes.schema);
    expect(find.text(const EnStrings().schemaTillBehindTitle), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a database behind the till: the Admin Mode door is still there, '
      'its upgrade lets the till in', (tester) async {
    var applied = known.difference({newest});
    var upgrades = 0;
    await pumpTill(
      tester,
      applied: () async => applied,
      upgrader: () async {
        upgrades++;
        applied = known;
        return [newest];
      },
    );
    expect(at(), PosRoutes.schema);

    // The door: the back office is not behind the gate, and a Navigator is
    // there for its dialogs.
    container.read(routerProvider).go(PosRoutes.management);
    await tester.pumpAndSettle();
    expect(at(), PosRoutes.management);
    // The door itself is the offline app's; it is driven on screen in
    // `apps/xorder_pos_offline/test/features/schema_gate_door_test.dart`.
    expect(await signInToAdminMode(container), isA<AdminSignedIn>());
    expect(upgrades, 1);
    await container.read(adminSessionProvider.notifier).end(
      AdminSessionEnd.exited,
    );
    container.read(routerProvider).go(PosRoutes.start);
    await tester.pumpAndSettle();

    expect(at(), PosRoutes.start);
    expect(find.byKey(const Key('start-sign-in')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a database a build behind: update the database first', (
    tester,
  ) async {
    await pumpTill(
      tester,
      applied: () async => known.difference({newest}),
    );
    const s = EnStrings();

    expect(find.text(s.schemaDatabaseBehindTitle), findsOneWidget);
    expect(find.text(s.schemaDatabaseBehindBody), findsOneWidget);
    expect(find.byKey(const Key('start-sign-in')), findsNothing);
    await finish(tester);
  });

  testWidgets('in Arabic, the same screen in Arabic, the versions in Latin '
      'digits left to right', (tester) async {
    await pumpTill(
      tester,
      applied: () async => {...known, newest + 1},
      language: 'ar',
    );
    const ar = ArStrings();

    expect(find.text(ar.schemaTillBehindTitle), findsOneWidget);
    expect(find.text(ar.schemaTillBehindBody), findsOneWidget);
    final versions = tester.widget<Text>(find.byKey(SchemaScreen.versionsKey));
    expect(versions.data, contains('${newest + 1}'));
    expect(versions.textDirection, TextDirection.ltr);
    await finish(tester);
  });

  testWidgets('Check again lets the till in once the other side is updated', (
    tester,
  ) async {
    var applied = {...known, newest + 1};
    await pumpTill(tester, applied: () async => applied);
    expect(find.byKey(SchemaScreen.screenKey), findsOneWidget);

    applied = known;
    await tester.tap(find.text(const EnStrings().schemaCheckAgain));
    await tester.pumpAndSettle();
    expect(find.byKey(SchemaScreen.screenKey), findsNothing);
    expect(find.byKey(const Key('start-sign-in')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a database it cannot read is not called a mismatch: the till '
      'falls through to what it did before', (tester) async {
    await pumpTill(tester, applied: () async => throw StateError('no server'));

    expect(find.byKey(SchemaScreen.screenKey), findsNothing);
    await finish(tester);
  });
}
