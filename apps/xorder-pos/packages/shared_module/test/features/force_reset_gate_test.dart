import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/setup/presentation/force_reset_dialog.dart';
import 'package:shared_module/features/setup/presentation/hard_reset_dialog.dart';

import 'package:shared_module/data/config/reset_hold_store.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// The forced reset — Ctrl/Cmd+Shift+R, and the menu item that prints it — and
/// who it asks for.
///
/// It used to ask for nobody: knowing the chord was the whole lock. These tests
/// are about what replaced that. A working till is wiped only by somebody
/// holding `terminal.manage`; a till that cannot reach its database at all is
/// still let through, because that is the till this reset exists to rescue.
void main() {
  const strings = EnStrings();

  Future<({ProviderContainer container, List<bool> results})> open(
    WidgetTester tester, {
    bool configured = true,
    bool reachable = true,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        if (!reachable)
          // The check asks the database who this is — and nothing is
          // listening where it asks.
          sessionRepositoryProvider.overrideWithValue(const _Unreachable()),
      ],
    );
    addTearDown(container.dispose);
    final setup = container.read(setupCompleteProvider.notifier);
    configured ? setup.markComplete() : setup.reset();

    final results = <bool>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(),
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  key: const Key('go'),
                  onPressed: () async =>
                      results.add(await showForceResetDialog(context, ref)),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('go')));
    await tester.pumpAndSettle();

    return (container: container, results: results);
  }

  Future<void> signIn(
    WidgetTester tester,
    String username,
    String pin,
  ) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('force-reset-username')),
        matching: find.byType(TextField),
      ),
      username,
    );
    await tester.enterText(find.byKey(const Key('force-reset-pin')), pin);
    await tester.tap(find.byKey(const Key('force-reset-continue')));
    await tester.pumpAndSettle();
  }

  testWidgets('a till that is set up asks who, before it shows anything it '
      'could wipe', (tester) async {
    await open(tester);

    expect(find.text(strings.forceResetSignInTitle), findsOneWidget);
    expect(find.text(strings.forceResetTitle), findsNothing);
  });

  testWidgets('an owner gets through to the cost, and confirming wipes the '
      'setup', (tester) async {
    final app = await open(tester);

    await signIn(tester, 'amer', '4321');
    expect(find.text(strings.forceResetTitle), findsOneWidget);

    await tester.tap(find.text(strings.forceResetConfirm));
    await tester.pumpAndSettle();

    expect(app.container.read(setupCompleteProvider), isFalse);
    expect(app.results, [true]);
  });

  testWidgets('a wrong PIN is refused, and nothing is wiped', (
    tester,
  ) async {
    final app = await open(tester);

    await signIn(tester, 'amer', '0000');

    expect(find.text(strings.forceResetSignInRefused), findsOneWidget);
    expect(find.text(strings.forceResetTitle), findsNothing);
    expect(app.container.read(setupCompleteProvider), isTrue);
  });

  testWidgets('five wrong tries shut the door, even to the right PIN', (
    tester,
  ) async {
    // It took guesses as fast as somebody could type them: four digits and
    // the chord were a way to walk the PIN space of an owner's account.
    final app = await open(tester);

    // A name nobody has is refused in the same words as a wrong PIN, and
    // counted the same — the door must not say which names are real.
    await signIn(tester, 'nobody', '1111');
    expect(find.text(strings.forceResetSignInRefused), findsOneWidget);
    // Five against one name shut that name.
    for (var i = 0; i < 4; i++) {
      await signIn(tester, 'amer', '0000');
      expect(find.text(strings.forceResetSignInRefused), findsOneWidget);
    }
    await signIn(tester, 'amer', '0000');
    expect(find.text(strings.signInLockedOut(30)), findsOneWidget);

    // Shut means shut: the owner's own PIN is not looked at until it opens.
    await signIn(tester, 'amer', '4321');
    expect(find.text(strings.signInLockedOut(30)), findsOneWidget);
    expect(find.text(strings.forceResetTitle), findsNothing);
    expect(app.container.read(setupCompleteProvider), isTrue);
  });

  testWidgets('a cashier with their right PIN is refused all the same', (
    tester,
  ) async {
    // Being somebody who works here is not being somebody who may wipe the
    // till. The name has to hold the right.
    final app = await open(tester);

    await signIn(tester, 'rana', '1234');

    expect(find.text(strings.forceResetSignInRefused), findsOneWidget);
    expect(find.text(strings.forceResetTitle), findsNothing);
    expect(app.container.read(setupCompleteProvider), isTrue);
  });

  testWidgets('cancelling wipes nothing', (tester) async {
    final app = await open(tester);

    await tester.tap(find.text(strings.cancel));
    await tester.pumpAndSettle();

    expect(app.results, [false]);
    expect(app.container.read(setupCompleteProvider), isTrue);
  });

  testWidgets('a till that cannot reach its database is let through to the '
      'cost', (tester) async {
    // It cannot sell and cannot check anybody's password, and pointing it at
    // a database it can reach is what this reset is for.
    await open(tester, reachable: false);

    await signIn(tester, 'anyone', '9999');

    expect(find.text(strings.forceResetTitle), findsOneWidget);
    // Nobody was checked, so only the ordinary reset is on offer.
    expect(find.text(strings.forceResetHardNeedsPin), findsOneWidget);
    await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
    await tester.pumpAndSettle();
    expect(find.text(strings.hardResetConfirm), findsNothing);
  });

  group('the hard reset choice in the same dialog', () {
    Future<_Recorder> openRecording(
      WidgetTester tester, {
      String language = 'en',
      bool shiftOpen = false,
    }) async {
      late _Recorder recorder;
      tester.view
        ..physicalSize = language == 'ar' ? const Size(1024, 700) : const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          ...fakeRepositoryOverrides(),
          terminalResetProvider.overrideWith(
            (ref) => recorder = _Recorder(ref),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(terminalResetProvider); // builds the recorder now
      container.read(localeProvider.notifier).apply(language);
      if (shiftOpen) {
        await container.read(shiftRepositoryProvider).open(
          by: const PosStaff(
            id: 1,
            name: 'Amer M.',
            role: PosRole(
              id: 1,
              code: SystemRoles.ownerCode,
              nameEn: 'Owner',
              capabilities: SystemRoles.owner,
            ),
          ),
          openingFloat: Money.zero,
        );
      }
      container.read(setupCompleteProvider.notifier).markComplete();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildPosTheme(),
            locale: Locale(language),
            localizationsDelegates: const [
              AppLocalizations(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    key: const Key('go'),
                    onPressed: () async => recorder.results.add(
                      await showForceResetDialog(context, ref),
                    ),
                    child: const Text('go'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
      return recorder;
    }

    testWidgets('ticked, confirming runs the hard reset and only that', (
      tester,
    ) async {
      final r = await openRecording(tester);
      await signIn(tester, 'amer', '4321');

      expect(find.byKey(const Key('force-reset-hard-body')), findsNothing);
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(strings.hardResetBody), findsOneWidget);

      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();

      expect(r.hardRuns, 1);
      expect(r.softRuns, 0);
      expect(r.results, [true]);
    });

    testWidgets('left unticked, it is the ordinary reset', (tester) async {
      final r = await openRecording(tester);
      await signIn(tester, 'amer', '4321');

      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();

      expect(r.softRuns, 1);
      expect(r.hardRuns, 0);
    });

    testWidgets('cancelling after ticking changes nothing', (tester) async {
      final r = await openRecording(tester);
      await signIn(tester, 'amer', '4321');
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.text(strings.cancel));
      await tester.pumpAndSettle();

      expect(r.hardRuns + r.softRuns, 0);
      expect(r.results, [false]);
    });

    testWidgets('a wipe that fails says so and is not reported as done', (
      tester,
    ) async {
      final r = await openRecording(tester);
      r.failWith = 'disk full';
      await signIn(tester, 'amer', '4321');
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();

      expect(
        find.text(strings.hardResetFailed('Bad state: disk full')),
        findsOneWidget,
      );
      expect(r.results, [false], reason: 'the wizard is not entered');
    });

    testWidgets('in Arabic at 1024x700, with the shift warning and the hard '
        'refusal, it lays out without overflow', (tester) async {
      final r = await openRecording(tester, language: 'ar', shiftOpen: true);
      await signIn(tester, 'amer', '4321');
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();

      const ar = ArStrings();
      expect(find.text(ar.forceResetAlsoHard), findsOneWidget);
      // Mid-shift the hard reset is refused, and says why, in Arabic.
      expect(find.text(ar.forceResetHardShiftOpen), findsOneWidget);
      expect(find.text(ar.hardResetBody), findsNothing);
      // The open-shift warning is really on screen (the tail of its sentence).
      expect(
        find.textContaining(ar.forceResetShiftOpen.split('{ref}').last.trim()),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull, reason: 'no overflow');
      final box = tester.getRect(find.byType(Dialog).last);
      expect(box.bottom, lessThanOrEqualTo(700));
      expect(box.right, lessThanOrEqualTo(1024));
      // Right to left: the checkbox sits on the right of its label.
      final tick = tester.getCenter(find.byType(Checkbox));
      final label = tester.getCenter(find.text(ar.forceResetAlsoHard));
      expect(tick.dx, greaterThan(label.dx));
      expect(r.hardRuns, 0);
    });

    // Security review 2026-11-29: the hard reset throws away the device token
    // and the licence, so nothing could send the open shift afterwards.
    testWidgets('mid-shift the hard reset is refused; confirming is the '
        'ordinary reset', (tester) async {
      final r = await openRecording(tester, shiftOpen: true);
      await signIn(tester, 'amer', '4321');

      expect(find.text(strings.forceResetHardShiftOpen), findsOneWidget);
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(strings.hardResetBody), findsNothing);
      expect(find.text(strings.forceResetConfirm), findsOneWidget);

      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();
      expect(r.hardRuns, 0);
      expect(r.softRuns, 1);
    });

    testWidgets('a wrong PIN never reaches the choice', (tester) async {
      final r = await openRecording(tester);
      await signIn(tester, 'amer', '0000');

      expect(find.byKey(const Key('force-reset-hard-toggle')), findsNothing);
      expect(r.hardRuns + r.softRuns, 0);
    });
  });

  // Review 2026-11-29 (H3): the ordinary reset is always allowed, but one
  // taken without the checks must not leave the hard reset open behind it.
  group('the hold an unchecked ordinary reset leaves', () {
    Future<void> again(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('go')));
      await tester.pumpAndSettle();
    }

    testWidgets('unreachable, soft-reset, then the hard reset is refused', (
      tester,
    ) async {
      final app = await open(tester, reachable: false);
      await signIn(tester, 'anyone', '9999');
      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();
      expect(app.container.read(setupCompleteProvider), isFalse);
      expect(
        await app.container.read(resetHoldStoreProvider).read(),
        'pin_not_checked',
      );

      // Not set up now: no sign-in, no database, and still no hard reset.
      await again(tester);
      expect(find.text(strings.forceResetTitle), findsOneWidget);
      expect(find.text(strings.forceResetHardHeld), findsOneWidget);
      await tester.tap(find.byKey(const Key('force-reset-hard-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(strings.hardResetConfirm), findsNothing);
    });

    testWidgets('a checked, clean ordinary reset leaves no hold', (
      tester,
    ) async {
      final app = await open(tester);
      await signIn(tester, 'amer', '4321');
      await tester.tap(find.byKey(const Key('force-reset-confirm')));
      await tester.pumpAndSettle();
      expect(await app.container.read(resetHoldStoreProvider).read(), isNull);

      await again(tester);
      expect(find.text(strings.forceResetHardHeld), findsNothing);
      expect(find.byKey(const Key('force-reset-hard-refused')), findsNothing);
    });

    testWidgets('the wizard\'s own hard-reset button is refused while held', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final holds = InMemoryResetHoldStore('shift_open');
      var hardRuns = 0;
      final container = ProviderContainer(
        overrides: [
          ...fakeRepositoryOverrides(),
          resetHoldStoreProvider.overrideWithValue(holds),
          terminalResetProvider.overrideWith((ref) {
            final r = _Recorder(ref);
            return r;
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupCompleteProvider.notifier).reset();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildPosTheme(),
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: Center(
                  child: TextButton(
                    key: const Key('wizard-hard'),
                    onPressed: () => confirmAndHardReset(context, ref),
                    child: const Text('hard'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('wizard-hard')));
      await tester.pump();

      expect(find.text(strings.forceResetHardHeld), findsOneWidget);
      expect(find.text(strings.hardResetTitle), findsNothing);
      hardRuns = (container.read(terminalResetProvider) as _Recorder).hardRuns;
      expect(hardRuns, 0);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // Unheld, the same button asks to confirm as it always did.
      await holds.clear();
      await tester.tap(find.byKey(const Key('wizard-hard')));
      await tester.pumpAndSettle();
      expect(find.text(strings.hardResetTitle), findsOneWidget);
    });
  });

  testWidgets('a till that is not set up is not asked who', (tester) async {
    // Nothing working to wipe, and no database to ask.
    await open(tester, configured: false);

    expect(find.text(strings.forceResetSignInTitle), findsNothing);
    expect(find.text(strings.forceResetTitle), findsOneWidget);
  });
}

/// A branch server nothing is listening for.
class _Unreachable implements SessionRepository {
  const _Unreachable();

  static final _refused = PosDbException(PosDbFailure.tcp, 'connection refused');

  @override
  Future<PosSession> current() => throw _refused;

  @override
  Future<bool> verifyPin(String pin) => throw _refused;

  @override
  Future<PosStaff?> signIn(String pin) => throw _refused;

  @override
  Future<PosStaff?> signInAs({required String username, required String pin}) =>
      throw _refused;

  @override
  Future<PosStaff?> signInWithPassword({
    required String username,
    required String password,
  }) => throw _refused;
}

/// Counts the resets instead of touching the disk.
class _Recorder extends TerminalReset {
  _Recorder(super.ref);

  int softRuns = 0;
  int hardRuns = 0;
  String? failWith;
  final results = <bool>[];

  @override
  Future<void> run() async => softRuns++;

  @override
  Future<void> runHard() async {
    if (failWith case final reason?) throw StateError(reason);
    hardRuns++;
  }
}
