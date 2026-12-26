import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/config/pos_db_secret_store.dart';
import 'package:shared_module/data/config/secret_store.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/sql/embedded_datastore.dart';
import 'package:shared_module/data/sql/sql.dart';
import 'package:shared_module/data/sqlite/sqlite_database.dart';

/// A cloud till's data: one encrypted SQLite file in the app's support folder
/// (pos-cloud-single-till-sqlite, owner decisions 2026-11-08).
///
/// No PostgreSQL, no installer step, no database password: the file is made
/// by the setup wizard's connecting step, keyed with 32 random bytes kept in
/// the OS secret store (Keychain on macOS, DPAPI on Windows), and every
/// repository reads and writes it through the same SQL the offline app runs
/// on PostgreSQL.

/// The file's name inside the app's support folder.
const cloudDataFileName = 'xorder_pos_cloud.db';

/// The secret store key the data file's key is kept under. Its presence is
/// also what tells a launch this till is set up (`runPos(embeddedDataKey:)`).
const cloudDataKeyName = 'pos_cloud_data_key';

/// Where the key for this till's data file is kept.
final cloudDataKeyStoreProvider = Provider<PosDbSecretStore>(
  (ref) => KeyedSecretStore(ref.watch(secretStoreProvider), cloudDataKeyName),
);

/// The data file, as the till's database.
final cloudDatabaseProvider = Provider<SqliteDatabase>((ref) {
  final keys = ref.watch(cloudDataKeyStoreProvider);
  final database = openCloudDatabase(
    locate: () async =>
        '${(await getApplicationSupportDirectory()).path}'
        '${Platform.pathSeparator}$cloudDataFileName',
    key: keys.read,
  );
  ref.onDispose(database.close);
  return database;
});

/// The till's data file as the app opens it — the one place it is opened, so
/// a test of what an open does goes through exactly this.
///
/// Every open first brings the file up to this build ([migrateCloudFileOnOpen],
/// which refuses the open if it cannot), then seeds the till's own defaults
/// ([seedCloudDefaultsOnOpen], which never does). In that order because a
/// default can need what a migration adds: the free-bill reasons (XORD-107)
/// break the CHECK of a file that has not had migration 70.
///
/// [migrations] is this build's list; a test passes another to make one fail.
SqliteDatabase openCloudDatabase({
  String? path,
  Future<String> Function()? locate,
  required Future<String?> Function() key,
  List<PosMigration> migrations = posMigrations,
}) => SqliteDatabase(
  path: path,
  locate: locate,
  key: key,
  upgrade: (database) => migrateCloudFileOnOpen(database, migrations),
  onOpen: seedCloudDefaultsOnOpen,
);

/// Brings a file an older build set up to this build's schema (XORD-141).
///
/// Only the setup wizard (`CloudDatastore.prepare`) and provisioning used to
/// migrate the file, and both run once. So a till already in a restaurant
/// that took an update kept its old schema and failed wherever it first read
/// something new. The alternative considered was the schema gate the offline
/// till stops at (`schemaCheckProvider`); its remedy is the Admin Mode door
/// upgrading a PostgreSQL server, which a file has no use for, so a cloud
/// till would have stopped on a screen telling the owner to do something
/// nobody can. Migrating here needs nobody, and a file is only ever opened
/// by this one till, so there is no other build to race or to disagree with.
///
/// Atomic because [SqliteDatabase.upgrade] runs it in one transaction and the
/// migrator's own `runTx` joins that transaction rather than starting
/// another: a migration that fails takes every one before it in this open
/// back with it, and the file stays at the version it was. The failure is
/// thrown, which keeps the till on the start screen's "can't open its
/// database" with the migrator's reason under it, rather than selling.
///
/// A file with no schema, or a schema and no business yet, is the wizard's
/// and provisioning's to finish, and is left alone: the migrator on an empty
/// file writes the whole baseline, which is setup's job, not an open's. A
/// file already at this build costs one read of `schema_migrations`.
Future<void> migrateCloudFileOnOpen(
  SqlDatabase database,
  List<PosMigration> migrations,
) async {
  const config = DeploymentConfig(mode: DeploymentMode.cloud);
  final tables = await database.query(
    config,
    "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name IN "
    "('schema_migrations', 'pos_businesses')",
  );
  if (tables.single[0] != 2) return;
  final businesses = await database.query(
    config,
    'SELECT count(*) FROM pos_businesses',
  );
  if (businesses.single[0] == 0) return;
  final applied = {
    for (final row in await database.query(
      config,
      'SELECT version FROM schema_migrations',
    ))
      row[0]! as int,
  };
  if (migrations.every((m) => applied.contains(m.version))) return;
  final ran = await PosMigrator(database, migrations: migrations).migrate(
    config,
  );
  debugPrint('cloud datastore: migrations $ran applied at open');
}

/// The till's own defaults (reasons, order types), written at every open for
/// whatever business the file holds — XORD-133's second half.
///
/// The wizard seeds them too, but a till set up by a build whose wizard did
/// not (it waited for an administrator password a file never has) sits in a
/// restaurant with no refund reasons, refusing every refund. Healing it at
/// the wizard would need somebody to know to press "Download menu"; healing
/// it here needs nobody. The cost is one `INSERT … ON CONFLICT DO NOTHING` per
/// default per start, which on a file the till already holds open is nothing.
///
/// Inserts only what is missing, so a renamed or retired reason stays as the
/// business left it. Runs after [migrateCloudFileOnOpen] has committed, so it
/// seeds into this build's schema. A file with no schema or no business yet
/// (setup's first open) is left alone; anything else that goes wrong is said
/// on the console and rolled back, never thrown — see
/// [SqliteDatabase.onOpen].
Future<void> seedCloudDefaultsOnOpen(SqlDatabase database) async {
  const config = DeploymentConfig(mode: DeploymentMode.cloud);
  try {
    final tables = await database.query(
      config,
      "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name IN "
      "('pos_businesses', 'pos_reason_codes', 'pos_order_types')",
    );
    if (tables.single[0] != 3) return;
    final businesses = await database.query(
      config,
      'SELECT id FROM pos_businesses ORDER BY id',
    );
    final seed = cloudDefaultsSeeder(database);
    for (final row in businesses) {
      await seed(config, '', row[0]! as int);
    }
  } on Object catch (error) {
    debugPrint('cloud datastore: defaults not seeded at open: $error');
    rethrow;
  }
}

/// Makes the file ready at setup: a key on first run, then the schema.
class CloudDatastore implements EmbeddedDatastore {
  CloudDatastore({required this.database, required this.keys});

  final SqlDatabase database;
  final PosDbSecretStore keys;

  @override
  Future<EmbeddedDatastoreReport> prepare(DeploymentConfig config) async {
    var created = false;
    if (await keys.read() == null) {
      await keys.write(newSqliteKey());
      created = true;
    }
    final ran = await PosMigrator(database).migrate(config);
    return EmbeddedDatastoreReport(
      created: created || ran.isNotEmpty && ran.first == 1,
      migrations: ran.length,
    );
  }
}

/// A copy for the day-close backup: the whole file, encrypted with the same
/// key, reopened to prove it reads, and its tables listed for verification.
Future<Set<String>> Function(File) cloudSnapshot(
  SqliteDatabase database,
  PosDbSecretStore keys,
) => (target) async {
  await database.copyTo(target.path);
  final copy = SqliteDatabase(path: target.path, key: keys.read);
  try {
    final rows = await copy.query(
      const DeploymentConfig(mode: DeploymentMode.cloud),
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    return {for (final row in rows) row[0]! as String};
  } finally {
    await copy.close();
  }
};

/// The till's own defaults (reasons, order types), written into the file the
/// till already has open — not over a second, administrator connection, which
/// is a PostgreSQL idea a file does not have.
Future<void> Function(DeploymentConfig, String, int) cloudDefaultsSeeder(
  SqlDatabase database,
) => (config, _, businessId) async {
  final bootstrap = LocalBootstrap(database);
  await bootstrap.seedReasonCodes(config, businessId);
  await bootstrap.seedOrderTypes(config, businessId);
};
