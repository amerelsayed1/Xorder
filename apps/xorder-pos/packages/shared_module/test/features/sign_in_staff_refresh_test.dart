import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/sales_sync.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';
import 'package:shared_module/features/lock/lock_screen.dart';
import 'package:shared_module/features/lock/staff_refresh.dart';
import 'package:shared_module/features/shift/presentation/shift_dialogs.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-055 (owner decision 2026-12-14): a cashier added on the dashboard can
/// sign in on a running cloud till straight away.
///
/// The till only knew them after its next pass — up to four hours. Now a name
/// it has never heard of sends it to the platform for its staff at once, and
/// the sign-in is tried once more; at most once a minute per till, so wrong
/// names cannot hammer the platform.
void main() {
  late DateTime now;
  late _Sync sync;
  late _Staff sessions;

  const wrong = 'Wrong username or PIN — try again';

  setUp(() {
    now = DateTime.utc(2026, 12, 14, 20);
    sessions = _Staff();
    sync = _Sync(onRun: () => sessions.arrived = true);
  });

  Future<ProviderContainer> pumpLock(
    WidgetTester tester, {
    VoidCallback? onUnlocked,
    bool cloud = true,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        tillClockProvider.overrideWithValue(() => now),
        sessionRepositoryProvider.overrideWithValue(sessions),
        if (cloud) cloudSyncProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(),
          home: LockScreen(
            key: UniqueKey(),
            onUnlocked: onUnlocked ?? () {},
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> signIn(WidgetTester tester, String username, String pin) async {
    await tester.enterText(find.byType(TextField), username);
    await tester.pump();
    for (final digit in pin.split('')) {
      await tester.tap(find.text(digit).last);
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  String? message(WidgetTester tester) {
    final shown = find.byKey(const Key('lock-message'));
    return shown.evaluate().isEmpty ? null : tester.widget<Text>(shown).data;
  }

  testWidgets('a name the till does not know syncs at once, and the second '
      'try lets the new cashier in', (tester) async {
    var unlocked = false;
    final container = await pumpLock(tester, onUnlocked: () => unlocked = true);

    await signIn(tester, 'mona', '2222');

    expect(sync.runs, 1);
    expect(unlocked, isTrue);
    expect(container.read(signedInStaffProvider)?.name, 'Mona K.');
  });

  testWidgets('a known name with a wrong PIN is a wrong PIN: no pass', (
    tester,
  ) async {
    await pumpLock(tester);

    await signIn(tester, 'rana', '9999');

    expect(sync.runs, 0);
    expect(message(tester), wrong);
  });

  testWidgets('a name the platform does not know either reads as any wrong '
      'name, and counts once', (tester) async {
    sync = _Sync(onRun: () {});
    final container = await pumpLock(tester);

    await signIn(tester, 'nobody', '2222');

    expect(sync.runs, 1);
    expect(message(tester), wrong);
    // One failure on the limiter, not one for the try and one for the retry.
    final limiter = container.read(signInLimiterProvider);
    for (var i = 0; i < 3; i++) {
      limiter.fail('nobody');
    }
    expect(limiter.lockedFor('nobody'), isNull, reason: '4 of 5 used');
  });

  testWidgets('wrong names cannot hammer the platform: one pass a minute', (
    tester,
  ) async {
    sync = _Sync(onRun: () {});
    await pumpLock(tester);

    await signIn(tester, 'nobody', '2222');
    await signIn(tester, 'someone', '2222');
    await signIn(tester, 'anyone', '2222');
    expect(sync.runs, 1);

    now = now.add(const Duration(minutes: 1));
    await signIn(tester, 'nobody', '2222');
    expect(sync.runs, 2);
  });

  testWidgets('a pass that never answers does not hold the door', (
    tester,
  ) async {
    sync = _Sync(onRun: () {}, hang: true);
    await pumpLock(tester);

    await tester.enterText(find.byType(TextField), 'mona');
    await tester.pump();
    for (final digit in '2222'.split('')) {
      await tester.tap(find.text(digit).last);
      await tester.pump();
    }
    await tester.pump(staffRefreshWait + const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(sync.runs, 1);
    expect(message(tester), wrong);
  });

  testWidgets('while the pass runs, the pad takes nothing: no second try',
      (tester) async {
    sync = _Sync(onRun: () {}, hang: true);
    await pumpLock(tester);

    await tester.enterText(find.byType(TextField), 'mona');
    await tester.pump();
    for (final digit in '2222'.split('')) {
      await tester.tap(find.text(digit).last);
      await tester.pump();
    }
    expect(sessions.tries, 1);

    // A cashier who thinks the till froze: backspace, then the digit again.
    await tester.tap(find.text('⌫'));
    await tester.pump();
    await tester.tap(find.text('2').last);
    await tester.pump();
    expect(sessions.tries, 1, reason: 'one sign-in at a time');

    await tester.pump(staffRefreshWait + const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(message(tester), wrong);
  });

  testWidgets('a till synced by hand is not synced behind its operator', (
    tester,
  ) async {
    final container = await pumpLock(tester);
    final config = container.read(deploymentProvider);
    container
        .read(deploymentProvider.notifier)
        .apply(config.copyWith(syncPolicy: SyncPolicy.manual));
    await tester.pumpAndSettle();

    await signIn(tester, 'mona', '2222');

    expect(sync.runs, 0);
    expect(message(tester), wrong);
  });

  testWidgets('an offline till answers as it always did', (tester) async {
    await pumpLock(tester, cloud: false);

    await signIn(tester, 'mona', '2222');

    expect(message(tester), wrong);
  });

  testWidgets('the open-shift sign-in does the same', (tester) async {
    final container = await pumpLock(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => OpenShiftDialog.show(context),
                child: const Text('open shift'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open shift'));
    await tester.pumpAndSettle();

    await signIn(tester, 'mona', '2222');

    expect(sync.runs, 1);
    expect(find.text(wrong), findsNothing);
  });

  test('the gate opens once a minute, by the till\'s clock', () {
    var clock = DateTime.utc(2026, 12, 14, 9);
    final gate = StaffRefreshGate(() => clock);

    expect(gate.tryAcquire(), isTrue);
    clock = clock.add(const Duration(seconds: 59));
    expect(gate.tryAcquire(), isFalse);
    clock = clock.add(const Duration(seconds: 1));
    expect(gate.tryAcquire(), isTrue);
  });
}

/// The fakes' staff, and Mona — whom this till only learns about from the
/// platform, once a pass has run.
class _Staff extends FakeSessionRepository {
  bool arrived = false;
  int tries = 0;

  @override
  Future<PosStaff?> signInAs({
    required String username,
    required String pin,
  }) async {
    tries++;
    if (arrived && username.trim().toLowerCase() == 'mona' && pin == '2222') {
      return const PosStaff(
        id: 30,
        name: 'Mona K.',
        username: 'mona',
        role: FakeSessionRepository.cashier,
      );
    }
    return super.signInAs(username: username, pin: pin);
  }
}

class _Sync implements SalesSync {
  _Sync({required this.onRun, this.hang = false});

  final void Function() onRun;
  final bool hang;
  int runs = 0;
  int nudges = 0;

  @override
  Future<SyncOutcome> run() {
    runs++;
    if (hang) return Completer<SyncOutcome>().future;
    onRun();
    return Future.value(
      const SyncOutcome(drain: DrainReport(), reseeded: true),
    );
  }

  @override
  void kick() {}

  @override
  void nudge({DateTime Function() now = DateTime.now}) => nudges++;

  @override
  bool get nudgePending => false;

  @override
  Duration? get sinceLastPass => null;

  @override
  Future<DateTime?> lastSyncedAt() async => null;

  @override
  void dispose() {}
}
