@Tags(['integration'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/config/terminal_profile.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/cloud/device_token_vault.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:xorder_pos_cloud/data/cloud/cloud_sync.dart';
import 'package:xorder_pos_test_support/pg_fixture.dart';

/// tax-change-safety stage 8: the heartbeat names the money revision the till
/// sells with — its open shift's pinned copy, else the live settings — so the
/// dashboard can list tills still on earlier settings. Both engines.
void main() {
  if (PgFixture.host == null) {
    test(
      'heartbeat money revision (skipped — set POS_PG_HOST or '
      'POS_TEST_ENGINE=sqlite)',
      () {},
      skip: true,
    );
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late DeploymentConfig cloud;
  late int businessId;
  late String terminalId;

  setUp(() async {
    pg = await PgFixture.open('heartbeat_money_revision');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');
    cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
    businessId =
        (await db.query(
              pg.config,
              "INSERT INTO pos_businesses (slug, name) VALUES ('beat', 'Beat') RETURNING id",
            )).first[0]!
            as int;
    final branchId =
        (await db.query(
              pg.config,
              "INSERT INTO pos_branches (business_id, code, name) VALUES (@r, 'B', 'B') RETURNING id",
              parameters: {'r': businessId},
            )).first[0]!
            as int;
    terminalId =
        (await db.query(
              pg.config,
              'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
              "VALUES (gen_random_uuid(), @r, @b, 'Till') RETURNING id::text",
              parameters: {'r': businessId, 'b': branchId},
            )).first[0]!
            as String;
  });

  tearDown(() => pg.close());

  CloudSync sync() => CloudSync(
    database: db,
    config: cloud,
    api: PosCloudApi(baseUrl: 'http://127.0.0.1:9'),
    vault: DeviceTokenVault(),
    profile: TerminalProfile(
      businessId: businessId,
      terminalId: terminalId,
      provisioned: true,
    ),
  );

  Future<void> live(int revision) => db.query(
    pg.config,
    'INSERT INTO pos_money_config (business_id, payload, synced_at) '
    'VALUES (@r, @p, now())',
    parameters: {
      'r': businessId,
      'p': jsonEncode({'revision': revision, 'tax_rules': [], 'charges': []}),
    },
  );

  Future<void> openShiftPinned(int revision) async {
    final staff =
        (await db.query(
              pg.config,
              'INSERT INTO pos_users (business_id, branch_id, name, username, pin_salt, pin_hash) '
              "SELECT @r, branch_id, 'Sara', 'sara', 's', 'h' FROM pos_terminals "
              'WHERE id::text = @t RETURNING id',
              parameters: {'r': businessId, 't': terminalId},
            )).first[0]!
            as int;
    await db.query(
      pg.config,
      'INSERT INTO pos_shifts (business_id, branch_id, terminal_id, opened_by, '
      '  client_transaction_id, money_payload) '
      'SELECT @r, branch_id, id, @s, gen_random_uuid(), @p FROM pos_terminals '
      'WHERE id::text = @t',
      parameters: {
        'r': businessId,
        's': staff,
        't': terminalId,
        'p': jsonEncode({'revision': revision, 'tax_rules': [], 'charges': []}),
      },
    );
  }

  test('with no shift open it names the live revision', () async {
    await live(5);

    final body = await sync().heartbeatPayload();

    expect(body['shift_open'], isFalse);
    expect(body['money_revision'], 5);
  });

  test('with a shift open it names the revision pinned on the shift', () async {
    await live(5);
    await openShiftPinned(4);

    final body = await sync().heartbeatPayload();

    expect(body['shift_open'], isTrue);
    expect(body['money_revision'], 4, reason: 'still selling with revision 4');
  });

  test('a till with no revision anywhere sends no key at all', () async {
    final body = await sync().heartbeatPayload();

    expect(body.containsKey('money_revision'), isFalse);
  });
}
