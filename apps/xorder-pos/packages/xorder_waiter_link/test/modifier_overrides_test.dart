import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

/// POS-BE-037: a product carrying its own prices for a shared size group
/// (`modifier_overrides`, the platform's waiter-menu shape too).
void main() {
  const sizes = WaiterModifierGroup(
    id: 4,
    name: WaiterName('Size', 'الحجم'),
    minSelect: 1,
    isVariant: true,
    modifiers: [
      WaiterModifier(id: 40, name: WaiterName('Small', null), deltaMinor: 0, isDefault: true),
      WaiterModifier(id: 41, name: WaiterName('Medium', null), deltaMinor: 500),
    ],
  );

  WaiterMenu menu(List<WaiterProduct> products) => WaiterMenu(
    currency: const WaiterCurrency('EGP', 2),
    categories: const [],
    products: products,
    groups: const [sizes],
  );

  test('overrides survive the wire, and an older peer that sends none reads as none', () {
    const latte = WaiterProduct(
      id: 1,
      categoryId: 1,
      name: WaiterName('Latte', null),
      priceMinor: 2800,
      groupIds: [4],
      modifierOverrides: [
        WaiterModifierOverride(id: 40, deltaMinor: 0),
        WaiterModifierOverride(id: 41, deltaMinor: 700, available: false),
      ],
    );
    final round = WaiterProduct.fromJson(latte.toJson());
    expect([for (final o in round.modifierOverrides) (o.id, o.deltaMinor, o.available)], [
      (40, 0, true),
      (41, 700, false),
    ]);

    const juice = WaiterProduct(id: 2, categoryId: 1, name: WaiterName('Juice', null), priceMinor: 2000, groupIds: [4]);
    expect(juice.toJson().containsKey('modifier_overrides'), isFalse, reason: 'nothing new on the wire for most items');
    expect(WaiterProduct.fromJson(juice.toJson()).modifierOverrides, isEmpty);

    // Malformed entries are dropped, never a throw.
    final odd = WaiterProduct.fromJson({
      ...juice.toJson(),
      'modifier_overrides': [
        {'id': 41, 'delta_minor': 300},
        {'id': 'x', 'delta_minor': 1},
        'junk',
      ],
    });
    expect([for (final o in odd.modifierOverrides) o.id], [41]);
  });

  test("groupsOf applies a product's own deltas and drops what it does not sell", () {
    const latte = WaiterProduct(
      id: 1,
      categoryId: 1,
      name: WaiterName('Latte', null),
      priceMinor: 2800,
      groupIds: [4],
      modifierOverrides: [WaiterModifierOverride(id: 41, deltaMinor: 700)],
    );
    const mug = WaiterProduct(
      id: 3,
      categoryId: 1,
      name: WaiterName('Mug', null),
      priceMinor: 2000,
      groupIds: [4],
      modifierOverrides: [WaiterModifierOverride(id: 41, deltaMinor: 500, available: false)],
    );
    const juice = WaiterProduct(id: 2, categoryId: 1, name: WaiterName('Juice', null), priceMinor: 2000, groupIds: [4]);
    final m = menu(const [latte, mug, juice]);

    expect([for (final x in m.groupsOf(latte).single.modifiers) x.deltaMinor], [0, 700]);
    expect(m.groupsOf(latte).single.modifiers.first.isDefault, isTrue);
    expect([for (final x in m.groupsOf(mug).single.modifiers) x.id], [40]);
    expect(identical(m.groupsOf(juice).single, sizes), isTrue);
    expect([for (final x in m.groups.single.modifiers) x.deltaMinor], [0, 500], reason: 'the shared list is untouched');
  });
}
