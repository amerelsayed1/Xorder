import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/sql/sql.dart';
import 'package:shared_module/data/sqlite/sqlite_database.dart';
import 'package:shared_module/data/sqlite/sqlite_migrator.dart';

/// `sqliteUpgrades[70]` on a cloud till that already has a reason list in use
/// (XORD-107).
///
/// The upgrade rebuilds `pos_reason_codes` to widen its scope CHECK, and four
/// tables point at it. A fresh file proves nothing about that — it is the till
/// with a pay-out already filed under a reason that the rebuild could break,
/// by refusing to drop the table or by giving the reason back a new id.
void main() {
  const config = DeploymentConfig(mode: DeploymentMode.cloud);
  late Directory dir;
  late SqliteDatabase db;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pos_free_bill_upgrade_');
    final key = newSqliteKey();
    db = SqliteDatabase(path: '${dir.path}/till.db', key: () async => key);
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<int> scalar(String sql) async =>
      (await db.query(config, sql)).single[0]! as int;

  test('a till at 69 with a reason in use is rebuilt to 70 and keeps it',
      () async {
    final upTo69 = [
      for (final m in posMigrations)
        if (m.version <= 69) m,
    ];
    await SqliteMigrator(db, migrations: upTo69).migrate(config);

    await db.runTx(config, (tx) async {
      await tx.execute(
        "INSERT INTO pos_businesses (id, slug, name) VALUES (1, 'nile', 'Nile')",
      );
      await tx.execute(
        "INSERT INTO pos_branches (id, business_id, code, name) "
        "VALUES (1, 1, 'MAIN', 'Main')",
      );
      await tx.execute(
        "INSERT INTO pos_users (id, business_id, name, username, pin_salt, "
        "pin_hash) VALUES (7, 1, 'Mona', 'mona', 's', 'h')",
      );
      await tx.execute(
        "INSERT INTO pos_reason_codes (id, business_id, scope, code, name_en) "
        "VALUES (41, 1, 'pay_out', 'supplier', 'Supplier payment')",
      );
      await tx.execute(
        "INSERT INTO pos_terminals (id, business_id, branch_id, name) "
        "VALUES ('t1', 1, 1, 'Till 1')",
      );
      await tx.execute(
        "INSERT INTO pos_shifts (id, business_id, branch_id, terminal_id, "
        "opened_by) VALUES (3, 1, 1, 't1', 7)",
      );
      await tx.execute(
        "INSERT INTO pos_cash_movements (business_id, branch_id, terminal_id, "
        "shift_id, kind, amount_minor, reason_id, user_id) "
        "VALUES (1, 1, 't1', 3, 'pay_out', 5000, 41, 7)",
      );
    });

    // Before: the scope is refused, exactly as the baseline file says.
    await expectLater(
      db.runTx(
        config,
        (tx) => tx.execute(
          "INSERT INTO pos_reason_codes (business_id, scope, code, name_en) "
          "VALUES (1, 'free_bill', 'x', 'X')",
        ),
      ),
      throwsA(isA<PosDbException>()),
    );

    final ran = await PosMigrator(db).migrate(config);
    expect(ran, contains(70));

    // The reason the pay-out names is still there, under the same id.
    expect(
      await scalar(
        'SELECT count(*) FROM pos_cash_movements m '
        'JOIN pos_reason_codes r ON r.id = m.reason_id '
        "WHERE r.id = 41 AND r.code = 'supplier'",
      ),
      1,
    );
    // Nothing points nowhere.
    expect(await db.query(config, 'PRAGMA foreign_key_check'), isEmpty);
    // The picker's index came back with the table.
    expect(
      await scalar(
        "SELECT count(*) FROM sqlite_master WHERE type = 'index' "
        "AND name = 'pos_reason_codes_pick_idx'",
      ),
      1,
    );
    // The existing business got the four free-bill reasons, staff meal first.
    final seeded = await db.query(
      config,
      "SELECT code FROM pos_reason_codes WHERE scope = 'free_bill' "
      'ORDER BY sort_order',
    );
    expect(
      [for (final r in seeded) r[0]],
      ['staff_meal', 'complaint', 'owner_guest', 'promotion'],
    );
    // A new id does not reuse one the copy carried over.
    await db.runTx(
      config,
      (tx) => tx.execute(
        Sql.named(
          'INSERT INTO pos_reason_codes (business_id, scope, code, name_en) '
          "VALUES (1, 'free_bill', 'tasting', 'Tasting')",
        ),
      ),
    );
    expect(
      await scalar(
        "SELECT id FROM pos_reason_codes WHERE code = 'tasting'",
      ),
      greaterThan(41),
    );
  });
}
