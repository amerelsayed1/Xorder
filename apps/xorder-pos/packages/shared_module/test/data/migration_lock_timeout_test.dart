@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:postgres/postgres.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-075: a migration gives up on a table it cannot lock, instead of
/// queueing every till behind it.
///
/// Migration 64 renames nearly every table in one transaction. An `ALTER` or a
/// rename waits for every till's open read on that table to finish, and while
/// it waits each new query from every till queues behind it. Until now the
/// only thing that ended the wait was the driver's 10-second query timeout on
/// the client — nothing in the database said so. With a lock timeout the
/// server gives up first, rolls the migration back whole, records nothing,
/// and it can be run again when the tills are closed.
void main() {
  if (PgFixture.host == null) {
    test('migration lock timeout (skipped — set POS_PG_HOST to run)', () {},
        skip: true);
    return;
  }
  if (PgFixture.onSqlite) {
    test('migration lock timeout (skipped on SQLite — PostgreSQL locks; a cloud till has one connection to its own file)', () {}, skip: true);
    return;
  }

  // Far above the real migrations and removed again, so no other suite ever
  // sees a database "ahead" of its build.
  const probeVersion = 900001;

  late PgFixture pg;
  late SqlDatabase db;

  setUp(() async {
    pg = await PgFixture.open('migration_lock_timeout');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
  });

  tearDown(() async {
    await db.query(
      pg.config,
      'DELETE FROM schema_migrations WHERE version = $probeVersion',
    );
    await db.query(
      pg.config,
      'ALTER TABLE pos_businesses DROP COLUMN IF EXISTS lock_probe',
    );
    await pg.close();
  });

  test('every migration runs with a lock timeout set', () async {
    // Asked of PostgreSQL inside the migrator's own transaction: a statement
    // that refuses to run when none is set.
    final applied = await PosMigrator(
      db,
      migrations: [
        ...posMigrations,
        const PosMigration(probeVersion, 'probe: is a lock timeout set', [
          '''
          DO \$probe\$ BEGIN
            IF current_setting('lock_timeout') IN ('0', '0ms') THEN
              RAISE EXCEPTION 'no lock timeout';
            END IF;
          END \$probe\$
          ''',
        ]),
      ],
    ).migrate(pg.config);
    expect(applied, [probeVersion]);
  });

  test('a table another connection is holding: the migration gives up, '
      'whole, and can be run again', () async {
    final holder = await Connection.open(
      Endpoint(
        host: pg.config.databaseHost,
        port: pg.config.databasePort,
        database: pg.config.databaseName,
        username: pg.config.databaseUser,
        password: PgFixture.password,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );
    addTearDown(holder.close);
    // A till in the middle of a long read: an open transaction that has
    // touched the table holds its lock until it ends.
    await holder.execute('BEGIN');
    await holder.execute('SELECT 1 FROM pos_businesses LIMIT 1');

    final migrator = PosMigrator(
      db,
      migrations: [
        ...posMigrations,
        const PosMigration(probeVersion, 'probe: needs the table', [
          'ALTER TABLE pos_businesses ADD COLUMN lock_probe integer',
        ]),
      ],
    );
    final started = DateTime.now();
    await expectLater(
      migrator.migrate(pg.config),
      throwsA(isA<PosDbException>()),
    );
    // Sooner than the driver's own query timeout (10 s, `PosDatabase`),
    // which was the only thing that ended the wait before: for those ten
    // seconds every till's next query on the table queued behind the ALTER.
    // Measured before the fix at about ten seconds.
    expect(
      DateTime.now().difference(started),
      lessThan(const Duration(seconds: 9)),
      reason: 'gave up on the lock, not on the driver',
    );
    final waiting = await holder.execute(
      "SELECT 1 FROM pg_locks WHERE NOT granted "
      "AND relation = 'pos_businesses'::regclass",
    );
    expect(waiting, isEmpty, reason: 'no statement still queued for the lock');
    final recorded = await db.query(
      pg.config,
      'SELECT 1 FROM schema_migrations WHERE version = $probeVersion',
    );
    expect(recorded, isEmpty, reason: 'nothing half-applied is recorded');

    // The till lets go; the same migration now goes through.
    await holder.execute('ROLLBACK');
    expect(await migrator.migrate(pg.config), [probeVersion]);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
