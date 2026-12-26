import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/schema_providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/config/terminal_config.dart';
import 'package:shared_module/data/config/pos_db_secret_store.dart';
import 'package:shared_module/data/config/secret_store.dart';
import 'package:shared_module/data/config/reset_hold_store.dart';
import 'package:shared_module/data/config/setup_progress_store.dart';
import 'package:shared_module/data/config/terminal_config_store.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/domain/repositories/admin_repositories.dart';
import 'package:shared_module/features/admin_mode/admin_session.dart';
import 'package:shared_module/features/licensing/data/licence_service.dart';

/// The `Fake…` repositories, bound explicitly.
///
/// These stopped being the app's default bindings when the till moved onto the
/// branch database. They had to: nothing distinguished a release build, so
/// every installation — including a real business's — opened showing a
/// fictional menu, a fictional floor plan and a cashier who does not work
/// there, while the money path wrote real rows to a real database.
///
/// They remain exactly what a widget test wants: fast, deterministic, and
/// needing no server. So a test asks for them by name, which also means the
/// test says out loud that its data is invented — the thing the old default
/// binding never did.
///
/// A test that wants a real database wants `test/data/pg_fixture.dart` instead.
/// English, so the suite reads the copy it was written against.
///
/// The PRODUCT's default is Arabic — the businesses it ships to are in Egypt —
/// and `test/core/localisation_test.dart` is what pins that. Everything else
/// asserts English strings, and a suite that had to be rewritten in Arabic to
/// change a default would make the default unchangeable. A test that is about
/// Arabic asks for it: `container.read(localeProvider.notifier).apply('ar')`.
class EnglishTerminal extends TerminalLocaleController {
  @override
  Locale build() => const Locale('en');
}

/// [english] false leaves the language alone, for the handful of tests that are
/// ABOUT it — a terminal opening in the language it was set up in, or a wizard
/// keeping it across a reset. Everything else takes English.
///
/// [schemaUpgrader] stands in for the migrations the back-office door applies.
/// Absent by default: there is no database in a widget test, and the real
/// upgrader would wait on a connection that never comes, so the door would
/// never open.
/// [appMode] stands the harness up as one of the two apps (pos-split-apps):
/// the mode is fixed, the wizard has no mode step, and the licence service
/// applies the one-mode rules. Null is the shared package on its own.
/// [syncQueue] stands in for the held sync records (XORD-110): empty unless a
/// test hands it some.
List<Override> fakeRepositoryOverrides({
  bool english = true,
  Future<List<int>> Function()? schemaUpgrader,
  DeploymentMode? appMode,
  SyncQueueRepository? syncQueue,
}) => [
      if (english) localeProvider.overrideWith(EnglishTerminal.new),
      if (appMode != null) appModeProvider.overrideWithValue(appMode),
      schemaUpgraderProvider.overrideWithValue(schemaUpgrader),
      catalogRepositoryProvider.overrideWithValue(FakeCatalogRepository()),
      tablesRepositoryProvider.overrideWithValue(FakeTablesRepository()),
      branchRepositoryProvider.overrideWithValue(FakeBranchRepository()),
      provisioningRepositoryProvider.overrideWithValue(FakeProvisioningRepository()),
      ordersRepositoryProvider.overrideWithValue(FakeOrdersRepository()),
      shiftRepositoryProvider.overrideWithValue(FakeShiftRepository()),
      // Nothing held. The real binding is unconfigured here anyway (no
      // terminal profile), but a test that gives the harness one must not find
      // a Postgres repository behind the Sync pane.
      syncQueueRepositoryProvider.overrideWithValue(
        syncQueue ?? FakeSyncQueueRepository(),
      ),
      hardwarePortsProvider.overrideWithValue(FakeHardwarePorts()),
      ...(() {
        // Roles and staff share one store, because a fake staff directory that
        // pointed at different role objects than the roles pane shows would let
        // a test pass while the screen it models could not work.
        //
        // Admin Mode's passwords likewise: the door reads them through the
        // session repository and the staff pane writes them through the
        // directory, and in the real build those are one column.
        final roles = FakeRolesRepository();
        final passwords = FakePasswords();
        final directory = FakeStaffDirectoryRepository(
          roles: roles,
          passwords: passwords,
        );
        return [
          sessionRepositoryProvider.overrideWithValue(
            FakeSessionRepository(passwords: passwords),
          ),
          rolesRepositoryProvider.overrideWithValue(roles),
          staffDirectoryRepositoryProvider.overrideWithValue(directory),
          // The technician's reset, on the same book. The database password
          // it needs is checked before this is reached, by the probe below.
          technicianPasswordResetProvider.overrideWithValue(
            ({required username, required databasePassword}) =>
                directory.clearPasswordAsTechnician(username: username),
          ),
          auditRepositoryProvider.overrideWithValue(FakeAuditRepository()),
        ];
      })(),
      // The branch server answering, as a test double. The back office's
      // status bar watches the same probe the till's top bar does, and the
      // real one opens a connection pool to `localhost` — a socket a widget
      // test on a fake clock can neither finish nor cancel.
      branchDatabaseProvider.overrideWith((ref) async => null),
      // Nothing to compare the build's schema with (XORD-075), for the same
      // reason: the real reader opens a pool. A test about the gate binds its
      // own reader over this one.
      appliedSchemaVersionsReaderProvider.overrideWithValue(null),
      // No database in a widget test, so no copies and nowhere to write one.
      // The real binding writes `pos_backups` on the till's credential.
      backupRepositoryProvider.overrideWithValue(FakeBackupRepository()),
      unitsRepositoryProvider.overrideWithValue(FakeUnitsRepository()),
      stockItemsRepositoryProvider.overrideWithValue(FakeStockItemsRepository()),
      stockLevelsRepositoryProvider.overrideWithValue(FakeStockLevelsRepository()),
      // The development issuer, which self-signs. The app binds
      // `DefaultLicenceService` against the real embedded key, so a widget
      // test that wanted a working licence would otherwise have to sign one.
      licenceServiceProvider.overrideWithValue(
        FakeLicenceService(singleModeOnly: appMode != null),
      ),
      // Setup persistence, in memory. The real store writes to the operator's
      // Application Support directory, which a widget test must never touch —
      // and could not anyway, since `path_provider` has no implementation in
      // the test harness.
      terminalConfigStoreProvider.overrideWithValue(InMemoryTerminalConfigStore()),
      // And the unfinished-claim record beside it, for the same reason.
      setupProgressStoreProvider.overrideWithValue(InMemorySetupProgressStore()),
      // And the hard-reset hold, for the same reason.
      resetHoldStoreProvider.overrideWithValue(InMemoryResetHoldStore()),
      // Admin Mode's database password, kept as the setup wizard keeps it, and
      // a database that accepts it. A widget test has no PostgreSQL to ask; a
      // test about the first-time question empties the store itself. Nobody is
      // IN Admin Mode at the start — that takes a username and PIN, which is
      // the point of it.
      adminDbSecretStoreProvider.overrideWithValue(
        MemorySecretStore('test-credential'),
      ),
      adminPasswordProbeProvider.overrideWithValue(
        (password) async =>
            password == 'test-credential' ? null : PosDbFailure.auth,
      ),
      // The OS secret store as a whole, which the hard reset empties. In
      // memory, for the same reason as the config store above: on Linux the
      // real one is a file in Application Support, which a widget test cannot
      // reach.
      secretStoreProvider.overrideWithValue(InMemorySecretStore()),
    ];

/// An offline terminal: one that authors its own catalogue, and so its own
/// buying and stock.
///
/// **Asked for by name, because the harness above is a cloud till.** It binds
/// no [CatalogAdminRepository], which is exactly how a cloud terminal answers
/// `catalogAdminRepositoryProvider` — and since CB-09 that hides Purchasing,
/// Items, Stock and Units along with Menu and Floor. A test about those panes
/// is a test about an offline till, and says so with this.
///
/// A bare mock: nothing that merely asks "does this till author?" calls it,
/// and a test that does write through it binds a recording double instead.
Override offlineTerminal() =>
    catalogAdminRepositoryProvider.overrideWithValue(_OfflineCatalogueAdmin());

class _OfflineCatalogueAdmin extends Mock implements CatalogAdminRepository {}

/// The Admin Mode password the harness chooses for anybody who comes in on
/// their PIN. Over the ten-character floor, and not anybody's username.
const testAdminPassword = 'correct horse battery';

/// Through Admin Mode's door as the owner, for a test about what is behind it.
///
/// Typed, not injected: the door is the one way in, and a harness that could
/// put somebody past it would be a way round it that nothing tests. Amer's PIN
/// in [FakeSessionRepository] is 4321.
///
/// **The door asks for a password now**, and every fake account starts with
/// none — as every real one does the day migration 55 runs. So the first
/// entry types the PIN and then chooses [testAdminPassword] on the step that
/// follows; a later entry in the same test types the password, because the
/// PIN no longer opens that account.
Future<void> enterAdminMode(
  WidgetTester tester, {
  String username = 'amer',
  String pin = '4321',
}) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(const Key('admin-username')),
      matching: find.byType(TextField),
    ),
    username,
  );
  await tester.enterText(
    find.byKey(const Key('admin-password')),
    adminSecretFor(tester, username, pin: pin),
  );
  await tester.tap(find.byKey(const Key('admin-open')));
  await tester.pumpAndSettle();
  await completeAdminPasswordStep(tester);
}

/// [enterAdminMode] without a screen: through the controller, the PIN the
/// first time and the password it then chooses, or the password once there
/// is one.
Future<AdminSignIn> signInToAdminMode(
  ProviderContainer container, {
  String username = 'amer',
  String pin = '4321',
}) async {
  final admin = container.read(adminSessionProvider.notifier);
  final directory = container.read(staffDirectoryRepositoryProvider);
  final secret = directory is FakeStaffDirectoryRepository
      ? directory.passwords.passwordOf(username) ?? pin
      : pin;
  final door = await admin.signIn(username: username, secret: secret);
  return door is AdminMustSetPassword
      ? admin.setPassword(
          password: testAdminPassword,
          confirm: testAdminPassword,
        )
      : door;
}

/// What [username] types into the door's secret field: their password once
/// they have one in the fake book, otherwise [pin].
String adminSecretFor(
  WidgetTester tester,
  String username, {
  required String pin,
}) {
  final container = ProviderScope.containerOf(
    tester.element(find.byKey(const Key('admin-username'))),
  );
  final directory = container.read(staffDirectoryRepositoryProvider);
  return directory is FakeStaffDirectoryRepository
      ? directory.passwords.passwordOf(username) ?? pin
      : pin;
}

/// If the door is showing the choose-a-password step, choose [password]
/// twice and save. A no-op otherwise, so a helper can call it after every
/// sign-in without knowing which kind it was.
Future<void> completeAdminPasswordStep(
  WidgetTester tester, {
  String password = testAdminPassword,
}) async {
  if (find.byKey(const Key('admin-new-password')).evaluate().isEmpty) return;
  await tester.enterText(find.byKey(const Key('admin-new-password')), password);
  await tester.enterText(
    find.byKey(const Key('admin-confirm-password')),
    password,
  );
  await tester.tap(find.byKey(const Key('admin-set-password')));
  await tester.pumpAndSettle();
}

/// A secret store in memory: what `secrets.json` holds, without the file.
class MemorySecretStore implements PosDbSecretStore {
  MemorySecretStore([this.value]);

  String? value;

  @override
  Object? get lastFailure => null;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async => this.value = value;

  @override
  Future<void> clear() async => value = null;
}

/// The whole OS secret store in memory: what DPAPI or the Keychain would hold.
///
/// [refusing] makes every call throw [SecretStoreUnavailable], for the paths
/// a locked keychain takes; [refuseWritesAfter] lets that many writes through
/// first, for the migration that fails half way. [writes] counts calls, so a
/// test can say "nothing was written".
class InMemorySecretStore implements SecretStore {
  InMemorySecretStore([Map<String, String>? values])
    : values = {...?values};

  final Map<String, String> values;
  bool refusing = false;
  int? refuseWritesAfter;
  int writes = 0;

  SecretStoreUnavailable _refusal(String operation) => SecretStoreUnavailable(
    store: description,
    operation: operation,
    cause: 'refused by the test',
  );

  @override
  bool get protectedByOperatingSystem => true;

  @override
  String get description => 'In-memory test store';

  @override
  Future<String?> read(String key) async {
    if (refusing) throw _refusal('read');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    final limit = refuseWritesAfter;
    if (refusing || (limit != null && writes >= limit)) {
      throw _refusal('write');
    }
    writes++;
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (refusing) throw _refusal('delete');
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    if (refusing) throw _refusal('delete');
    values.clear();
  }
}

/// The saved terminal configuration, held in memory for the length of a test.
///
/// A test double, never a binding: the app writes a real file, and the one time
/// it did not — when nothing wrote one at all — the wizard ran on every launch.
class InMemoryTerminalConfigStore implements TerminalConfigStore {
  SavedTerminalConfig? saved;

  int writes = 0;

  /// A disk that will not take the file — full, read-only, or gone.
  bool refuseWrites = false;

  @override
  Future<SavedTerminalConfig?> read() async => saved;

  @override
  Future<void> write(SavedTerminalConfig config) async {
    if (refuseWrites) throw StateError('No space left on device');
    saved = config;
    writes++;
  }

  @override
  Future<void> clear() async => saved = null;
}

/// The unfinished-claim record, held in memory for the length of a test.
///
/// Handed to two containers in turn to model a restart: the first writes it,
/// the second reads it, and nothing between them is a file.
class InMemorySetupProgressStore implements SetupProgressStore {
  SetupProgress? saved;

  int writes = 0;

  @override
  Future<SetupProgress?> read() async => saved;

  @override
  Future<void> write(SetupProgress progress) async {
    saved = progress;
    writes++;
  }

  @override
  Future<void> clear() async => saved = null;
}
