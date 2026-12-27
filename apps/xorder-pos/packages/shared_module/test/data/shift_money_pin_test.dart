@Tags(['integration'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/postgres_shift_repository.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/shift.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// tax-change-safety stage 6: a cloud till pins the money settings it has
/// when a shift opens, so a change saved mid-service waits for the next shift.
void main() {
  if (PgFixture.host == null) {
    test(
      'shift money pin (skipped — set POS_PG_HOST to run)',
      () {},
      skip: true,
    );
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late int businessId;
  late int branchId;
  late String terminalId;
  late PosStaff sara;

  setUp(() async {
    pg = await PgFixture.open('shift_money_pin');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');

    businessId =
        (await db.query(
              pg.config,
              "INSERT INTO pos_businesses (slug, name) VALUES ('pin', 'Pin') RETURNING id",
            )).first[0]
            as int;
    branchId =
        (await db.query(
              pg.config,
              "INSERT INTO pos_branches (business_id, code, name) VALUES (@r, 'PIN', 'Pin') RETURNING id",
              parameters: {'r': businessId},
            )).first[0]
            as int;
    terminalId =
        (await db.query(
              pg.config,
              'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
              "VALUES (gen_random_uuid(), @r, @b, 'Counter 1') RETURNING id::text",
              parameters: {'r': businessId, 'b': branchId},
            )).first[0]
            as String;
    final staffId =
        (await db.query(
              pg.config,
              'INSERT INTO pos_users (business_id, branch_id, name, username, pin_salt, pin_hash) '
              "VALUES (@r, @b, 'Sara', 'sara', 'salt', 'hash') RETURNING id",
              parameters: {'r': businessId, 'b': branchId},
            )).first[0]
            as int;
    sara = PosStaff(
      id: staffId,
      name: 'Sara',
      role: const PosRole(
        id: 1,
        code: SystemRoles.cashierCode,
        nameEn: 'Cashier',
        capabilities: SystemRoles.cashier,
      ),
    );
  });

  tearDown(() => pg.close());

  Future<void> storeMoney(Map<String, Object?> payload) => db.query(
    pg.config,
    'INSERT INTO pos_money_config (business_id, payload, synced_at) '
    'VALUES (@r, @p, now()) ON CONFLICT (business_id) DO UPDATE '
    'SET payload = @p, synced_at = now()',
    parameters: {'r': businessId, 'p': jsonEncode(payload)},
  );

  Future<Map<String, Object?>?> pinned(int shiftId) async {
    final raw = (await db.query(
      pg.config,
      'SELECT money_payload FROM pos_shifts WHERE id = @id',
      parameters: {'id': shiftId},
    )).first[0];
    return switch (raw) {
      null => null,
      final String s => (jsonDecode(s) as Map).cast<String, Object?>(),
      final Map m => m.cast<String, Object?>(),
      _ => throw StateError('unexpected $raw'),
    };
  }

  PostgresShiftRepository shifts(DeploymentMode mode) =>
      PostgresShiftRepository(
        database: db,
        config: pg.config.copyWith(mode: mode),
        businessId: businessId,
        branchId: branchId,
        terminalId: terminalId,
      );

  const exclusive = {
    'revision': 1,
    'tax_rules': [
      {'id': 1, 'name': 'VAT', 'rate_bp': 1400, 'mode': 'exclusive'},
    ],
    'charges': <Object?>[],
  };

  test('a cloud till pins the settings it has when the shift opens', () async {
    await storeMoney(exclusive);

    final shift = await shifts(DeploymentMode.cloud)
        .open(by: sara, openingFloat: Money.zero);

    // A sync mid-shift changes the live settings, not the pinned copy.
    await storeMoney({...exclusive, 'revision': 2});
    final pin = await pinned(shift.id);
    expect(pin?['revision'], 1);
    expect(
      (pin?['tax_rules'] as List).single,
      containsPair('mode', 'exclusive'),
    );
  });

  test('an offline till pins nothing and prices live, as before', () async {
    await storeMoney(exclusive);

    final shift = await shifts(DeploymentMode.offline)
        .open(by: sara, openingFloat: Money.zero);

    expect(await pinned(shift.id), isNull);
  });

  test('a cloud till never seeded opens a shift with nothing pinned', () async {
    final shift = await shifts(DeploymentMode.cloud)
        .open(by: sara, openingFloat: Money.zero);

    expect(await pinned(shift.id), isNull);
  });
}
