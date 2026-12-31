// tax-change-safety stage 7: a counter sale is priced with the settings its
// shift opened with; a ticket on a table with the live ones, as the platform
// prices table checks.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:xorder_pos_test_support/fakes.dart';

const _dish = Product(
  id: 1,
  categoryId: 1,
  nameEn: 'Dish',
  price: Money(10000),
);

Map<String, Object?> _money(int revision, String mode) => {
  'revision': revision,
  'tax_rules': [
    {'id': 1, 'name': 'VAT', 'rate_bp': 1400, 'mode': mode, 'applies_to': null},
  ],
  'charges': <Object?>[],
};

void main() {
  late Map<String, Object?>? pinned;
  late Map<String, Object?>? live;
  late ProviderContainer container;

  Future<void> boot() async {
    container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        shiftMoneyPayloadProvider.overrideWith((ref) async => pinned),
        liveMoneyPayloadProvider.overrideWith((ref) async => live),
      ],
    );
    addTearDown(container.dispose);
    await container.read(moneyConfigProvider.future);
    await container.read(liveMoneyConfigProvider.future);
    container.read(ticketProvider);
  }

  /// A sync brings new settings mid-shift: the live payload changes.
  Future<void> syncBrings(Map<String, Object?> payload) async {
    live = payload;
    container.invalidate(liveMoneyPayloadProvider);
    container.invalidate(moneyConfigProvider);
    await container.read(moneyConfigProvider.future);
    await container.read(liveMoneyConfigProvider.future);
    container.read(taxConfigProvider);
    container.read(liveTaxConfigProvider);
    await Future<void>.delayed(Duration.zero);
  }

  int total() => container.read(ticketProvider).totals.total.minor;

  test(
    'a counter sale keeps the shift\'s settings when new ones arrive mid-shift',
    () async {
      pinned = _money(1, 'exclusive');
      live = _money(1, 'exclusive');
      await boot();
      container.read(ticketProvider.notifier).addProduct(_dish);
      final before = total();

      await syncBrings(_money(2, 'inclusive'));

      expect(total(), before, reason: 'the shift opened with VAT on top');
      expect(container.read(moneyRevisionProvider), 1);
      expect(container.read(taxConfigProvider).taxMode, TaxMode.exclusive);
      expect(container.read(liveTaxConfigProvider).taxMode, TaxMode.inclusive);
    },
  );

  test(
    'a ticket on a table follows the live settings, as the platform prices it',
    () async {
      pinned = _money(1, 'exclusive');
      live = _money(1, 'exclusive');
      await boot();
      final tickets = container.read(ticketProvider.notifier);
      tickets.addProduct(_dish);
      tickets.attachTable(const DiningTable(id: 12, label: 'T12', seats: 4));
      final onTable = total();

      await syncBrings(_money(2, 'inclusive'));

      expect(total(), lessThan(onTable), reason: 'VAT now inside the price');
      expect(
        container.read(ticketProvider).taxConfig.taxMode,
        TaxMode.inclusive,
      );
    },
  );

  test(
    'seating a counter ticket at a table re-prices it with the live settings',
    () async {
      pinned = _money(1, 'exclusive');
      live = _money(2, 'inclusive');
      await boot();
      final tickets = container.read(ticketProvider.notifier);
      tickets.addProduct(_dish);
      expect(
        container.read(ticketProvider).taxConfig.taxMode,
        TaxMode.exclusive,
      );

      tickets.attachTable(const DiningTable(id: 12, label: 'T12', seats: 4));

      expect(
        container.read(ticketProvider).taxConfig.taxMode,
        TaxMode.inclusive,
      );
    },
  );

  test('adopting a table from the floor prices it live; with no shift pin, as before', () async {
    pinned = _money(1, 'exclusive');
    live = _money(2, 'inclusive');
    await boot();
    final table = Ticket(
      id: 'table-12',
      orderType: OrderType.dineIn,
      tableId: 12,
      taxConfig: const TaxConfig(),
      lines: [TicketLine(product: _dish, quantity: 1)],
    );

    container.read(ticketProvider.notifier).adopt(table);
    expect(container.read(ticketProvider).taxConfig.taxMode, TaxMode.inclusive);

    pinned = null;
    container.invalidate(shiftMoneyPayloadProvider);
    await container.read(moneyConfigProvider.future);
    expect(
      container.read(moneyRevisionProvider),
      2,
      reason: 'no shift pin: the live revision',
    );
    expect(
      container.read(taxConfigProvider),
      container.read(liveTaxConfigProvider),
    );
  });

  test('opening a shift leaves the till able to refresh what is on screen', () async {
    // The ticket listened to the shift's settings and to the live ones, which
    // are built from the shift's. Riverpod threw while refreshing them and its
    // queue never ran again: every later invalidate was ignored.
    pinned = null;
    live = _money(1, 'inclusive');
    await boot();
    container.listen(ticketProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);

    pinned = _money(1, 'exclusive');
    container.invalidate(shiftMoneyPayloadProvider);
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(container.read(ticketProvider).taxConfig.taxMode, TaxMode.exclusive);

    var reads = 0;
    final onScreen = FutureProvider<int>((ref) async => ++reads);
    container.listen(onScreen, (_, _) {});
    container.invalidate(onScreen);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(reads, 2, reason: 'read once when watched, once when invalidated');
  });
}
