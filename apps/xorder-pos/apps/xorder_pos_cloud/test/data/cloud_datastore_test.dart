import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/backup/backup_service.dart';
import 'package:shared_module/data/config/secret_store.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/postgres/postgres_admin_repositories.dart';
import 'package:shared_module/data/postgres/postgres_backup_repository.dart';
import 'package:shared_module/domain/models/backup.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/data/sqlite/sqlite_database.dart';
import 'package:shared_module/data/sqlite/sqlite_migrator.dart';
import 'package:xorder_pos_cloud/data/local/cloud_datastore.dart';
import 'package:xorder_pos_test_support/fakes.dart' show InMemorySecretStore;

/// A cloud till keeps its data in an encrypted SQLite file
/// (pos-cloud-single-till-sqlite, stage 5). No PostgreSQL is involved.
void main() {
  const config = DeploymentConfig(mode: DeploymentMode.cloud);
  late Directory dir;
  late InMemorySecretStore secrets;
  late KeyedSecretStore keys;
  late SqliteDatabase database;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('pos_cloud_store_');
    secrets = InMemorySecretStore();
    keys = KeyedSecretStore(secrets, 'pos_cloud_data_key');
    database = SqliteDatabase(
      path: '${dir.path}/$cloudDataFileName',
      key: keys.read,
    );
  });
  tearDown(() async {
    await database.close();
    await dir.delete(recursive: true);
  });

  group('setup prepares the file', () {
    test('a first run makes a key and the whole schema; a second changes '
        'nothing', () async {
      final store = CloudDatastore(database: database, keys: keys);

      final first = await store.prepare(config);
      expect(first.created, isTrue);
      expect(first.migrations, greaterThan(60));
      expect(await keys.read(), matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(File('${dir.path}/$cloudDataFileName').existsSync(), isTrue);

      final again = await store.prepare(config);
      expect(again.created, isFalse);
      expect(again.migrations, 0);
    });

    test('the defaults a cloud till needs are seeded into the file', () async {
      await CloudDatastore(database: database, keys: keys).prepare(config);
      final business = await LocalBootstrap(
        database,
      ).seedBusiness(config, slug: 'cafe-nile', name: 'Cafe Nile');

      await cloudDefaultsSeeder(database)(config, '', business);

      final reasons = await database.query(
        config,
        'SELECT count(*) FROM pos_reason_codes WHERE business_id = @b',
        parameters: {'b': business},
      );
      expect(reasons.single[0], greaterThan(0));
      final orderTypes = await database.query(
        config,
        'SELECT count(*) FROM pos_order_types WHERE business_id = @b',
        parameters: {'b': business},
      );
      expect(orderTypes.single[0], greaterThan(0));
    });
  });

  // XORD-133, the half that heals tills already in the field: a file set up
  // by a build whose wizard never seeded the defaults has a business and no
  // reasons, so every refund is refused. Opening the file is what writes them
  // — no button for the owner to find, and nothing for support to explain.
  group('opening the file', () {
    Future<int> count(SqliteDatabase db, String table) async =>
        (await db.query(config, 'SELECT count(*) FROM $table')).single[0]!
            as int;

    test('gives a file with no reasons its defaults, and a second open adds '
        'nothing', () async {
      await CloudDatastore(database: database, keys: keys).prepare(config);
      await LocalBootstrap(
        database,
      ).seedBusiness(config, slug: 'cafe-nile', name: 'Cafe Nile');
      expect(await count(database, 'pos_reason_codes'), 0);
      expect(await count(database, 'pos_order_types'), 0);
      await database.close();

      // The way the app opens it (`cloudDatabaseProvider`).
      final first = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      final reasons = await count(first, 'pos_reason_codes');
      expect(reasons, greaterThan(0));
      expect(
        (await first.query(
          config,
          "SELECT count(*) FROM pos_reason_codes WHERE scope = 'refund'",
        )).single[0],
        greaterThan(0),
      );
      final orderTypes = await count(first, 'pos_order_types');
      expect(orderTypes, greaterThan(0));
      // An owner's rename survives the next open: the seed inserts what is
      // missing and touches nothing that is there.
      await first.query(
        config,
        "UPDATE pos_reason_codes SET name_en = 'Cold food' "
        "WHERE id = (SELECT min(id) FROM pos_reason_codes)",
      );
      await first.close();

      final second = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      expect(await count(second, 'pos_reason_codes'), reasons);
      expect(await count(second, 'pos_order_types'), orderTypes);
      expect(
        (await second.query(
          config,
          'SELECT name_en FROM pos_reason_codes '
          'WHERE id = (SELECT min(id) FROM pos_reason_codes)',
        )).single[0],
        'Cold food',
      );
      await second.close();
    });

    test('a file with no schema yet opens, and is left alone', () async {
      await keys.write(newSqliteKey());
      final fresh = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      // Setup's first statement: the open must not fail it.
      expect(
        (await fresh.query(config, 'SELECT count(*) FROM sqlite_master'))
            .single[0],
        0,
      );
      await fresh.close();
    });
  });

  // XORD-141: a till already in a restaurant that updates to a build with a
  // new migration. Nothing but the wizard and provisioning used to migrate
  // the file, so it kept its old schema and failed wherever it read what was
  // new — and seeding the free-bill reasons at open ran into the old CHECK.
  group('opening a file an older build set up', () {
    final upTo69 = [
      for (final m in posMigrations)
        if (m.version <= 69) m,
    ];

    Future<Set<int>> versions(SqliteDatabase db) async => {
      for (final row in await db.query(
        config,
        'SELECT version FROM schema_migrations',
      ))
        row[0]! as int,
    };

    /// A file as a build that stopped at migration 69 left it: a business,
    /// a pay-out filed under reason 41, and its other defaults seeded.
    Future<void> fileAt69() async {
      await keys.write(newSqliteKey());
      await SqliteMigrator(database, migrations: upTo69).migrate(config);
      await database.runTx(config, (tx) async {
        await tx.execute(
          "INSERT INTO pos_businesses (id, slug, name) "
          "VALUES (1, 'nile', 'Nile')",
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
          "INSERT INTO pos_reason_codes (id, business_id, scope, code, "
          "name_en) VALUES (41, 1, 'pay_out', 'supplier', 'Supplier payment')",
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
          "INSERT INTO pos_cash_movements (business_id, branch_id, "
          "terminal_id, shift_id, kind, amount_minor, reason_id, user_id) "
          "VALUES (1, 1, 't1', 3, 'pay_out', 5000, 41, 7)",
        );
      });
      await database.close();
    }

    test('is brought up to this build before anything reads it, keeping its '
        'data, and seeded with the free-bill reasons', () async {
      await fileAt69();

      final opened = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      expect(await versions(opened), {
        for (final m in posMigrations) m.version,
      });
      // The pay-out still names its reason, under the same id.
      expect(
        (await opened.query(
          config,
          'SELECT count(*) FROM pos_cash_movements m '
          'JOIN pos_reason_codes r ON r.id = m.reason_id '
          "WHERE r.id = 41 AND r.code = 'supplier'",
        )).single[0],
        1,
      );
      expect(await opened.query(config, 'PRAGMA foreign_key_check'), isEmpty);
      // What migration 70 added is there to read.
      expect(
        (await opened.query(
          config,
          'SELECT count(*) FROM pos_order_free_bills',
        )).single[0],
        0,
      );
      expect(
        (await opened.query(
          config,
          "SELECT count(*) FROM pos_reason_codes WHERE scope = 'free_bill'",
        )).single[0],
        greaterThan(0),
      );
      // And the seed at open, which needs the wider CHECK, ran after it.
      expect(
        (await opened.query(
          config,
          "SELECT count(*) FROM pos_reason_codes WHERE scope = 'refund'",
        )).single[0],
        greaterThan(0),
      );
      final stamped = await opened.query(
        config,
        'SELECT version, applied_at FROM schema_migrations ORDER BY version',
      );
      await opened.close();

      // Up to date, the next open migrates nothing: not a row recorded, not
      // a time restamped.
      final again = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      final restamped = await again.query(
        config,
        'SELECT version, applied_at FROM schema_migrations ORDER BY version',
      );
      expect(
        [for (final r in restamped) '${r[0]} ${r[1]}'],
        [for (final r in stamped) '${r[0]} ${r[1]}'],
      );
      await again.close();
    });

    test('a migration that fails stops the till at the open and leaves the '
        'file as it was', () async {
      await fileAt69();
      // 70 is real and rebuilds the reason table; 9001 has no SQLite
      // counterpart, so it fails after 70's statements have run.
      final failing = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
        migrations: [
          ...posMigrations,
          const PosMigration(9001, 'one this file cannot take', []),
        ],
      );
      await expectLater(
        failing.query(config, 'SELECT count(*) FROM pos_orders'),
        throwsA(isA<PosDbException>()),
      );
      // Not once and then on the old schema: every statement after is
      // refused too, so nothing is sold on a file this build cannot use.
      await expectLater(
        failing.query(config, 'SELECT count(*) FROM pos_orders'),
        throwsA(isA<PosDbException>()),
      );
      await failing.close();

      final plain = SqliteDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      expect(await versions(plain), {for (final m in upTo69) m.version});
      expect(
        (await plain.query(
          config,
          "SELECT count(*) FROM sqlite_master WHERE name IN "
          "('pos_order_free_bills', 'pos_reason_codes_before_70')",
        )).single[0],
        0,
      );
      expect(
        (await plain.query(
          config,
          "SELECT name_en FROM pos_reason_codes WHERE id = 41",
        )).single[0],
        'Supplier payment',
      );
      // Still the old CHECK: 70's rebuild went back with the rest.
      await expectLater(
        plain.query(
          config,
          "INSERT INTO pos_reason_codes (business_id, scope, code, name_en) "
          "VALUES (1, 'free_bill', 'x', 'X')",
        ),
        throwsA(isA<PosDbException>()),
      );
      await plain.close();
    });

    test('a schema with no business yet is left for setup to finish',
        () async {
      await keys.write(newSqliteKey());
      await SqliteMigrator(database, migrations: upTo69).migrate(config);
      await database.close();

      final opened = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
      );
      expect(await versions(opened), {for (final m in upTo69) m.version});
      await opened.close();
    });

    // The claim the start screen makes: a file that cannot be brought up to
    // this build is "can't open its database" (`DatabaseUnavailable`, drawn
    // from `sessionProvider`'s error), not a till that signs somebody in.
    test('the failure reaches the session the start screen reads', () async {
      await fileAt69();
      final failing = openCloudDatabase(
        path: '${dir.path}/$cloudDataFileName',
        key: keys.read,
        migrations: [
          ...posMigrations,
          const PosMigration(9001, 'one this file cannot take', []),
        ],
      );
      addTearDown(failing.close);
      final container = ProviderContainer(
        overrides: [
          appModeProvider.overrideWithValue(DeploymentMode.cloud),
          posDatabaseProvider.overrideWithValue(failing),
        ],
      );
      addTearDown(container.dispose);
      container.read(deploymentProvider.notifier).apply(config);
      container
          .read(terminalProfileProvider.notifier)
          .apply(
            const TerminalProfile(
              businessId: 1,
              branchId: 1,
              branchCode: 'MAIN',
              branchName: 'Main',
              terminalName: 'Till 1',
              terminalId: 't1',
              provisioned: true,
            ),
          );

      await expectLater(
        container.read(sessionProvider.future),
        throwsA(
          isA<PosDbException>().having(
            (e) => e.failure,
            'failure',
            PosDbFailure.query,
          ),
        ),
      );
    });
  });

  test('the day-close backup is a verified, encrypted copy of the file',
      () async {
    await CloudDatastore(database: database, keys: keys).prepare(config);
    final boot = LocalBootstrap(database);
    final business = await boot.seedBusiness(
      config,
      slug: 'cafe-nile',
      name: 'Cafe Nile',
    );
    final branch = await boot.seedBranch(
      config,
      businessId: business,
      name: 'Maadi',
      code: 'MAADI',
    );
    final roles = await boot.seedSystemRoles(config, business);
    await boot.seedOwner(
      config,
      businessId: business,
      branchId: branch,
      roleId: roles.ids['owner']!,
      name: 'Nour',
      username: 'nour',
      pin: '4829',
    );
    final ownerId = (await database.query(
      config,
      "SELECT id FROM pos_users WHERE username = 'nour'",
    )).single[0]! as int;

    final backups = '${dir.path}/backups';
    final service = BackupService(
      database: database,
      config: config.copyWith(databaseName: 'xorder_pos_cloud'),
      businessId: business,
      branchId: branch,
      directory: backups,
      backups: PostgresBackupRepository(
        database: database,
        config: config,
        businessId: business,
        branchId: branch,
      ),
      audit: PostgresAuditRepository(
        database: database,
        config: config,
        businessId: business,
        branchId: branch,
      ),
      snapshot: cloudSnapshot(database, keys),
    );

    final record = await service._takeForTest(
      PosStaff(id: ownerId, name: 'Nour'),
    );
    expect(record.outcome, BackupOutcome.verified, reason: '${record.detail}');
    expect(record.filePath, endsWith('.db'));
    expect(File(record.filePath).existsSync(), isTrue);
    // Encrypted like the original: not a plain SQLite file.
    final header = await File(record.filePath).openRead(0, 15).first;
    expect(String.fromCharCodes(header), isNot('SQLite format 3'));
  });
}

extension on BackupService {
  /// A day-close copy, as `DayCloseDialog` takes one.
  Future<BackupRecord> _takeForTest(PosStaff by) async {
    final result = await take(by: by, trigger: BackupTrigger.dayClose);
    return result.value!;
  }
}
