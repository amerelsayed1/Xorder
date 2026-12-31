@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/postgres_catalog_repository.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:shared_module/domain/models/catalog.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_bundle.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_seeder.dart';
import 'package:xorder_pos_test_support/pg_fixture.dart';

/// POS-BE-037 on the datastore: the bundle's per-item size prices are seeded
/// (migration 67), read back onto the product, and replaced whole by the next
/// bundle. Runs on PostgreSQL, and on the cloud till's SQLite with
/// `POS_TEST_ENGINE=sqlite`.
void main() {
  if (PgFixture.host == null) {
    test('library size prices (skipped — set POS_PG_HOST or POS_TEST_ENGINE=sqlite)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late DeploymentConfig cloud;
  late int businessId;
  const slug = 'sizes';

  setUp(() async {
    pg = await PgFixture.open('library_size_prices');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');
    cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('$slug', 'Sizes') RETURNING id",
    )).first[0]! as int;
  });

  tearDown(() => pg.close());

  BootstrapBundle bundle(int version, List<BootstrapOptionOverride> latte) => BootstrapBundle(
    configVersion: version,
    business: BootstrapBusiness(id: businessId, name: 'Sizes', slug: slug, currency: 'EGP', exponent: 2),
    terminal: const BootstrapTerminal(id: '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f37', name: 'Bar 1', branchId: 3),
    branches: const [BootstrapBranch(id: 3, name: 'Maadi', code: 'MAADI')],
    categories: const [BootstrapCategory(id: 1, nameEn: 'Drinks')],
    optionGroups: const [
      BootstrapOptionGroup(
        id: 4,
        nameEn: 'Size',
        isRequired: true,
        isVariant: true,
        options: [
          BootstrapOption(id: 40, nameEn: 'Small', priceDeltaMinor: 2000),
          BootstrapOption(id: 41, nameEn: 'Medium', priceDeltaMinor: 2500, sortOrder: 1),
        ],
      ),
    ],
    products: [
      BootstrapProduct(
        id: 20,
        categoryId: 1,
        nameEn: 'Latte',
        priceMinor: 3000,
        discountedPriceMinor: 2800,
        optionGroupIds: const [4],
        optionOverrides: latte,
      ),
      const BootstrapProduct(id: 21, categoryId: 1, nameEn: 'Juice', priceMinor: 2000, optionGroupIds: [4]),
    ],
  );

  Future<Catalog> read() =>
      PostgresCatalogRepository(database: db, config: pg.config.copyWith(tenantSlug: slug)).load();

  test("the till sells the item's own sizes, keeps its own price pair, and the next bundle replaces them", () async {
    await BootstrapSeeder(database: db, config: cloud).seed(bundle(1, const [
      BootstrapOptionOverride(optionId: 40, priceDeltaMinor: 2800),
      BootstrapOptionOverride(optionId: 41, priceDeltaMinor: 3500),
      // A size the bundle did not carry is skipped, never a failed seed.
      BootstrapOptionOverride(optionId: 999, priceDeltaMinor: 1),
    ]));

    var catalog = await read();
    final latte = catalog.products.firstWhere((p) => p.id == 20);
    final juice = catalog.products.firstWhere((p) => p.id == 21);
    expect(latte.sizePrices.map((k, v) => MapEntry(k, v.minor)), {40: 2800, 41: 3500});
    // The library default (2000) must not overwrite "30 struck to 28".
    expect((latte.price.minor, latte.discountedPrice?.minor), (3000, 2800));
    expect(juice.sizePrices, isEmpty);
    expect(juice.effectivePrice.minor, 2000);
    final medium = catalog.group(4)!.modifiers.last;
    expect(priceWithOptions(latte, [medium]).minor, 3500);
    expect(priceWithOptions(juice, [medium]).minor, 2500);

    await BootstrapSeeder(database: db, config: cloud).seed(bundle(2, const [
      BootstrapOptionOverride(optionId: 41, priceDeltaMinor: 2500, isOffered: false),
    ]), force: true);

    catalog = await read();
    final again = catalog.products.firstWhere((p) => p.id == 20);
    expect(again.sizePrices, isEmpty, reason: 'the old rows went with the wipe');
    expect(again.sizesNotOffered, {41});
    expect([for (final m in catalog.groupsFor(again).single.modifiers) m.id], [40]);
  });
}
