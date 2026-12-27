@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/postgres_admin_repositories.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:shared_module/domain/models/permissions.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_bundle.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_seeder.dart';
import 'package:xorder_pos_test_support/pg_fixture.dart';

/// 2026-12-27: every cloud till said "No role" beside every name, the owner's
/// included, because the bundle's staff rows reached the till without a role.
/// The role is now seeded as a label — and only as a label.
void main() {
  if (PgFixture.host == null) {
    test('staff roles (skipped — set POS_PG_HOST or POS_TEST_ENGINE=sqlite)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late DeploymentConfig cloud;
  late int businessId;
  const slug = 'roles';

  setUp(() async {
    pg = await PgFixture.open('staff_role_seed');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');
    cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('$slug', 'Roles') RETURNING id",
    )).first[0]! as int;
  });

  tearDown(() => pg.close());

  BootstrapBundle bundle(int version, {String supervisor = 'Shift supervisor', bool cashierHasRole = true}) =>
      BootstrapBundle(
        configVersion: version,
        business: BootstrapBusiness(id: businessId, name: 'Roles', slug: slug, currency: 'EGP', exponent: 2),
        terminal: const BootstrapTerminal(id: '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f38', name: 'Front', branchId: 3),
        branches: const [BootstrapBranch(id: 3, name: 'Maadi', code: 'MAADI')],
        staff: [
          const BootstrapStaff(
            id: 8,
            name: 'Owner One',
            username: 'owner',
            capabilities: ['pos.operate', 'pos.shift.open'],
            role: BootstrapStaffRole.owner(),
          ),
          BootstrapStaff(
            id: 9,
            name: 'Cashier Two',
            username: 'cashier',
            capabilities: const ['pos.operate'],
            role: cashierHasRole ? BootstrapStaffRole.named(id: 5, name: supervisor) : null,
          ),
          const BootstrapStaff(id: 10, name: 'No Role', username: 'none', capabilities: ['pos.operate']),
        ],
      );

  Future<Map<int, dynamic>> staff() async {
    final all = await PostgresStaffDirectoryRepository(
      database: db,
      config: pg.config.copyWith(tenantSlug: slug),
      businessId: businessId,
    ).all();
    return {for (final s in all) s.id: s};
  }

  test('the owner, a named role, and nobody: each as the platform says', () async {
    await BootstrapSeeder(database: db, config: cloud).seed(bundle(1));
    final s = await staff();

    expect(s[8].role.displayName('en'), 'Owner');
    expect(s[8].role.displayName('ar'), 'المالك');
    expect(s[9].role.displayName('en'), 'Shift supervisor');
    expect(s[9].role.displayName('ar'), 'Shift supervisor');
    expect(s[10].role, isNull);
  });

  test('the role grants nothing: what they may do is what the platform sent', () async {
    await BootstrapSeeder(database: db, config: cloud).seed(bundle(1));
    final s = await staff();

    expect(s[9].role.capabilities, isEmpty);
    expect(s[9].can(PosCapability.canonical('pos.operate')), isTrue);
    expect(s[9].can(PosCapability.terminalManage), isFalse);
  });

  test('a renamed role is renamed, and a role taken away is taken away', () async {
    await BootstrapSeeder(database: db, config: cloud).seed(bundle(1));
    await BootstrapSeeder(database: db, config: cloud).seed(bundle(2, supervisor: 'Floor lead'));
    expect((await staff())[9].role.displayName('en'), 'Floor lead');

    await BootstrapSeeder(database: db, config: cloud).seed(bundle(3, cashierHasRole: false));
    expect((await staff())[9].role, isNull);
  });
}
