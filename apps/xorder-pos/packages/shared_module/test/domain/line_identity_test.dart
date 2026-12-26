import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/postgres/parked_ticket_codec.dart';
import 'package:shared_module/features/receipt/receipt_data.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// XORD-065: every ticket line has its own identity.
///
/// The merge key (product + options) says which lines *could* merge; it is not
/// an address. The same burger sent in round 1 and again in round 2 is two
/// lines with one key, and an act on one of them — void, price, discount,
/// note — must never reach the other.
void main() {
  final now = DateTime(2026, 12, 15, 13);
  const burger = Product(id: 1, categoryId: 1, nameEn: 'Burger', price: Money(10000));
  const fries = Product(id: 2, categoryId: 1, nameEn: 'Fries', price: Money(3000));

  Ticket ticket(List<TicketLine> lines) => Ticket(
    id: 't',
    orderType: OrderType.takeaway,
    taxConfig: const TaxConfig(serviceBp: 0, vatBp: 0),
    lines: lines,
  );

  TicketLine sent(Product p, int round, {int quantity = 1}) => TicketLine(
    product: p,
    quantity: quantity,
    stage: LineStage.sent,
    roundNumber: round,
  );

  Ticket ok(TicketResult result) {
    expect(result.refusal, isNull, reason: 'expected this to be allowed, got ${result.refusal}');
    return result.ticket!;
  }

  const tenPercent = Discount(
    id: 9,
    code: 'TEN',
    nameEn: 'Ten off',
    kind: DiscountKind.percentage,
    scope: DiscountScope.item,
    valueBp: 1000,
  );

  group('a line has an identity of its own', () {
    test('two lines get two ids; copies keep theirs', () {
      final a = TicketLine(product: burger, quantity: 1);
      final b = TicketLine(product: burger, quantity: 1);
      expect(a.id, isNotEmpty);
      expect(a.id, isNot(b.id));
      expect(a.key, b.key, reason: 'the merge key is unchanged');
      expect(a.copyWith(quantity: 3).id, a.id);
      expect(a.copyWith(stage: LineStage.sent, roundNumber: 1).id, a.id);
    });

    test('sending a round keeps every line its id', () {
      var t = ok(TicketEngine.addLine(ticket(const []), burger));
      final id = t.lines.single.id;
      t = TicketEngine.sendRound(t, now: now);
      expect(t.lines.single.id, id);
      expect(t.lines.single.stage, LineStage.sent);
    });

    test('adding the same item to a sent table makes a new line with a new id', () {
      var t = ok(TicketEngine.addLine(ticket(const []), burger));
      t = TicketEngine.sendRound(t, now: now);
      t = ok(TicketEngine.addLine(t, burger));
      expect(t.lines, hasLength(2));
      expect(t.lines[0].id, isNot(t.lines[1].id));
      expect(t.lines[0].key, t.lines[1].key);
    });

    test('a merge into an existing draft keeps that draft\'s id', () {
      var t = ok(TicketEngine.addLine(ticket(const []), burger));
      final id = t.lines.single.id;
      t = ok(TicketEngine.addLine(t, burger));
      expect(t.lines.single.quantity, 2);
      expect(t.lines.single.id, id);
    });
  });

  group('voiding one round of a dish (XORD-065)', () {
    test('voids that round only', () {
      final round1 = sent(burger, 1, quantity: 2);
      final round2 = sent(burger, 2);
      final t = ok(TicketEngine.voidLine(ticket([round1, round2]), round2.id, by: 4, now: now));

      expect(t.lines.where((l) => l.isVoided).map((l) => l.id), [round2.id]);
      expect(t.lines.firstWhere((l) => l.id == round1.id).isVoided, isFalse);
      expect(t.totals.subtotal.minor, 20000, reason: 'round 1\'s two burgers are still charged');
    });

    test('records the event against that line', () {
      final round1 = sent(burger, 1, quantity: 2);
      final round2 = sent(burger, 2);
      final t = ok(TicketEngine.voidLine(ticket([round1, round2]), round2.id, by: 4, now: now));

      final event = t.lineEvents.single;
      expect(event.lineId, round2.id);
      expect(event.lineKey, round2.key, reason: 'the stored key column is unchanged');
      expect(event.quantityBefore, 1, reason: 'not round 1\'s two');
    });

    test('voiding round 1 afterwards still works, and only once', () {
      final round1 = sent(burger, 1, quantity: 2);
      final round2 = sent(burger, 2);
      var t = ok(TicketEngine.voidLine(ticket([round1, round2]), round2.id, by: 4, now: now));
      t = ok(TicketEngine.voidLine(t, round1.id, by: 4, now: now));
      expect(t.lines.every((l) => l.isVoided), isTrue);
      expect(TicketEngine.voidLine(t, round1.id, by: 4, now: now).refusal, isA<AlreadyVoided>());
    });
  });

  group('pricing one round of a dish', () {
    test('a price override lands on that line only', () {
      final round1 = sent(burger, 1);
      final round2 = sent(burger, 2);
      final t = ok(TicketEngine.overridePrice(
        ticket([round1, round2]),
        round2.id,
        const Money(8000),
        by: 4,
        now: now,
      ));
      expect(t.lines.firstWhere((l) => l.id == round2.id).unitPrice.minor, 8000);
      expect(t.lines.firstWhere((l) => l.id == round1.id).isRepriced, isFalse);
      expect(t.totals.subtotal.minor, 18000);
    });

    test('a line discount lands on that line and counts once', () {
      final round1 = sent(burger, 1);
      final round2 = sent(burger, 2);
      final t = ok(TicketEngine.applyLineDiscount(
        ticket([round1, round2]),
        round2.id,
        tenPercent,
        now: now,
        appliedBy: 4,
      ));

      expect(t.discountOn(t.lines.firstWhere((l) => l.id == round2.id)), isNotNull);
      expect(t.discountOn(t.lines.firstWhere((l) => l.id == round1.id)), isNull);
      expect(t.totals.discount.minor, 1000);

      // The other round can take its own discount.
      final both = ok(TicketEngine.applyLineDiscount(t, round1.id, tenPercent, now: now, appliedBy: 4));
      expect(both.totals.discount.minor, 2000);
    });

    test('voiding the discounted round takes its discount with it, not the other\'s', () {
      final round1 = sent(burger, 1);
      final round2 = sent(burger, 2);
      var t = ok(TicketEngine.applyLineDiscount(ticket([round1, round2]), round1.id, tenPercent, now: now, appliedBy: 4));
      t = ok(TicketEngine.voidLine(t, round2.id, by: 4, now: now));
      expect(t.totals.discount.minor, 1000, reason: 'round 1 is still charged and still discounted');
      t = ok(TicketEngine.voidLine(t, round1.id, by: 4, now: now));
      expect(t.totals.discount.minor, 0);
    });
  });

  group('two drafts of one dish with different notes', () {
    Ticket twoDrafts() {
      var t = ok(TicketEngine.addLine(ticket(const []), burger, note: 'no onions'));
      t = ok(TicketEngine.addLine(t, burger, note: 'well done'));
      t = ok(TicketEngine.addLine(t, fries));
      return t;
    }

    test('changing one quantity leaves the other', () {
      final t0 = twoDrafts();
      final second = t0.lines[1];
      final t = TicketEngine.changeQuantity(t0, second.id, 1);
      expect(t.lines.firstWhere((l) => l.id == second.id).quantity, 2);
      expect(t.lines.firstWhere((l) => l.id == t0.lines[0].id).quantity, 1);
    });

    test('cancelling one leaves the other', () {
      final t0 = twoDrafts();
      final first = t0.lines[0];
      final t = ok(TicketEngine.cancelLine(t0, first.id, by: 4, now: now));
      expect(t.lines.map((l) => l.note), ['well done', null]);
      expect(t.lineEvents.single.lineId, first.id);
    });

    test('a note change touches one line', () {
      final t0 = twoDrafts();
      final first = t0.lines[0];
      final t = ok(TicketEngine.setLineNote(t0, first.id, 'no salt'));
      expect(t.lines.map((l) => l.note), ['no salt', 'well done', null]);
      expect(t.lines[0].id, first.id, reason: 'a note change is the same line');
    });

    test('removing one leaves the other', () {
      final t0 = twoDrafts();
      final t = TicketEngine.removeLine(t0, t0.lines[1].id);
      expect(t.lines.map((l) => l.note), ['no onions', null]);
    });
  });

  group('a caller that still names a line by its key', () {
    test('is understood when exactly one line has that key', () {
      final t = ok(TicketEngine.voidLine(ticket([sent(burger, 1), sent(fries, 1)]), '${burger.id}:', by: 4, now: now));
      expect(t.lines.where((l) => l.isVoided).single.product.id, 1);
    });

    test('is refused when two lines share it, rather than guessing', () {
      final result = TicketEngine.voidLine(ticket([sent(burger, 1), sent(burger, 2)]), '1:', by: 4, now: now);
      expect(result.refusal, isA<LineNotOnTicket>());
    });
  });

  group('a parked ticket keeps its line ids', () {
    final catalog = Catalog(
      categories: const [Category(id: 1, nameEn: 'Mains')],
      products: const [burger, fries],
      modifierGroups: const [],
      syncedAt: DateTime.utc(2026, 12, 15),
    );

    Ticket roundTrip(Ticket t) => ParkedTicketCodec.decode(
      (jsonDecode(jsonEncode(ParkedTicketCodec.encode(t))) as Map).cast<String, Object?>(),
      catalog,
    )!;

    test('lines, events and discounts come back naming the same lines', () {
      final round1 = sent(burger, 1);
      final round2 = sent(burger, 2);
      var t = ok(TicketEngine.applyLineDiscount(ticket([round1, round2]), round2.id, tenPercent, now: now, appliedBy: 4));
      t = ok(TicketEngine.voidLine(t, round1.id, by: 4, now: now));

      final back = roundTrip(t);
      expect(back.lines.map((l) => l.id), [round1.id, round2.id]);
      expect(back.lineEvents.single.lineId, round1.id);
      expect(back.discounts.single.lineId, round2.id);
      expect(back.totals.discount.minor, 1000, reason: 'round 2 is still discounted, round 1 voided');
      expect(back.totals.subtotal.minor, t.totals.subtotal.minor);
    });

    test('a payload from before line ids gets stable ids by position', () {
      final payload = (jsonDecode(jsonEncode(ParkedTicketCodec.encode(ticket([sent(burger, 1), sent(burger, 2)])))) as Map)
          .cast<String, Object?>();
      for (final line in payload['lines']! as List) {
        (line as Map).remove('id');
      }
      final a = ParkedTicketCodec.decode(payload, catalog)!;
      final b = ParkedTicketCodec.decode(payload, catalog)!;
      expect(a.lines.map((l) => l.id), ['legacy-0', 'legacy-1']);
      expect(b.lines.map((l) => l.id), a.lines.map((l) => l.id), reason: 'the same on every read');
      // And they can be acted on one at a time.
      final voided = ok(TicketEngine.voidLine(a, 'legacy-1', by: 4, now: now));
      expect(voided.lines.map((l) => l.isVoided), [false, true]);
    });

    test('a discount written before line ids falls on the first charged line of its key', () {
      final t = ticket([
        sent(burger, 1),
        sent(burger, 2),
      ]);
      final legacy = t.copyWith(
        discounts: [
          const AppliedDiscount(
            nameSnapshot: 'Old',
            kind: DiscountKind.fixed,
            amount: Money(500),
            appliedByStaffId: 4,
            lineKey: '1:',
          ),
        ],
      );
      expect(legacy.lineOf(legacy.discounts.single)?.id, t.lines.first.id);
      expect(legacy.totals.discount.minor, 500);
    });
  });

  group('the receipt', () {
    test('a discounted round prints apart; undiscounted rounds still merge', () {
      final round1 = sent(burger, 1);
      final round2 = sent(burger, 2);
      final round3 = sent(burger, 3);
      final t = ok(TicketEngine.applyLineDiscount(ticket([round1, round2, round3]), round3.id, tenPercent, now: now, appliedBy: 4));

      final lines = ReceiptData.fromTicket(t).lines;
      expect(lines.map((l) => l.quantity), [2, 1], reason: 'rounds 1 and 2 merge, the discounted round 3 does not');
    });
  });
}
