import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';

/// POS-BE-037 (library-size-item-prices): one shared library size group
/// (Small 2000 / Medium 2500) on a latte that sells the sizes at its own
/// prices and not in Medium-only… and on a juice that keeps the library's.
void main() {
  const small = Modifier(id: 40, groupId: 4, nameEn: 'Small', priceDelta: Money(2000), isVariant: true);
  const medium = Modifier(id: 41, groupId: 4, nameEn: 'Medium', priceDelta: Money(2500), isVariant: true);
  const syrup = Modifier(id: 60, groupId: 6, nameEn: 'Syrup', priceDelta: Money(500));
  const sizes = ModifierGroup(id: 4, nameEn: 'Size', isVariant: true, isRequired: true, modifiers: [small, medium]);
  const extras = ModifierGroup(id: 6, nameEn: 'Extras', maxSelect: 3, modifiers: [syrup]);

  const latte = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Latte',
    price: Money(3000),
    discountedPrice: Money(2800),
    modifierGroupIds: [4, 6],
    sizePrices: {40: Money(2800), 41: Money(3500)},
  );
  const juice = Product(id: 2, categoryId: 1, nameEn: 'Juice', price: Money(2000), modifierGroupIds: [4, 6]);
  const mug = Product(
    id: 3,
    categoryId: 1,
    nameEn: 'Mug',
    price: Money(2000),
    modifierGroupIds: [4],
    sizesNotOffered: {41},
  );

  final catalog = Catalog(
    categories: const [Category(id: 1, nameEn: 'Drinks')],
    products: const [latte, juice, mug],
    modifierGroups: const [sizes, extras],
    syncedAt: DateTime(2026, 11, 29),
  );

  test("a size is charged at the item's own price, an extra still adds", () {
    expect(priceWithOptions(latte, const [medium]).minor, 3500);
    expect(priceWithOptions(latte, const [small, syrup]).minor, 2800 + 500);
    // The library copy of the option (a parked line restored by id) charges
    // the item's price too: the rule reads the product, not the copy.
    expect(priceWithOptions(latte, [sizes.modifiers.last]).minor, 3500);
  });

  test('an item without its own prices keeps the library ones', () {
    expect(priceWithOptions(juice, const [medium]).minor, 2500);
    expect(identical(catalog.groupsFor(juice).first, sizes), isTrue, reason: 'the shared group, untouched');
  });

  test("the sheet shows the item's prices and leaves out sizes it does not sell", () {
    final latteSizes = catalog.groupsFor(latte).first;
    expect([for (final m in latteSizes.modifiers) m.priceDelta.minor], [2800, 3500]);
    expect(identical(catalog.groupsFor(latte).last, extras), isTrue, reason: 'only size groups are per item');

    final mugSizes = catalog.groupsFor(mug).single;
    expect([for (final m in mugSizes.modifiers) m.id], [40]);
    expect(mugSizes.isVariant, isTrue);
    expect(mugSizes.isRequired, isTrue);

    // The shared catalogue itself is never changed by a per-item view.
    expect([for (final m in catalog.group(4)!.modifiers) m.priceDelta.minor], [2000, 2500]);
  });

  test('copyWith carries the seeded size prices', () {
    final renamed = latte.copyWith(nameEn: 'Flat white');
    expect(renamed.sizePrices, latte.sizePrices);
    expect(mug.copyWith(isAvailable: false).sizesNotOffered, {41});
  });
}
