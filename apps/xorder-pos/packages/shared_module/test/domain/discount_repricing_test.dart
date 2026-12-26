import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// XORD-103: a discount keeps up with the bill it is on.
///
/// Found live on 2026-12-14: ten kofta sandwiches at 105.00, 50% off the line
/// (-525.00), then the quantity cut to one. The line was 105.00, the discount
/// still -525.00, and the bill 0.00 — a customer walking out with a sandwich
/// for nothing, on a till that had refused nothing. A percentage is a
/// percentage of what is on the bill NOW; a fixed amount never comes to more
/// than what it comes off.
void main() {
  const sandwich = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Kofta sandwich',
    price: Money(10500),
  );
  const fries = Product(
    id: 2,
    categoryId: 1,
    nameEn: 'Fries',
    price: Money(5000),
  );
  final now = DateTime(2026, 12, 14, 13);

  Ticket ticketOf(List<(Product, int)> lines) {
    var t = Ticket(id: 'xord-103', orderType: OrderType.takeaway);
    for (final (product, quantity) in lines) {
      t = TicketEngine.addLine(t, product, quantity: quantity).ticket!;
    }
    return t;
  }

  String keyOf(Ticket t, Product p) =>
      t.lines.firstWhere((l) => l.product.id == p.id).key;

  Ticket lineDiscount(
    Ticket t,
    Product p, {
    DiscountKind kind = DiscountKind.percentage,
    int? bp,
    Money? fixed,
  }) => TicketEngine.applyCustomDiscount(
    t,
    name: 'Typed',
    kind: kind,
    appliedBy: 1,
    valueBp: bp,
    valueMinor: fixed,
    lineKey: keyOf(t, p),
  ).ticket!;

  Ticket orderDiscount(
    Ticket t, {
    DiscountKind kind = DiscountKind.percentage,
    int? bp,
    Money? fixed,
  }) => TicketEngine.applyCustomDiscount(
    t,
    name: 'Typed',
    kind: kind,
    appliedBy: 1,
    valueBp: bp,
    valueMinor: fixed,
  ).ticket!;

  group('a percentage off a line', () {
    test(
      'the live case: 10 at 105.00, 50%, cut to 1 — 52.50 off, not 525.00',
      () {
        var t = lineDiscount(ticketOf([(sandwich, 10)]), sandwich, bp: 5000);
        expect(t.discounts.single.amount.minor, 52500);

        t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -9);

        expect(t.lines.single.quantity, 1);
        expect(t.discounts.single.amount.minor, 5250);
        expect(t.totals.discount.minor, 5250);
        expect(t.totals.total.minor, greaterThan(0));
      },
    );

    test('grows with the quantity, by the stepper or by adding again', () {
      var t = lineDiscount(ticketOf([(sandwich, 2)]), sandwich, bp: 1000);
      expect(t.discounts.single.amount.minor, 2100);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), 1);
      expect(t.discounts.single.amount.minor, 3150);

      t = TicketEngine.addLine(t, sandwich).ticket!;
      expect(t.lines.single.quantity, 4);
      expect(t.discounts.single.amount.minor, 4200);
    });

    test('a configured percentage keeps its ceiling when it grows', () {
      const tenUpTo30 = Discount(
        id: 7,
        code: 'TEN',
        nameEn: '10% up to 30.00',
        kind: DiscountKind.percentage,
        scope: DiscountScope.item,
        valueBp: 1000,
        maxDiscount: Money(3000),
      );
      var t = ticketOf([(sandwich, 2)]);
      t = TicketEngine.applyLineDiscount(
        t,
        keyOf(t, sandwich),
        tenUpTo30,
        now: now,
        appliedBy: 1,
      ).ticket!;
      expect(t.discounts.single.amount.minor, 2100);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), 8);

      expect(t.discounts.single.amount.minor, 3000);
    });

    test('follows a price override on its line', () {
      var t = lineDiscount(ticketOf([(sandwich, 2)]), sandwich, bp: 5000);
      t = TicketEngine.overridePrice(
        t,
        keyOf(t, sandwich),
        const Money(8000),
        by: 1,
        now: now,
      ).ticket!;

      expect(t.discounts.single.amount.minor, 8000);
    });
  });

  group('a fixed amount off a line', () {
    test('never comes to more than the line, and comes back when it grows', () {
      var t = lineDiscount(
        ticketOf([(sandwich, 3)]),
        sandwich,
        kind: DiscountKind.fixed,
        fixed: const Money(20000),
      );
      expect(t.discounts.single.amount.minor, 20000);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -2);
      expect(t.discounts.single.amount.minor, 10500);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), 2);
      expect(t.discounts.single.amount.minor, 20000);
    });
  });

  group('an order discount', () {
    test('a percentage re-prices when a line drops', () {
      var t = orderDiscount(ticketOf([(sandwich, 10), (fries, 1)]), bp: 5000);
      expect(t.discounts.single.amount.minor, 55000);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -9);

      expect(t.discounts.single.amount.minor, 7750);
      expect(t.totals.total.minor, greaterThan(0));
    });

    test('comes off what the line discounts leave, after either changes', () {
      var t = ticketOf([(sandwich, 2), (fries, 2)]);
      t = orderDiscount(t, bp: 1000);
      expect(t.orderDiscounts.single.amount.minor, 3100);

      // A line discount added after the order one shrinks the order's base.
      t = lineDiscount(t, fries, bp: 5000);
      expect(t.orderDiscounts.single.amount.minor, 2600);
    });

    test('a fixed amount is held to what is left of the bill', () {
      var t = orderDiscount(
        ticketOf([(sandwich, 2)]),
        kind: DiscountKind.fixed,
        fixed: const Money(15000),
      );
      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -1);

      expect(t.discounts.single.amount.minor, 10500);
    });

    test('a voided line is no longer part of what it comes off', () {
      var t = ticketOf([(sandwich, 1), (fries, 1)]);
      t = TicketEngine.sendRound(t, now: now);
      t = orderDiscount(t, bp: 1000);
      expect(t.discounts.single.amount.minor, 1550);

      t = TicketEngine.voidLine(t, keyOf(t, sandwich), by: 1, now: now).ticket!;

      expect(t.discounts.single.amount.minor, 500);
    });
  });

  group('a discount with nothing left to come off', () {
    test('goes with its line when the quantity reaches zero, and does not '
        'come back with the next one', () {
      var t = lineDiscount(ticketOf([(sandwich, 1)]), sandwich, bp: 5000);
      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -1);
      expect(t.discounts, isEmpty);

      t = TicketEngine.addLine(t, sandwich).ticket!;
      expect(t.discounts, isEmpty);
      expect(t.totals.total.minor, greaterThan(0));
    });

    test('goes with a removed line', () {
      var t = lineDiscount(
        ticketOf([(sandwich, 1), (fries, 1)]),
        sandwich,
        bp: 5000,
      );
      t = TicketEngine.removeLine(t, keyOf(t, sandwich));
      expect(t.discounts, isEmpty);
    });

    test(
      'is taken off rather than kept at zero, which no ledger row may be',
      () {
        // `pos_order_discounts.amount_minor > 0`: a zero discount is a sale the
        // database refuses at the till, with the customer waiting.
        var t = lineDiscount(ticketOf([(sandwich, 1)]), sandwich, bp: 5000);
        t = TicketEngine.overridePrice(
          t,
          keyOf(t, sandwich),
          Money.zero,
          by: 1,
          now: now,
        ).ticket!;

        expect(t.discounts, isEmpty);
      },
    );
  });

  test(
    'an old parked discount with no rate is kept, only held to its base',
    () {
      // A payload from an older build may carry a percentage's amount and not
      // its rate. Re-pricing it from "no rate" would quietly erase it.
      var t = ticketOf([(sandwich, 3)]);
      t = t.copyWith(
        discounts: [
          AppliedDiscount(
            nameSnapshot: 'Old',
            kind: DiscountKind.percentage,
            lineKey: keyOf(t, sandwich),
            amount: const Money(9000),
            appliedByStaffId: 1,
          ),
        ],
      );
      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), 0);
      expect(t.discounts.single.amount.minor, 9000);

      t = TicketEngine.changeQuantity(t, keyOf(t, sandwich), -2);
      expect(t.discounts.single.amount.minor, 9000);
      expect(t.lines.single.lineTotal.minor, 10500);
    },
  );
}
