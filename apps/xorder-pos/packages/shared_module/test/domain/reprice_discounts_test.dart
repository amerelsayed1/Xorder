import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// `TicketEngine.repriceDiscounts`: the engine's own re-pricing, for a ticket
/// put together outside it — a cloud table rebuilt from the platform with the
/// discounts the till has not landed yet laid on top.
void main() {
  const coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: Money(1000));

  AppliedDiscount percent(int bp, Money stale, {String? lineKey, Money? ceiling}) =>
      AppliedDiscount(
        nameSnapshot: 'Typed',
        kind: DiscountKind.percentage,
        valueBp: bp,
        amount: stale,
        appliedByStaffId: 1,
        lineKey: lineKey,
        ceiling: ceiling,
      );

  Ticket ticket(List<AppliedDiscount> discounts, {int qty = 4}) => Ticket(
    id: 't',
    orderType: OrderType.dineIn,
    lines: [TicketLine(product: coffee, quantity: qty)],
    discounts: discounts,
  );

  test('prices each discount against what it now comes off: line first, '
      'the bill on what the line leaves', () {
    final key = TicketLine(product: coffee, quantity: 1).key;
    final t = TicketEngine.repriceDiscounts(
      ticket([
        percent(1000, const Money(100), lineKey: key),
        const AppliedDiscount(
          nameSnapshot: 'Sorry',
          kind: DiscountKind.fixed,
          valueMinor: Money(300),
          amount: Money(1),
          appliedByStaffId: 1,
        ),
      ]),
    );

    expect(t.discountOnLine(key)!.amount.minor, 400, reason: '10% of 40.00');
    expect(t.orderDiscounts.single.amount.minor, 300);
    expect(t.totals.discount.minor, 700);
  });

  test('holds a percentage to its ceiling, and a fixed amount to its base', () {
    final key = TicketLine(product: coffee, quantity: 1).key;
    final t = TicketEngine.repriceDiscounts(
      ticket([
        percent(5000, const Money(1), lineKey: key, ceiling: const Money(150)),
        const AppliedDiscount(
          nameSnapshot: 'Too much',
          kind: DiscountKind.fixed,
          valueMinor: Money(99999),
          amount: Money(1),
          appliedByStaffId: 1,
        ),
      ], qty: 1),
    );

    expect(t.discountOnLine(key)!.amount.minor, 150);
    expect(t.orderDiscounts.single.amount.minor, 850, reason: 'what is left');
    expect(t.totals.total.minor, 0);
  });

  test('a ticket with no discounts comes back as it was', () {
    final t = ticket(const []);
    expect(identical(TicketEngine.repriceDiscounts(t), t), isTrue);
  });
}
