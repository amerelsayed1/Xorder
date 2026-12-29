import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/config/terminal_profile.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/cloud/device_token_vault.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:xorder_pos_cloud/data/cloud/cloud_sync.dart';

/// pos-reconnect-sync: when the till tries again by itself.
///
/// On 28 Dec 2026 a sale rung up while the platform was down stayed on a till
/// that had its connection back. The timer followed only its own passes, so
/// the failed pass the sale asked for changed nothing, and the next timed one
/// could be four hours away.
///
/// The clock is the test's, the platform and the queue are faked; the passes
/// and the timer are the real ones.
void main() {
  late _Platform platform;
  late _Queue queue;
  late CloudSync sync;

  Future<CloudSync> till({SyncPolicy policy = SyncPolicy.automatic}) async {
    final vault = DeviceTokenVault();
    await vault.accept('device-token');
    return CloudSync(
      database: _NoDatabase(),
      config: DeploymentConfig(
        mode: DeploymentMode.cloud,
        baseUrl: 'http://127.0.0.1:9',
        syncPolicy: policy,
      ),
      api: platform,
      vault: vault,
      profile: const TerminalProfile(provisioned: true),
      drain: queue.drain,
      // The middle of the range: waits come out exactly as written.
      random: () => 0.5,
    );
  }

  setUp(() {
    platform = _Platform();
    queue = _Queue(platform);
  });

  /// Started and through its first pass, with nothing waiting.
  Future<void> settledTill(WidgetTester tester) async {
    sync = await till();
    sync.start();
    await tester.pump(SyncSchedule.first);
    expect(platform.heartbeats, 1);
  }

  testWidgets('a sale made offline goes up soon after the connection returns, '
      'with nobody touching the till', (tester) async {
    await settledTill(tester);

    platform.up = false;
    queue.waiting = 1;
    sync.nudge();
    // The wait before a nudge is measured on the real clock, so give it the
    // longest it can be.
    await tester.pump(SyncSchedule.nudgeFloor);
    expect(queue.passes, hasLength(2), reason: 'the sale asked for a pass');
    expect(queue.waiting, 1);

    platform.up = true;
    await tester.pump(const Duration(seconds: 15));
    expect(queue.waiting, 0);

    sync.dispose();
  });

  testWidgets('an offline till looks again after 15 s, 30 s, then every 60 s, '
      'and sends nothing until somebody answers', (tester) async {
    sync = await till();
    platform.up = false;
    queue.waiting = 3;
    sync.start();
    await tester.pump(SyncSchedule.first);
    expect(platform.heartbeats, 1);

    var asked = 1;
    for (final wait in [15, 30, 60, 60, 60]) {
      await tester.pump(Duration(seconds: wait - 1));
      expect(platform.heartbeats, asked, reason: 'not before $wait s');
      await tester.pump(const Duration(seconds: 1));
      expect(platform.heartbeats, ++asked, reason: 'at $wait s');
    }
    expect(queue.passes, isEmpty);

    platform.up = true;
    await tester.pump(const Duration(seconds: 60));
    expect(queue.waiting, 0);

    sync.dispose();
  });

  testWidgets('a sign-in page answering for the platform is sent nothing by '
      'the timer', (tester) async {
    sync = await till();
    platform.portal = true;
    queue.waiting = 1;
    sync.start();
    await tester.pump(SyncSchedule.first);
    await tester.pump(const Duration(seconds: 15));
    expect(platform.heartbeats, 2);
    expect(queue.passes, isEmpty);

    sync.dispose();
  });

  testWidgets('losing the platform again while sending does not start the '
      'waits over', (tester) async {
    sync = await till();
    queue
      ..waiting = 1
      ..dropsMidway = true;
    sync.start();
    await tester.pump(SyncSchedule.first);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 30));
    expect(queue.passes, hasLength(3));
    await tester.pump(const Duration(seconds: 59));
    expect(queue.passes, hasLength(3));
    await tester.pump(const Duration(seconds: 1));
    expect(queue.passes, hasLength(4));

    // A pass that got through starts them over.
    queue.dropsMidway = false;
    await tester.pump(const Duration(seconds: 60));
    expect(queue.waiting, 0);
    platform.up = false;
    unawaited(sync.run());
    await tester.pump();
    final asked = platform.heartbeats;
    await tester.pump(const Duration(seconds: 15));
    expect(platform.heartbeats, asked + 1);

    sync.dispose();
  });

  testWidgets('a full batch is followed 20 s later, until nothing is left', (
    tester,
  ) async {
    sync = await till();
    queue.waiting = 60;
    sync.start();
    await tester.pump(SyncSchedule.first);
    expect(queue.waiting, 35);
    await tester.pump(const Duration(seconds: 20));
    expect(queue.waiting, 10);
    await tester.pump(const Duration(seconds: 20));
    expect(queue.waiting, 0);

    // And then the till is quiet again.
    await tester.pump(const Duration(hours: 3, minutes: 59));
    expect(queue.passes, hasLength(3));
    await tester.pump(const Duration(minutes: 1));
    expect(queue.passes, hasLength(4));

    sync.dispose();
  });

  testWidgets('a refused sale is tried again after thirty minutes', (
    tester,
  ) async {
    sync = await till();
    queue.refused = 1;
    sync.start();
    await tester.pump(SyncSchedule.first);
    await tester.pump(const Duration(minutes: 29, seconds: 59));
    expect(queue.passes, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(queue.passes, hasLength(2));

    sync.dispose();
  });

  testWidgets('only a pass the timer started lets refused records rest', (
    tester,
  ) async {
    await settledTill(tester);
    unawaited(sync.run());
    await tester.pump();
    expect(queue.passes, [true, false]);

    sync.dispose();
  });

  testWidgets('a pass asked for during a timed one runs after it, in full', (
    tester,
  ) async {
    sync = await till();
    queue.gate = Completer<void>();
    sync.start();
    await tester.pump(SyncSchedule.first);
    expect(queue.passes, [true]);

    unawaited(sync.run());
    await tester.pump();
    expect(queue.passes, [true], reason: 'never two at once');
    queue.gate!.complete();
    await tester.pump();
    await tester.pump();
    expect(queue.passes, [true, false]);

    sync.dispose();
  });

  testWidgets('a sale made while a pass is running gets one of its own', (
    tester,
  ) async {
    await settledTill(tester);
    queue.gate = Completer<void>();
    unawaited(sync.run());
    await tester.pump();
    expect(queue.passes, hasLength(2));

    sync.nudge();
    await tester.pump(SyncSchedule.nudgeFloor);
    expect(queue.passes, hasLength(2), reason: 'that pass is still running');
    queue.gate!.complete();
    await tester.pump();
    await tester.pump(SyncSchedule.nudgeFloor);
    expect(queue.passes, hasLength(3));

    sync.dispose();
  });

  testWidgets('a pass that throws does not stop the timer', (tester) async {
    sync = await till();
    queue.breaks = true;
    sync.start();
    await tester.pump(SyncSchedule.first);
    expect(queue.passes, hasLength(1));
    queue.breaks = false;
    await tester.pump(SyncSchedule.retry);
    expect(queue.passes, hasLength(2));

    sync.dispose();
  });

  testWidgets('a till on manual sync never starts a pass by itself, not even '
      'after one that failed', (tester) async {
    sync = await till(policy: SyncPolicy.manual);
    sync.start();
    await tester.pump(const Duration(hours: 5));
    expect(platform.heartbeats, 0);
    platform.up = false;
    unawaited(sync.run());
    await tester.pump();
    expect(platform.heartbeats, 1);
    await tester.pump(const Duration(hours: 5));
    expect(platform.heartbeats, 1);

    sync.dispose();
  });

  testWidgets('nor does a full pass somebody asked for during it', (
    tester,
  ) async {
    sync = await till();
    queue.gate = Completer<void>();
    sync.start();
    await tester.pump(SyncSchedule.first);
    unawaited(sync.run());
    sync.dispose();
    queue.gate!.complete();
    await tester.pump(const Duration(hours: 5));
    expect(platform.heartbeats, 1);
  });

  testWidgets('a loop that was closed mid-pass does not start again', (
    tester,
  ) async {
    sync = await till();
    queue.gate = Completer<void>();
    sync.start();
    await tester.pump(SyncSchedule.first);
    sync.dispose();
    queue.gate!.complete();
    await tester.pump(const Duration(hours: 5));
    expect(platform.heartbeats, 1);
  });
}

class _NoDatabase extends Mock implements SqlDatabase {}

class _Platform extends PosCloudApi {
  _Platform() : super(baseUrl: 'http://127.0.0.1:9');

  bool up = true;
  bool portal = false;
  int heartbeats = 0;

  @override
  Future<CloudReply> heartbeat(Map<String, Object?> payload) async {
    heartbeats++;
    if (portal) return const CloudReply.malformed(200);
    if (!up) return const CloudReply.offline();
    return const CloudReply(status: 200, body: {'terminal_status': 'active'});
  }
}

/// The till's queue: what each pass finds and what becomes of it.
class _Queue {
  _Queue(this.platform);

  final _Platform platform;
  int waiting = 0;
  int refused = 0;
  bool dropsMidway = false;
  bool breaks = false;
  Completer<void>? gate;

  /// One entry a pass: whether it let refused records rest.
  final passes = <bool>[];

  Future<DrainReport> drain({
    bool restRefused = false,
    bool platformAnswered = true,
  }) async {
    passes.add(restRefused);
    if (gate case final open?) await open.future;
    if (breaks) throw StateError('database is locked');
    if (!platform.up || dropsMidway) {
      return const DrainReport(wentOffline: true);
    }
    final sent = waiting > 25 ? 25 : waiting;
    final full = waiting >= 25;
    waiting -= sent;
    return DrainReport(delivered: sent, deferred: refused, moreWaiting: full);
  }
}
