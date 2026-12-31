// XORD-151: a ticket resumed from the floor is priced with the tax settings
// the till holds now, not the ones it was built with (the device default,
// read before the platform's had loaded).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:xorder_pos_test_support/fakes.dart';

void main() {
  // 12% service on dine-in, 14% VAT included: the platform's settings.
  const platform = TaxConfig(source: TaxSource.server, taxMode: TaxMode.inclusive);

  Ticket table10() => Ticket(
    id: 'table-10',
    orderType: OrderType.dineIn,
    tableId: 26,
    // Built with the device default: VAT added on top.
    taxConfig: const TaxConfig(),
    lines: [
      TicketLine(
        product: Product(id: 33, categoryId: 1, nameEn: 'Water', price: const Money(1500)),
        quantity: 1,
        stage: LineStage.sent,
        roundNumber: 1,
      ),
      TicketLine(
        product: Product(id: 40, categoryId: 1, nameEn: 'Grill', price: const Money(135000)),
        quantity: 1,
        stage: LineStage.sent,
        roundNumber: 1,
      ),
    ],
  );

  test('adopting a table ticket built with stale settings prices it with the current ones', () {
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        taxConfigProvider.overrideWithValue(platform),
      ],
    );
    addTearDown(container.dispose);
    expect(table10().totals.total.minor, 174283, reason: 'as built: VAT on top');

    container.read(ticketProvider.notifier).adopt(table10());

    final live = container.read(ticketProvider);
    expect(live.id, 'table-10', reason: 'the same sale');
    expect(live.lines, hasLength(2));
    expect(live.taxConfig, platform);
    expect(live.totals.total.minor, 152880);
  });
}
