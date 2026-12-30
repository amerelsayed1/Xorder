import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/open_bill.dart';

/// XORD-180: when an open bill may follow its table, and what an update keeps.
void main() {
  const burger = Product(id: 1, categoryId: 1, nameEn: 'Burger', price: Money(12000));
  const cola = Product(id: 2, categoryId: 1, nameEn: 'Cola', price: Money(3000));
  const cheese = Modifier(id: 9, groupId: 1, nameEn: 'Cheese', priceDelta: Money(1000));

  TicketLine line(
    Product p, {
    String? id,
    int quantity = 1,
    LineStage stage = LineStage.draft,
    List<Modifier> modifiers = const [],
  }) => TicketLine(
    id: id, product: p, quantity: quantity, stage: stage, modifiers: modifiers,
  );

  Ticket bill(List<TicketLine> lines) =>
      Ticket(id: 't', orderType: OrderType.dineIn, tableId: 5, lines: lines);

  Tender cash(int minor) =>
      Tender(typeId: 1, label: 'Cash', amount: Money(minor), countsAsCash: true);

  test('the same items are the same bill, whatever their line ids', () {
    expect(sameBill(bill([line(burger, id: 'a')]), bill([line(burger, id: 'b')])), isTrue);
  });

  test('an item added, taken off or sent makes another bill', () {
    final was = bill([line(burger)]);
    expect(sameBill(was, bill([line(burger), line(cola)])), isFalse);
    expect(sameBill(was, bill([line(burger, quantity: 2)])), isFalse);
    expect(sameBill(was, bill([line(burger, stage: LineStage.sent)])), isFalse);
  });

  test('this till\'s own line with options, read back from the platform without '
      'their names, is not somebody else\'s change', () {
    final mine = bill([line(burger, modifiers: [cheese], stage: LineStage.sent)]);
    const withCheese = Product(id: 1, categoryId: 1, nameEn: 'Burger', price: Money(13000));
    final back = bill([line(withCheese, id: 'p:s1', stage: LineStage.sent)]);
    expect(sameBill(mine, back), isTrue);
    expect(sameMoney(bill([line(burger, modifiers: [cheese])]), back), isTrue);
    expect(sameMoney(bill([line(burger)]), back), isFalse, reason: 'other money');
  });

  test('sent or not, the same items are the same money; one more is not', () {
    final mine = bill([line(burger)]);
    expect(sameMoney(mine, bill([line(burger, stage: LineStage.sent)])), isTrue);
    expect(sameMoney(mine, bill([line(burger), line(cola)])), isFalse);
  });

  test('a payment taken counts as the cashier\'s own edit', () {
    final was = bill([line(burger, id: 'a')]);
    expect(hasOwnEdits(was, was), isFalse);
    expect(hasOwnEdits(was.copyWith(tenders: [cash(100)]), was), isTrue);
  });

  test('an update takes the table\'s bill and puts back only what was added '
      'here, unsent, with payments kept', () {
    final base = bill([line(burger, id: 'a')]);
    final latest = bill([
      line(burger, id: 'a', stage: LineStage.sent), line(cola, id: 'w', quantity: 2),
    ]);
    final live = bill([line(burger, id: 'a', quantity: 3), line(cola, id: 'mine')])
        .copyWith(tenders: [cash(500)]);
    final next = withOwnAdditions(
      live, OpenBillChange(base: base, latest: latest, hasOwnEdits: true),
    );

    int count(Product p, LineStage s) => next.lines
        .where((l) => l.product.id == p.id && l.stage == s)
        .fold(0, (n, l) => n + l.quantity);
    expect(count(burger, LineStage.sent), 1);
    expect(count(burger, LineStage.draft), 2);
    expect(count(cola, LineStage.draft), 3);
    expect(next.lines.map((l) => l.id).toSet(), hasLength(next.lines.length));
    expect(next.tenders.single.amount.minor, 500);
  });

  test('after a payment that dropped, an item it may have put on the table is '
      'not put on twice', () {
    final base = bill([line(burger, id: 'a')]);
    final latest = bill([
      line(burger, id: 'p:1'),
      line(cola, id: 'p:2', stage: LineStage.sent),
      line(burger, id: 'p:3', stage: LineStage.sent),
    ]);
    final live = bill([line(burger, id: 'a'), line(cola, id: 'mine', quantity: 2)]);
    int colas({required bool maybeSaved}) => withOwnAdditions(
      live,
      OpenBillChange(
        base: base, latest: latest, hasOwnEdits: true, maybeSaved: maybeSaved,
      ),
    ).lines.where((l) => l.product.id == cola.id).fold(0, (n, l) => n + l.quantity);
    expect(colas(maybeSaved: true), 2);
    expect(colas(maybeSaved: false), 3, reason: 'two people each added some');
  });

  test('a bill never saved before its payment dropped keeps what was added '
      'after', () {
    final latest = bill([line(burger, id: 'p:1', stage: LineStage.sent)]);
    final live = bill([line(burger, id: 'a'), line(cola, id: 'b')]);
    final next = withOwnAdditions(live, OpenBillChange(
      base: bill(const []), latest: latest, hasOwnEdits: true, maybeSaved: true,
    ));
    expect(next.lines.map((l) => (l.product.id, l.quantity)), [(1, 1), (2, 1)]);
  });

  test('what changed is told by item, both ways', () {
    final d = billDifferences(
      bill([line(burger, quantity: 2)]), bill([line(burger), line(cola, quantity: 2)]),
    );
    expect({for (final x in d) x.line.product.nameEn: x.quantity}, {'Cola': 2, 'Burger': -1});
  });
}
