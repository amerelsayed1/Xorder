@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/config/terminal_profile.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/cloud/device_token_vault.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:shared_module/domain/models/sync_outcome.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_bundle.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_seeder.dart';
import 'package:xorder_pos_cloud/data/cloud/cloud_sync.dart';
import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-098: a till that cannot apply the platform's newer bundle says so.
///
/// On 14 Dec 2026 a cloud till's every bundle failed on a missing column. The
/// sync pass swallowed the exception and reported nothing, the pill said
/// "synced", and a PIN set on the dashboard never arrived: the cashier saw only
/// "wrong PIN". These drive the real pass over a real datastore, with the
/// platform faked and the seeder made to fail on demand. Runs on PostgreSQL,
/// and on the cloud till's SQLite with `POS_TEST_ENGINE=sqlite`.
void main() {
  if (PgFixture.host == null) {
    test('cloud sync behind (skipped — set POS_PG_HOST or POS_TEST_ENGINE=sqlite)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late DeploymentConfig cloud;
  late int businessId;
  late _Platform platform;
  late List<SyncOutcome> reported;
  late Object? seedFailure;

  setUp(() async {
    pg = await PgFixture.open('cloud_sync_behind');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');
    cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('behind', 'Behind') RETURNING id",
    )).first[0]! as int;
    await db.query(
      pg.config,
      'INSERT INTO pos_cloud_state (business_id, config_version, updated_at) '
      'VALUES (@r, 5, now())',
      parameters: {'r': businessId},
    );
    platform = _Platform();
    reported = [];
    seedFailure = null;
  });

  tearDown(() => pg.close());

  Future<CloudSync> till() async {
    final vault = DeviceTokenVault();
    await vault.accept('device-token');
    return CloudSync(
      database: db,
      config: cloud,
      api: platform,
      vault: vault,
      profile: TerminalProfile(
        businessId: businessId,
        terminalId: '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f98',
        provisioned: true,
      ),
      onChanged: reported.add,
      seedBundle: (bundle) async {
        if (seedFailure case final failure?) throw failure;
        return SeedReport.applied(bundle.configVersion);
      },
    );
  }

  test('a bundle the till cannot apply is reported, not called synced', () async {
    platform.version = 6;
    seedFailure = StateError('no such column: default_language');
    final sync = await till();

    final outcome = await sync.run();

    expect(platform.bootstraps, 1, reason: 'the heartbeat named a newer version');
    expect(outcome.reseeded, isFalse);
    expect(outcome.behindPlatform, isTrue);
    expect(
      reported.map((o) => o.behindPlatform),
      [true],
      reason: 'the screen hears it even though nothing else changed',
    );
  });

  test('stays reported while the platform cannot be reached', () async {
    platform.version = 6;
    seedFailure = StateError('no such column: default_language');
    final sync = await till();
    await sync.run();

    // Next pass: nobody answers. That says nothing about the bundle, so the
    // till is still behind and must not quietly go back to "synced".
    platform.heartbeatDown = true;
    final outcome = await sync.run();

    expect(platform.bootstraps, 1);
    expect(outcome.behindPlatform, isTrue);
    expect(reported.last.behindPlatform, isTrue);
  });

  test('clears itself when the next apply lands', () async {
    platform.version = 6;
    seedFailure = StateError('no such column: default_language');
    final sync = await till();
    await sync.run();

    seedFailure = null;
    final outcome = await sync.run();

    expect(outcome.reseeded, isTrue);
    expect(outcome.behindPlatform, isFalse);
    expect(reported.last.behindPlatform, isFalse, reason: 'the pill is told to go back');
  });

  test('clears itself when the platform says the till is current', () async {
    platform.version = 6;
    seedFailure = StateError('no such column: default_language');
    final sync = await till();
    await sync.run();

    // The owner reverted the change: the platform's version is the till's own.
    platform.version = 5;
    final outcome = await sync.run();

    expect(platform.bootstraps, 1);
    expect(outcome.behindPlatform, isFalse);
    expect(reported.last.behindPlatform, isFalse);
  });

  test('a seeder that declines the bundle counts as behind too', () async {
    platform.version = 6;
    final vault = DeviceTokenVault();
    await vault.accept('device-token');
    final sync = CloudSync(
      database: db,
      config: cloud,
      api: platform,
      vault: vault,
      profile: TerminalProfile(businessId: businessId, provisioned: true),
      onChanged: reported.add,
      seedBundle: (_) async => const SeedReport.skipped('incomplete'),
    );

    final outcome = await sync.run();

    expect(outcome.behindPlatform, isTrue);
  });

  test('a healthy pass reports nothing new', () async {
    platform.version = 5;
    final sync = await till();

    final outcome = await sync.run();

    expect(outcome.behindPlatform, isFalse);
    expect(reported, isEmpty, reason: 'no change, no rebuild');
  });

  // XORD-104: the pill's "offline" was never set by anything. These pin the
  // pass's half: whether it reached the platform, and that the screen hears
  // when that changes even if nothing else did.
  test('a pass that cannot reach the platform says so, and only on change',
      () async {
    platform.version = 5;
    final sync = await till();
    platform.heartbeatDown = true;

    final down = await sync.run();
    expect(down.platformReached, isFalse);
    expect(reported.map((o) => o.platformReached), [false],
        reason: 'nothing else changed, and the screen must still hear it');

    await sync.run();
    expect(reported, hasLength(1), reason: 'still down is not news');

    platform.heartbeatDown = false;
    final back = await sync.run();
    expect(back.platformReached, isTrue);
    expect(reported.map((o) => o.platformReached), [false, true]);
  });

  test('a page instead of the platform is not the platform', () async {
    // A hotel Wi-Fi sign-in page answers 200 with HTML. Calling that online
    // is the pill saying "synced" while nothing can leave.
    platform.version = 5;
    final sync = await till();
    platform.heartbeatPortal = true;

    expect((await sync.run()).platformReached, isFalse);
  });

  test('the log line keeps the statement and drops its values', () {
    const sqlite = 'SqliteException(1): while preparing statement, no such column: x\n'
        '  Causing statement: UPDATE pos_users SET pin_hash = ?1, parameters: secret-hash';
    expect(CloudSync.withoutValues(sqlite), isNot(contains('secret-hash')));
    expect(CloudSync.withoutValues(sqlite), contains('UPDATE pos_users'));
    expect(CloudSync.withoutValues('Bad state: x'), 'Bad state: x');
  });
}

/// The platform, as far as one sync pass talks to it.
class _Platform extends PosCloudApi {
  _Platform() : super(baseUrl: 'http://127.0.0.1:9');

  int version = 0;
  bool heartbeatDown = false;
  bool heartbeatPortal = false;
  int bootstraps = 0;

  @override
  Future<CloudReply> heartbeat(Map<String, Object?> payload) async => heartbeatDown
      ? const CloudReply.offline()
      : heartbeatPortal
      ? const CloudReply.malformed(200)
      : CloudReply(status: 200, body: {'config_version': version, 'terminal_status': 'active'});

  @override
  Future<CloudReply> bootstrap() async {
    bootstraps++;
    // Shape does not matter: the seeder is injected. Only that it parses.
    expect(BootstrapBundle.tryParse(<String, Object?>{'config_version': version}), isNotNull);
    return CloudReply(status: 200, body: {'config_version': version});
  }
}
