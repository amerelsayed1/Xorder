import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_cloud/data/cloud/bootstrap_bundle.dart';

/// POS-BE-037: a catalog item's `option_overrides` in the bootstrap bundle.
void main() {
  Map<String, Object?> item([Object? overrides]) => {
    'id': 20,
    'category_id': 1,
    'name_en': 'Latte',
    'price_minor': 2800,
    'option_group_ids': [4],
    'option_overrides': ?overrides,
  };

  test("reads an item's own size prices and the sizes it does not sell", () {
    final product = BootstrapProduct.fromJson(item([
      {'option_id': 40, 'price_delta_minor': 2800, 'is_offered': true},
      {'option_id': 41, 'price_delta_minor': 2500, 'is_offered': false},
    ]))!;
    expect([for (final o in product.optionOverrides) (o.optionId, o.priceDeltaMinor, o.isOffered)], [
      (40, 2800, true),
      (41, 2500, false),
    ]);
  });

  test('an older platform that sends no key, or an empty list, reads as none', () {
    expect(BootstrapProduct.fromJson(item())!.optionOverrides, isEmpty);
    expect(BootstrapProduct.fromJson(item(const []))!.optionOverrides, isEmpty);
    expect(BootstrapProduct.fromJson(item('junk'))!.optionOverrides, isEmpty);
  });

  test('a malformed entry is dropped and the item kept; a float price is malformed', () {
    final product = BootstrapProduct.fromJson(item([
      {'option_id': 40, 'price_delta_minor': 28.5},
      {'option_id': 'x', 'price_delta_minor': 100},
      {'option_id': 42, 'price_delta_minor': -1},
      'junk',
      {'option_id': 41, 'price_delta_minor': 3500},
    ]))!;
    expect([for (final o in product.optionOverrides) o.optionId], [41]);
    expect(product.optionOverrides.single.isOffered, isTrue, reason: 'absent reads as sold');
  });
}
