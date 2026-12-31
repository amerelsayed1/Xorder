@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/schema_providers.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/domain/models/schema_check.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-075: the schema check reads the real `schema_migrations`, on both
/// engines, and on PostgreSQL as the till's own role — the account a till
/// actually opens with, which holds no more than `tillGrants` gives it.
void main() {
  if (PgFixture.host == null) {
    test('schema versions (skipped — set POS_PG_HOST to run)', () {},
        skip: true);
    return;
  }

  final build = {for (final m in posMigrations) m.version};

  test('a database this build migrated reads as current', () async {
    final pg = await PgFixture.open('schema_versions_reader');
    addTearDown(pg.close);
    await PosMigrator(pg.database).migrate(pg.config);

    final applied = await readAppliedSchemaVersions(pg.database, pg.config);
    expect(applied, build);
    expect(
      SchemaCheck.compare(applied: applied, known: build).agreement,
      SchemaAgreement.current,
    );
  });

  test('the till\'s own role may ask', () async {
    final pg = await PgFixture.open('schema_versions_reader');
    addTearDown(pg.close);
    await PosMigrator(pg.database).migrate(pg.config);

    final role = PgFixture.roleFor('schema_reader_probe');
    const password = 'probe-only';
    Future<void> drop() async {
      for (final statement in [
        'DROP OWNED BY "$role"',
        'DROP ROLE IF EXISTS "$role"',
      ]) {
        try {
          await pg.database.query(pg.config, statement);
        } on Object {
          // Nothing to drop.
        }
      }
    }

    await drop();
    addTearDown(drop);
    await pg.database.query(
      pg.config,
      'CREATE ROLE "$role" LOGIN PASSWORD \'$password\'',
    );
    await LocalBootstrap(pg.database).applyGrants(
      pg.config,
      LocalBootstrap.tillGrants(
        database: pg.config.databaseName,
        role: role,
        cloudSeeding: false,
      ),
    );

    final till = PosDatabase(credentials: InMemoryPosDbCredentials(password));
    addTearDown(till.close);
    expect(
      await readAppliedSchemaVersions(
        till,
        pg.config.copyWith(databaseUser: role),
      ),
      build,
    );
  }, skip: PgFixture.onSqlite ? 'PostgreSQL roles; a cloud till has none' : false);
}
