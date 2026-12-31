// Scratch probe (not product code): drives the pure TicketEngine.
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

void show(String label, Ticket t) {
  final x = t.totals;
  print('$label: subtotal=${x.subtotal.minor} discount=${x.discount.minor} '
      'service=${x.service.minor} vat=${x.vat.minor} total=${x.total.minor} '
      'paid=${x.paid.minor} due=${x.due.minor} change=${x.change.minor} '
      'tenders=${t.tenders.map((e) => '${e.label}:${e.amount.minor}:cash=${e.countsAsCash}').toList()}');
}

void main() {
  const item = Product(id: 1, categoryId: 1, nameEn: 'Burger', price: Money(15000));
  const item20 = Product(id: 2, categoryId: 1, nameEn: 'Juice', price: Money(2000));
  const other = Product(id: 3, categoryId: 1, nameEn: 'Fries', price: Money(5000));

  // 1. Card tender above the bill.
  var t = Ticket(id: 'p1', orderType: OrderType.takeaway);
  t = TicketEngine.addLine(t, item).ticket!;
  final r1 = TicketEngine.addTender(t, typeId: 2, label: 'Card', amount: const Money(100000), countsAsCash: false);
  print('1 card 1000 on 150 accepted=${r1.isOk}');
  if (r1.isOk) show('1', r1.ticket!);

  // 2. 50% line discount on 10 x 20.00, then quantity down to 1.
  t = Ticket(id: 'p2', orderType: OrderType.takeaway);
  t = TicketEngine.addLine(t, item20, quantity: 10).ticket!;
  t = TicketEngine.addLine(t, other).ticket!;
  final key = t.lines.first.key;
  final d = TicketEngine.applyCustomDiscount(t, name: '50%', kind: DiscountKind.percentage, appliedBy: 1, valueBp: 5000, lineKey: key);
  print('2 discount applied=${d.isOk} refusal=${d.refusal}');
  t = d.ticket!;
  show('2 before', t);
  t = TicketEngine.changeQuantity(t, key, -9);
  show('2 after qty 10->1', t);

  // 3. 100% order discount, then try to settle.
  t = Ticket(id: 'p3', orderType: OrderType.takeaway);
  t = TicketEngine.addLine(t, other).ticket!;
  final d3 = TicketEngine.applyCustomDiscount(t, name: 'comp', kind: DiscountKind.percentage, appliedBy: 1, valueBp: 10000);
  print('3 comp applied=${d3.isOk} refusal=${d3.refusal}');
  if (d3.isOk) {
    t = d3.ticket!;
    show('3', t);
    final r3 = TicketEngine.addTender(t, typeId: 1, label: 'Cash', countsAsCash: true);
    print('3 tender on 0 total accepted=${r3.isOk} refusal=${r3.refusal.runtimeType} isSettled=${t.totals.isSettled}');
  }
}
