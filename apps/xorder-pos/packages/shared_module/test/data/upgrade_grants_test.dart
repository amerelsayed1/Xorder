@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/postgres/postgres_catalog_repository.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-079: does an offline branch database upgraded IN PLACE across
/// migration 67 give the till's role the new table?
///
/// Every catalogue load reads `pos_product_modifier_prices`. The grant is in
/// `LocalBootstrap.tillGrants`, which a fresh install applies — but a branch
/// that was trading before 67 meets the table through an upgrade, and if no
/// upgrade path re-applies the grants the menu does not load at the counter
/// while every superuser suite stays green.
///
/// So this builds the schema as it stood at 66, gives a role what a till of
/// that era could read (every table that existed, nothing created later),
/// upgrades the way an installed branch is upgraded, and then loads the menu
/// AS THAT ROLE through the real repository.
///
/// What this does not prove: the fixture's own user is a superuser, so who
/// OWNS the new table here is not who owns it at a business (`pos_admin`).
/// Ownership does not change what the till's role is granted, which is the
/// question; it is said so the result is not read for more than it is.
void main() {
  if (PgFixture.host == null) {
    test('upgrade grants (skipped — set POS_PG_HOST to run)', () {}, skip: true);
    return;
  }
  if (PgFixture.onSqlite) {
    test('upgrade grants (skipped on SQLite — PostgreSQL roles and grants; a cloud till has neither)', () {}, skip: true);
    return;
  }

  final role = PgFixture.roleFor('upgrade_grant_probe');
  const password = 'probe-only';

  late PgFixture pg;
  late SqlDatabase db;

  Future<void> dropRole() async {
    for (final statement in [
      'DROP OWNED BY "$role"',
      'DROP ROLE IF EXISTS "$role"',
    ]) {
      try {
        await db.query(pg.config, statement);
      } on Object {
        // Nothing to revoke, or nothing to drop.
      }
    }
  }

  setUp(() async {
    pg = await PgFixture.open('upgrade_grants');
    db = pg.database;
    // Rebuilt rather than truncated: a migration runs once per database.
    await db.query(pg.config, 'DROP SCHEMA public CASCADE');
    await db.query(pg.config, 'CREATE SCHEMA public');
    await PosMigrator(
      db,
      migrations: posMigrations.where((m) => m.version < 67).toList(),
    ).migrate(pg.config);

    await dropRole();
    await db.query(pg.config, 'CREATE ROLE "$role" LOGIN PASSWORD \'$password\'');
    // What a till of version 66 could read. Today's `tillGrants` cannot be
    // applied to this schema — its multi-table GRANTs name 67's table, which
    // is not there yet — so the era's grants are stood in for by "everything
    // that exists now". Broader than the real list, and blind to any table
    // created after it, which is exactly the property under test.
    for (final statement in [
      'GRANT USAGE ON SCHEMA public TO "$role"',
      'GRANT SELECT ON ALL TABLES IN SCHEMA public TO "$role"',
      'GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO "$role"',
    ]) {
      await db.query(pg.config, statement);
    }

    final business = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('upg', 'Upgrade') "
      'RETURNING id',
    )).first[0]! as int;
    final category = (await db.query(
      pg.config,
      'INSERT INTO pos_categories (business_id, name_en, slug) '
      "VALUES (@b, 'Drinks', 'drinks') RETURNING id",
      parameters: {'b': business},
    )).first[0]! as int;
    await db.query(
      pg.config,
      'INSERT INTO pos_products (business_id, category_id, name_en, price_minor) '
      "VALUES (@b, @c, 'Tea', 3000)",
      parameters: {'b': business, 'c': category},
    );
  });

  tearDown(() async {
    await dropRole();
    // Leave the shared database at the current schema for the next suite.
    await db.query(pg.config, 'DROP SCHEMA public CASCADE');
    await db.query(pg.config, 'CREATE SCHEMA public');
    await PosMigrator(db).migrate(pg.config);
    await pg.close();
  });

  /// The till's own configuration: the probe role signs in, the fixture's
  /// user stands in for the administrator the upgrade grants to.
  LocalBootstrap admin() => LocalBootstrap(db);

  Future<int> menuAsTheTill() async {
    final till = PosDatabase(credentials: InMemoryPosDbCredentials(password));
    try {
      final catalog = await PostgresCatalogRepository(
        database: till,
        config: pg.config.copyWith(databaseUser: role, tenantSlug: 'upg'),
      ).load();
      return catalog.products.length;
    } finally {
      await till.close();
    }
  }

  test('the back-office door upgrade (LocalBootstrap.upgrade) grants 67\'s '
      'table, and the menu loads as the till', () async {
    final applied = await admin().upgrade(
      pg.config,
      till: pg.config.copyWith(
        databaseUser: role,
        adminDatabaseUser: PgFixture.user,
      ),
    );
    expect(applied, contains(67));
    expect(await menuAsTheTill(), 1);
  });

  test('the installer\'s upgrade (migrate, then tillGrants — what '
      '`pos_migrate --grant-to` runs) grants 67\'s table', () async {
    final applied = await PosMigrator(db).migrate(pg.config);
    expect(applied, contains(67));
    await admin().applyGrants(
      pg.config,
      LocalBootstrap.tillGrants(
        database: pg.config.databaseName,
        role: role,
        cloudSeeding: false,
      ),
    );
    expect(await menuAsTheTill(), 1);
  });

  test('a database migrated WITHOUT the grants is repaired by the door, '
      'though there is nothing left to migrate', () async {
    // The hole this suite found. The schema can move on without the grants:
    // the setup wizard migrates and then stops before granting when the owner
    // typed is not the one already there (`AnotherOwnerActive`), `upgrade`'s
    // own grants can fail after its migration has committed, and `pos_migrate`
    // can be run without `--grant-to`. The door then found nothing to apply
    // and, before the fix, granted nothing either — so the menu stayed
    // unloadable at every till until somebody re-ran the installer.
    await PosMigrator(db).migrate(pg.config);
    // The state the till is left in: 67's table is there and it cannot read
    // it — and only it, so the assertions below are about that grant.
    await expectLater(
      menuAsTheTill(),
      throwsA(
        isA<PosDbException>()
            .having((e) => e.failure, 'failure', PosDbFailure.permissionDenied)
            .having(
              (e) => '${e.raw}',
              'raw',
              contains('pos_product_modifier_prices'),
            ),
      ),
    );

    final applied = await admin().upgrade(
      pg.config,
      till: pg.config.copyWith(
        databaseUser: role,
        adminDatabaseUser: PgFixture.user,
      ),
    );
    expect(applied, isEmpty, reason: 'nothing to migrate: only the grants');
    expect(await menuAsTheTill(), 1);
  });

  test('a till that holds every grant is not granted again', () async {
    // The other half: the door is visited all day, and the grants are only
    // run when something is missing.
    await admin().upgrade(
      pg.config,
      till: pg.config.copyWith(
        databaseUser: role,
        adminDatabaseUser: PgFixture.user,
      ),
    );
    expect(
      await admin().tillMissesAGrant(
        pg.config,
        role: role,
        cloudSeeding: false,
      ),
      isFalse,
    );
  });
}
