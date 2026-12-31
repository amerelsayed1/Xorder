import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/deployment.dart';
import '../data/postgres/migrations.dart';
import '../data/postgres/pos_database.dart';
import '../data/sql/sql.dart';
import '../domain/models/schema_check.dart';
import '../features/admin_mode/admin_session.dart';
import 'providers.dart';

/// The migrations this build carries, by version. A provider so a test can
/// stand in a list rather than depend on whatever the newest one is today.
final buildSchemaVersionsProvider = Provider<Set<int>>(
  (ref) => {for (final migration in posMigrations) migration.version},
);

/// How this till reads which migrations its database has applied, or null
/// when there is no database to ask — before setup, and in a widget test.
///
/// The till's own role, through the pool every other read uses: it is
/// granted SELECT on `schema_migrations` (`LocalBootstrap.tillGrants`) for
/// exactly this kind of question. A cloud till is not asked; see below.
final appliedSchemaVersionsReaderProvider =
    Provider<Future<Set<int>> Function()?>((ref) {
      final config = ref.watch(deploymentProvider);
      if (!ref.watch(setupCompleteProvider) ||
          PosDatabase.hostFor(config) == null) {
        return null;
      }
      // Not on a cloud till. Its database is a file only it opens, so there
      // is no other build to disagree with, and the file is brought up to
      // this build every time it is opened (XORD-141,
      // `migrateCloudFileOnOpen`); an upgrade that fails refuses the open,
      // which the start screen already explains (`DatabaseUnavailable`).
      // Gated here as well, the till would offer "update the database first",
      // whose remedy is the Admin Mode door upgrading PostgreSQL — nothing a
      // file has, so an owner could not act on it.
      if (ref.watch(embeddedDatastoreProvider) != null) return null;
      final database = ref.watch(posDatabaseProvider);
      return () => readAppliedSchemaVersions(database, config);
    });

/// The migrations [database] has applied, on either engine.
Future<Set<int>> readAppliedSchemaVersions(
  SqlDatabase database,
  DeploymentConfig config,
) async {
  final rows = await database.query(
    config,
    'SELECT version FROM schema_migrations',
  );
  return {for (final row in rows) row[0]! as int};
}

/// Whether this build and its database agree (XORD-075), or null when there
/// is nothing to compare.
///
/// Asked again whenever Admin Mode is entered or left, because the door is
/// where an installed till upgrades its database (`schemaUpgraderProvider`):
/// a till stopped for "update the database" opens the moment the owner has
/// done it there. `SchemaGate` also asks again on its Check again button and
/// whenever the till comes back to Start or the lock screen.
///
/// An error is left as an error: a database that cannot be read is not a
/// mismatch, and the screens that already explain an unreachable database
/// (`DatabaseUnavailable`) are the ones that should say so.
final schemaCheckProvider = FutureProvider<SchemaCheck?>((ref) async {
  ref.watch(adminSessionProvider);
  final read = ref.watch(appliedSchemaVersionsReaderProvider);
  if (read == null) return null;
  return SchemaCheck.compare(
    applied: await read(),
    known: ref.watch(buildSchemaVersionsProvider),
  );
});
