import 'dart:async';
import 'dart:io';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/config/terminal_profile.dart';
import 'bootstrap_bundle.dart';
import 'bootstrap_seeder.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/app/sales_sync.dart';
import 'package:shared_module/core/config/app_version.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';

export 'package:shared_module/domain/models/sync_outcome.dart' show SyncOutcome, DrainReport;
import 'package:shared_module/data/cloud/device_token_vault.dart';
import 'logo_sync.dart';
import 'outbox_drain.dart';
import 'package:shared_module/data/sql/sql.dart';
import 'package:shared_module/data/sql/row_reads.dart';

/// When the next pass runs.
///
/// **Owner decision, 27 Sep 2026: every four hours, and every thirty minutes
/// until everything is through.** It replaced a flat three-minute tick that
/// ran whether or not there was anything to say and whether or not the last
/// pass had worked.
///
/// The cost was named at the time and accepted: a sale now reaches the
/// dashboard up to four hours after it is rung up, a menu change made in the
/// dashboard reaches the till up to four hours later, and the fleet registry
/// sees a healthy till as four hours stale. What buys that back is the retry —
/// a till that is offline, or that still has money queued, does not wait four
/// hours to try again.
///
/// **Amended 28 Dec 2026 (pos-reconnect-sync).** Two waits left the half hour:
/// a till that cannot reach the platform looks again within a minute, and a
/// queue longer than one pass follows straight on. A record the platform
/// answered and refused keeps the thirty minutes.
///
/// Pure, and a class rather than two constants, because the rule is the thing
/// worth a test: "retry until it is all through" is only true if [SyncOutcome]
/// answers honestly about what is still pending.
abstract final class SyncSchedule {
  /// Nothing pending and the platform is answering.
  static const idle = Duration(hours: 4);

  /// The platform is there and something is still owed to it.
  static const retry = Duration(minutes: 30);

  /// The first pass after launch.
  static const first = Duration(seconds: 5);

  /// Nobody answered: how long until the till looks again, by how many passes
  /// in a row have found nobody. The last one repeats.
  static const unreachable = [
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  /// Nothing new was refused, but something refused earlier is still resting:
  /// look again before long, or its half hour would become a whole one.
  static const rested = Duration(minutes: 5);

  /// The platform said "too many requests".
  static const throttled = Duration(seconds: 60);

  /// How long after [outcome] the next pass should run. [failures] is how many
  /// passes in a row, this one included, did not reach the platform.
  static Duration after(SyncOutcome outcome, {int failures = 1}) {
    if (outcome.settled) return idle;
    if (outcome.deviceTokenRejected) return retry;
    if (!outcome.platformReached || outcome.drain.wentOffline) {
      return unreachable[(failures - 1).clamp(0, unreachable.length - 1)];
    }
    if (outcome.drain.throttled) return throttled;
    if (outcome.drain.moreWaiting) return nudgeFloor;
    if (outcome.drain.rested > outcome.drain.deferred) return rested;
    return retry;
  }

  /// [wait], up to a fifth shorter or longer. [random] is 0 to 1. After a
  /// platform outage every till is counting at once, and they should not all
  /// come back in the same second.
  static Duration spread(Duration wait, double random) =>
      wait * (0.8 + 0.4 * random);

  /// A nudge waits this long, so a sale and its shift open, or three cash
  /// movements in a row, make one pass rather than three.
  static const nudgeDelay = Duration(seconds: 2);

  /// And never runs passes closer together than this, however busy the
  /// counter is: a heartbeat every two seconds would be noise in the
  /// platform's logs and no faster for anybody.
  static const nudgeFloor = Duration(seconds: 20);

  /// How long a nudge at [now] should wait, given when the last pass ran.
  static Duration nudgeAfter({required DateTime? lastPass, required DateTime now}) {
    if (lastPass == null) return nudgeDelay;
    final since = now.difference(lastPass);
    return since >= nudgeFloor ? nudgeDelay : nudgeFloor - since;
  }
}

/// The cloud terminal's background conversation with the platform.
///
/// One pass = heartbeat → (maybe) re-bootstrap → drain. The heartbeat comes
/// first because its response (POS-BE-022 amendment) carries `config_version`
/// and `terminal_status`, which decide whether the other two steps are even
/// worth making. Passes are serialised, and the end of every pass, whoever
/// started it, sets the one timer that starts the next.
class CloudSync implements SalesSync {
  CloudSync({
    required SqlDatabase database,
    required this.config,
    required this.api,
    required this.vault,
    required this.profile,
    this.onChanged,
    this.seedBundle,
    Future<int?> Function(int tableId, int checkVersion)? landTableDiscounts,
    @visibleForTesting Future<DrainReport> Function({bool restRefused, bool platformAnswered})? drain,
    @visibleForTesting double Function()? random,
  }) : _db = database,
       _random = random ?? Random().nextDouble,
       _drain =
           drain ??
           OutboxDrain(
             database: database,
             config: config,
             api: api,
             landTableDiscounts: landTableDiscounts,
           ).run;

  final SqlDatabase _db;
  final DeploymentConfig config;
  final PosCloudApi api;
  final DeviceTokenVault vault;
  final TerminalProfile profile;

  /// Poked after any pass that changed local state — delivered sales, a
  /// re-seeded catalog — so providers can invalidate what they cache.
  final void Function(SyncOutcome outcome)? onChanged;

  final Future<DrainReport> Function({bool restRefused, bool platformAnswered}) _drain;
  final double Function() _random;
  Future<SyncOutcome>? _running;

  /// Whether [_running] is a pass the timer started, which does less than one
  /// somebody asked for: see [_pass].
  bool _runningTimed = false;

  /// The next timed pass. Null until [start], so a till on manual sync has none.
  Timer? _next;
  bool _started = false;
  bool _disposed = false;

  /// Passes in a row that did not reach the platform.
  int _failures = 0;

  /// Writes a bundle into the till. Injected only by tests, to make it fail.
  final Future<SeedReport> Function(BootstrapBundle bundle)? seedBundle;

  /// The platform holds a newer bundle than this till could apply. See
  /// [SyncOutcome.behindPlatform] for when it is set and cleared.
  bool _behind = false;

  /// Whether the last pass reached the platform. Starts true, as the pill
  /// does, so a till whose first pass goes through says nothing new.
  bool _reached = true;

  /// Kick a pass without waiting for it — what "Sync now" does.
  @override
  void kick() => unawaited(run());

  /// Begin the timed passes. Does nothing on a till set to manual sync.
  ///
  /// The timer used to live beside this class and followed only its own
  /// passes, so a sale whose nudged pass found nobody waited for a timer set
  /// hours earlier (pos-reconnect-sync).
  void start() {
    if (config.syncPolicy != SyncPolicy.automatic) return;
    if (_started || _disposed) return;
    _started = true;
    _schedule(SyncSchedule.first);
  }

  void _schedule(Duration wait) {
    _next?.cancel();
    if (!_started || _disposed) return;
    _next = Timer(wait, () {
      if (_running != null) return; // Its end sets the timer again.
      // The next pass is already set; the message without any values, which
      // can be PIN hashes ([withoutValues]).
      _begin(timed: true).then<void>(
        (_) {},
        onError: (Object error) => debugPrint(
          'sync ✗ pass failed: ${error.runtimeType}: ${withoutValues(error)}',
        ),
      );
    });
  }

  Timer? _nudge;
  DateTime? _lastPass;

  /// Ask for a pass soon, because something just changed that the platform
  /// should hear about: a sale, a shift, a cash movement, a customer — or a
  /// till arriving at its lock screen, where a PIN set on the dashboard a
  /// minute ago is exactly what it needs.
  ///
  /// Debounced and rate-limited by [SyncSchedule.nudgeAfter], and only on
  /// the automatic policy: a till whose operator chose to sync by hand is
  /// not synced behind their back. Before this, "automatic" meant one pass
  /// at launch and one every four hours, so a sale rung up at noon reached
  /// the dashboard at four, and a cashier added on the dashboard could not
  /// sign in until the till was restarted (16 Oct 2026).
  @override
  void nudge({DateTime Function() now = DateTime.now}) {
    if (config.syncPolicy != SyncPolicy.automatic) return;
    if (_nudge != null || _disposed) return;
    final wait = SyncSchedule.nudgeAfter(lastPass: _lastPass, now: now());
    _nudge = Timer(wait, () {
      _nudge = null;
      // What was just queued may be too late for a pass already reading the
      // queue, so it gets one of its own afterwards.
      if (_running case final running?) {
        running.whenComplete(nudge).ignore();
        return;
      }
      kick();
    });
  }

  /// Whether a nudge is waiting to run.
  @override
  bool get nudgePending => _nudge != null;

  /// How long ago the last pass finished, or null before the first.
  @override
  Duration? get sinceLastPass {
    final last = _lastPass;
    return last == null ? null : DateTime.now().difference(last);
  }

  @override
  void dispose() {
    _disposed = true;
    _next?.cancel();
    _nudge?.cancel();
    _nudge = null;
  }

  /// Run one pass, or join the one already running. A timed pass may leave
  /// records out, so somebody who asks during one gets a full pass after it.
  @override
  Future<SyncOutcome> run() {
    final running = _running;
    if (running == null) return _begin(timed: false);
    if (!_runningTimed || _disposed) return running;
    Future<SyncOutcome> full() => _disposed ? running : run();
    return running.then((_) => full(), onError: (_) => full());
  }

  Future<SyncOutcome> _begin({required bool timed}) {
    _next?.cancel();
    _runningTimed = timed;
    return _running = _passThenSchedule(timed: timed);
  }

  Future<SyncOutcome> _passThenSchedule({required bool timed}) async {
    // What a pass that threw gets: the till's own database failed, and a loop
    // that stopped there would never send again.
    var wait = SyncSchedule.retry;
    try {
      final outcome = await _pass(timed: timed);
      final missed = !outcome.platformReached;
      _failures = missed ? _failures + 1 : 0;
      wait = SyncSchedule.after(outcome, failures: _failures);
      if (missed || outcome.drain.throttled) {
        wait = SyncSchedule.spread(wait, _random());
      }
      return outcome;
    } finally {
      _running = null;
      _lastPass = DateTime.now();
      _schedule(wait);
    }
  }

  /// [timed]: the till started this by itself. Such a pass sends nothing until
  /// the platform has answered the heartbeat, so an offline till asks one tiny
  /// question a minute, and it lets refused records rest.
  Future<SyncOutcome> _pass({required bool timed}) async {
    // The mode half is a guard kept on purpose (pos-split-apps, stage 4): in
    // this app it is always cloud, but a pass is the one place a heartbeat and
    // a drain start, and an offline config must stop it here whoever built it.
    if (!config.mode.syncsSalesToPlatform || !vault.isSet) {
      return const SyncOutcome(drain: DrainReport());
    }

    var reseeded = false;
    var tokenRejected = false;
    final wasBehind = _behind;

    final heartbeat = await api.heartbeat(await _heartbeatPayload());
    if (heartbeat.status == 401) {
      tokenRejected = true;
    } else if (heartbeat.ok) {
      final version = switch (heartbeat.body['config_version']) {
        final int v => v,
        final String v => int.tryParse(v),
        _ => null,
      };
      if (version != null && version > await _localConfigVersion()) {
        reseeded = await _refreshBootstrap(version);
        _behind = !reseeded;
      } else if (version != null) {
        _behind = false;
      }
    }
    // A failed heartbeat is stale information, not lost money (POS-BE-022):
    // the drain still runs when somebody asked for this pass.
    final skip = tokenRejected || (timed && !heartbeat.parsed);
    final drain = skip
        ? const DrainReport()
        : await _drain(
            restRefused: timed,
            platformAnswered: heartbeat.parsed,
          );

    // After the bundle, because the bundle is what names the logo; and on every
    // pass, because a download that failed last time is still owed. Cheap when
    // there is nothing to fetch: one indexed row read.
    final logoChanged = skip ? false : await _syncLogo();

    // Reached = the platform answered (XORD-104): a JSON reply of any status.
    // A 401 or a 422 is the platform saying something else, not the network
    // being down. A reply that is not JSON — a hotel Wi-Fi sign-in page, a
    // proxy's error page — is something else on the path answering for it,
    // and counts as not reached, the same rule the drain applies before it
    // believes a 2xx (D4).
    final wasReached = _reached;
    _reached = heartbeat.parsed && !drain.wentOffline;

    final outcome = SyncOutcome(
      drain: drain,
      reseeded: reseeded,
      deviceTokenRejected: tokenRejected,
      heartbeatOk: heartbeat.ok,
      logoChanged: logoChanged,
      behindPlatform: _behind,
      platformReached: _reached,
    );
    // A till that is behind is reported on every pass, not only when it falls
    // behind: the screen is rebuilt from each outcome, and one that changed
    // nothing else must not leave the warning to whichever pass came before.
    if (reseeded ||
        logoChanged ||
        drain.delivered > 0 ||
        tokenRejected ||
        _behind ||
        _behind != wasBehind ||
        // Only on a change: a till that stays offline for an hour is not news
        // every twenty seconds, and the pill keeps the last answer.
        _reached != wasReached) {
      onChanged?.call(outcome);
    }
    return outcome;
  }

  Future<bool> _syncLogo() async {
    final businessId = profile.businessId;
    if (businessId == null) return false;
    return LogoSync(
      database: _db,
      config: config,
      businessId: businessId,
      platformBase: api.baseUrl,
    ).run();
  }

  /// Fetch and apply the platform's bundle; true when it landed.
  ///
  /// Every way it can fail is said on the console, once per pass: the reply,
  /// the shape, the seeder's refusal or the exception it threw. Only the kind
  /// and message of an exception, never the bundle, which carries PIN hashes.
  /// The catalog the till already has keeps selling either way, and the pill
  /// says the till is behind (XORD-098); the next pass tries again.
  Future<bool> _refreshBootstrap(int wanted) async {
    void failed(String why) =>
        debugPrint('sync ✗ bundle v$wanted not applied: $why');

    final reply = await api.bootstrap();
    if (!reply.ok) {
      failed('the platform answered ${reply.status ?? 'nothing'}');
      return false;
    }
    final bundle = BootstrapBundle.tryParse(reply.body);
    if (bundle == null) {
      failed('the reply is not a bundle');
      return false;
    }
    try {
      final seed =
          seedBundle ?? BootstrapSeeder(database: _db, config: config).seed;
      final report = await seed(bundle);
      if (!report.applied) {
        failed('skipped (${report.reason}, bundle v${bundle.configVersion})');
      }
      return report.applied;
    } on Object catch (error) {
      failed('${error.runtimeType}: ${withoutValues(error)}');
      return false;
    }
  }

  /// An error's text up to the values it was called with. SQLite's names the
  /// statement and then lists its parameters, and a failed staff upsert's
  /// parameters are PIN salts and hashes: the statement is what a person
  /// debugging needs, the values are what nobody should find in a log.
  @visibleForTesting
  static String withoutValues(Object error) {
    final text = '$error';
    final cut = text.indexOf(', parameters:');
    return cut < 0 ? text : text.substring(0, cut);
  }

  /// When the platform's bundle — menu, staff, floor, money rules — was last
  /// written into this till. Null when it never has been, or the read failed.
  ///
  /// The back office's Home shows it as "last sync". Not the time of the last
  /// sales drain, which nothing records: the pending count beside it is the
  /// honest answer to "has my money gone up", and a timestamp of a pass that
  /// sent nothing would say a till was fine while it held a day of sales.
  @override
  Future<DateTime?> lastSyncedAt() async {
    final businessId = profile.businessId;
    if (businessId == null) return null;
    try {
      final rows = await _db.query(
        config,
        'SELECT bootstrap_synced_at FROM pos_cloud_state '
        'WHERE business_id = @restaurant',
        parameters: {'restaurant': businessId},
      );
      return rows.isEmpty ? null : (rows.first.dateTimeOrNull(0))?.toLocal();
    } on Object {
      return null;
    }
  }

  Future<int> _localConfigVersion() async {
    final businessId = profile.businessId;
    if (businessId == null) return -1;
    try {
      final rows = await _db.query(
        config,
        'SELECT config_version FROM pos_cloud_state WHERE business_id = @restaurant',
        parameters: {'restaurant': businessId},
      );
      return rows.isEmpty ? -1 : rows.first[0] as int;
    } on Object {
      return -1;
    }
  }

  /// Deliberately tiny, never carries a sale (POS-BE-022). `pending_count` and
  /// `oldest_pending_at` are the two fields Super Admin actually watches:
  /// unsynced money, per till, in real time.
  ///
  /// **Pending is what the drain will try; held is reported beside it.** Both
  /// used to be one number, so a single refused sale made `oldest_pending_at`
  /// the date of that sale for ever and the fleet view showed a till weeks
  /// behind that was in fact current (D8). Splitting them keeps the headline
  /// honest — "is this till's money moving" — while `held_count` is the money
  /// that is stuck, which is what support needs to ring about. Additive: a
  /// platform that has not added the column ignores the key.
  @visibleForTesting
  Future<Map<String, Object?>> heartbeatPayload() => _heartbeatPayload();

  Future<Map<String, Object?>> _heartbeatPayload() async {
    int pending = 0;
    int held = 0;
    String? oldest;
    bool shiftOpen = false;
    int? moneyRevision;
    try {
      final rows = await _db.query(
        config,
        '''
        SELECT count(*) FILTER (WHERE quarantined_at IS NULL),
               min(enqueued_at) FILTER (WHERE quarantined_at IS NULL),
               count(*) FILTER (WHERE quarantined_at IS NOT NULL)
        FROM (
          SELECT enqueued_at, quarantined_at FROM pos_outbox
           WHERE business_id = @restaurant AND delivered_at IS NULL
          UNION ALL
          SELECT enqueued_at, quarantined_at FROM pos_sync_outbox
           WHERE business_id = @restaurant AND delivered_at IS NULL
        ) owed
        ''',
        parameters: {'restaurant': profile.businessId},
      );
      pending = rows.first[0] as int;
      oldest = (rows.first.dateTimeOrNull(1))?.toUtc().toIso8601String();
      held = rows.first[2] as int;

      final shifts = await _db.query(
        config,
        'SELECT money_payload FROM pos_shifts WHERE terminal_id::text = @terminal '
        'AND closed_at IS NULL LIMIT 1',
        parameters: {'terminal': profile.terminalId},
      );
      shiftOpen = shifts.isNotEmpty;
      // tax-change-safety: the open shift's pinned settings, else the live
      // ones; the platform lists tills still selling with earlier settings.
      moneyRevision = shiftOpen
          ? OutboxDrain.moneyRevisionOf(shifts.first[0])
          : null;
      if (moneyRevision == null && profile.businessId != null) {
        final live = await _db.query(
          config,
          'SELECT payload FROM pos_money_config WHERE business_id = @b',
          parameters: {'b': profile.businessId},
        );
        if (live.isNotEmpty) {
          moneyRevision = OutboxDrain.moneyRevisionOf(live.first[0]);
        }
      }
    } on Object {
      // A heartbeat that cannot read its own database still says "alive".
    }

    return {
      'terminal_id': profile.terminalId,
      'app_version': posAppVersion,
      'platform': Platform.operatingSystem,
      'deployment_mode': config.mode.wire,
      'sync_policy': config.syncPolicy.wire,
      'pending_count': pending,
      'oldest_pending_at': oldest,
      'held_count': held,
      'shift_open': shiftOpen,
      'money_revision': ?moneyRevision,
    };
  }
}
