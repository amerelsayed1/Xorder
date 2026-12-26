import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// XORD-102: only cash gives change (owner decision 2026-12-14, "Cap at
/// amount due").
///
/// Found live: Card 1,000.00 on a 778.85 bill was accepted and the receipt
/// printed change 221.15. Nobody hands a card holder 221.15 out of a card
/// machine — the change came out of the drawer, the platform booked 778.85,
/// and the shift closed 221.15 short with nothing to explain it.
void main() {
  const meal = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Meal',
    price: Money(15000),
  );

  Ticket bill() => TicketEngine.addLine(
    Ticket(id: 'xord-102', orderType: OrderType.takeaway),
    meal,
  ).ticket!;

  TicketResult card(Ticket t, int minor) =>
      TicketEngine.addTender(t, typeId: 2, label: 'Card', amount: Money(minor));

  TicketResult cash(Ticket t, int minor) => TicketEngine.addTender(
    t,
    typeId: 1,
    label: 'Cash',
    amount: Money(minor),
    countsAsCash: true,
  );

  test('a card above the amount due is refused, and says what is due', () {
    final t = bill();
    final due = t.totals.due;

    final result = card(t, 100000);

    expect(result.isOk, isFalse);
    final refusal = result.refusal;
    expect(refusal, isA<NonCashAboveDue>());
    expect((refusal! as NonCashAboveDue).due, due);
  });

  test('a card for exactly what is due settles with no change', () {
    final t = bill();
    final paid = card(t, t.totals.due.minor).ticket!;

    expect(paid.totals.isSettled, isTrue);
    expect(paid.totals.change.minor, 0);
  });

  test('an empty entry on a card takes the whole due, never more', () {
    final t = bill();
    final paid = TicketEngine.addTender(t, typeId: 2, label: 'Card').ticket!;

    expect(paid.tenders.single.amount, t.totals.due);
    expect(paid.totals.change.minor, 0);
  });

  test('after part in cash, a card is capped at what remains', () {
    var t = cash(bill(), 5000).ticket!;
    final remaining = t.totals.due.minor;

    expect(card(t, remaining + 1).refusal, isA<NonCashAboveDue>());
    t = card(t, remaining).ticket!;
    expect(t.totals.isSettled, isTrue);
    expect(t.totals.change.minor, 0);
  });

  test('cash above the due still gives change', () {
    final t = bill();
    final paid = cash(t, 100000).ticket!;

    expect(paid.totals.isSettled, isTrue);
    expect(paid.totals.change.minor, 100000 - t.totals.total.minor);
  });

  test('card for part, then cash over the rest: change from the cash only', () {
    var t = card(bill(), 10000).ticket!;
    final remaining = t.totals.due.minor;
    t = cash(t, remaining + 2000).ticket!;

    expect(t.totals.change.minor, 2000);
  });
}
