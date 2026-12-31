import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/reason_code.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/services/authorization.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// XORD-103 follow-up (owner decision 2026-12-14): a discount that grows back
/// past what was agreed for it goes back for approval before the bill is paid.
///
/// Since XORD-103 a percentage re-prices with its base, so "10% off" on two
/// sandwiches approved at 21.00 is 105.00 once somebody rings up eight more.
/// The cashier's ceiling and the supervisor's yes were both given for the
/// smaller figure; the till must not keep the bigger one in silence.
void main() {
  const sandwich = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Kofta sandwich',
    price: Money(10500),
  );

  // A cashier who may take 10% off and no more.
  const tenPercent = DiscountLimit(maxBp: 1000);
  // ...and one who may take off at most 30.00, whatever the share.
  const thirtyPounds = DiscountLimit(maxAmount: Money(3000));

  Ticket ticketOf(int quantity) => TicketEngine.addLine(
    Ticket(id: 'xord-103b', orderType: OrderType.takeaway),
    sandwich,
    quantity: quantity,
  ).ticket!;

  String keyOf(Ticket t) => t.lines.single.key;

  // XORD-107: a 0.00 bill closes only as a complete, approved free bill.
  // These tests are about the discount and the money, so they hand it one.
  const comp = FreeBillRequest(
    reason: ReasonCode(
      id: 3,
      scope: ReasonScope.freeBill,
      code: 'complaint',
      nameEn: 'Complaint compensation',
    ),
    recipient: CustomerRecipient(name: 'Salma', phone: '01001234567'),
  );
  Approval? approvalFor(Ticket t) =>
      (Authorization.approve(
                approver: const PosStaff(
                  id: 9,
                  name: 'Supervisor',
                  capabilities: {PosCapability.discountApply},
                ),
                capability: PosCapability.discountApply,
                subject: t.id,
              )
              as Allowed)
          .approval;
  TicketResult close(Ticket t, {DiscountLimit? limit}) =>
      TicketEngine.closeWithNothingDue(
        t,
        freeBill: comp,
        approval: approvalFor(t),
        discountLimit: limit,
      );

  Ticket withLineDiscount(
    Ticket t, {
    required int bp,
    DiscountLimit? limit,
    String? approvedBy,
  }) {
    final result = TicketEngine.applyCustomDiscount(
      t,
      name: 'Typed',
      kind: DiscountKind.percentage,
      appliedBy: 1,
      valueBp: bp,
      lineKey: keyOf(t),
      limit: limit,
      approvedByName: approvedBy,
      approvedByStaffId: approvedBy == null ? null : 9,
    );
    expect(result.isOk, isTrue, reason: '${result.refusal}');
    return result.ticket!;
  }

  TicketResult pay(Ticket t, {DiscountLimit? limit}) => TicketEngine.addTender(
    t,
    typeId: 1,
    label: 'Cash',
    countsAsCash: true,
    discountLimit: limit,
  );

  group('what was agreed is carried on the discount', () {
    test('the amount it came to when it was applied', () {
      final t = withLineDiscount(ticketOf(2), bp: 1000, limit: tenPercent);
      expect(t.discounts.single.agreedAmount?.minor, 2100);
    });

    test('kept through a re-price, down and back up', () {
      var t = withLineDiscount(ticketOf(2), bp: 1000, limit: tenPercent);
      t = TicketEngine.changeQuantity(t, keyOf(t), -1);
      expect(t.discounts.single.amount.minor, 1050);
      expect(t.discounts.single.agreedAmount?.minor, 2100);
    });
  });

  group('a discount within the cashier\'s own limit', () {
    test('that grew past their cash ceiling is refused at payment', () {
      // 10% of 2 × 105.00 = 21.00, inside 30.00; of 4 it is 42.00, outside.
      var t = withLineDiscount(ticketOf(2), bp: 1000, limit: thirtyPounds);
      t = TicketEngine.changeQuantity(t, keyOf(t), 2);
      expect(t.discounts.single.amount.minor, 4200);

      final result = pay(t, limit: thirtyPounds);

      expect(result.isOk, isFalse);
      final refusal = result.refusal! as DiscountNeedsApproval;
      expect(refusal.discount.amount.minor, 4200);
      expect(refusal.base.minor, 42000);
      expect(refusal.limit, same(thirtyPounds));
    });

    test('that grew but is still inside their limit is paid as before', () {
      // 10% is 10% however many sandwiches: the share never passes the cap.
      var t = withLineDiscount(ticketOf(2), bp: 1000, limit: tenPercent);
      t = TicketEngine.changeQuantity(t, keyOf(t), 8);

      expect(pay(t, limit: tenPercent).isOk, isTrue);
    });

    test('that shrank is paid as before', () {
      // Grown past 30.00 and back: asked of what it is at payment.
      var t = withLineDiscount(ticketOf(2), bp: 1000, limit: thirtyPounds);
      t = TicketEngine.changeQuantity(t, keyOf(t), 2);
      t = TicketEngine.changeQuantity(t, keyOf(t), -3);
      expect(t.discounts.single.amount.minor, 1050);

      expect(pay(t, limit: thirtyPounds).isOk, isTrue);
    });

    test('given by a manager, unchanged, is not re-asked of the cashier', () {
      // A manager put 50% on; a cashier at 10% takes the money. Nothing grew,
      // so nothing was given beyond what somebody allowed to give it agreed.
      final t = withLineDiscount(ticketOf(2), bp: 5000);

      expect(pay(t, limit: tenPercent).isOk, isTrue);
    });
  });

  group('a fixed discount whose bill shrank under it', () {
    Ticket fixedOff(Ticket t, {DiscountLimit? limit}) {
      final result = TicketEngine.applyCustomDiscount(
        t,
        name: 'Typed',
        kind: DiscountKind.fixed,
        appliedBy: 1,
        valueMinor: const Money(10500),
        lineKey: keyOf(t),
        limit: limit,
      );
      expect(result.isOk, isTrue, reason: '${result.refusal}');
      return result.ticket!;
    }

    test('105.00 off ten is 10%; cut to one it is the whole sandwich, and '
        'the cashier at 10% is asked for a supervisor', () {
      // The amount never grew — 105.00 both times — so a check on the
      // amount alone let a 100% comp through with no supervisor and, since
      // XORD-107, no tender either.
      var t = fixedOff(ticketOf(10), limit: tenPercent);
      t = TicketEngine.changeQuantity(t, keyOf(t), -9);
      expect(t.discounts.single.amount.minor, 10500);
      expect(t.totals.total.isZero, isTrue);

      expect(pay(t, limit: tenPercent).refusal, isA<DiscountNeedsApproval>());
      expect(
        close(t, limit: tenPercent).refusal,
        isA<DiscountNeedsApproval>(),
      );
    });

    test('somebody who may give that much is not asked', () {
      var t = fixedOff(ticketOf(10), limit: tenPercent);
      t = TicketEngine.changeQuantity(t, keyOf(t), -9);

      expect(
        close(t, limit: DiscountLimit.unlimited).isOk,
        isTrue,
      );
    });

    test('a percentage that only rounded differently has not grown', () {
      // 33.33% of 3 × 105.00 and of 1 × 105.00: the share is the same, the
      // piastre rounding is not growth.
      var t = withLineDiscount(ticketOf(3), bp: 3333);
      t = TicketEngine.changeQuantity(t, keyOf(t), -2);
      final d = t.discounts.single;

      expect(d.grewPastAgreed(t.lines.single.lineTotal), isFalse);
      expect(pay(t, limit: tenPercent).isOk, isTrue);
    });
  });

  group('a discount a supervisor approved', () {
    test('that grew past what they approved is refused at payment', () {
      var t = withLineDiscount(ticketOf(2), bp: 5000, approvedBy: 'Hana');
      expect(t.discounts.single.agreedAmount?.minor, 10500);
      t = TicketEngine.changeQuantity(t, keyOf(t), 1);

      final result = pay(t, limit: tenPercent);

      final refusal = result.refusal! as DiscountNeedsApproval;
      expect(refusal.discount.amount.minor, 15750);
      expect(refusal.discount.approvedByName, 'Hana');
    });

    test('that shrank is paid without asking again', () {
      var t = withLineDiscount(ticketOf(3), bp: 5000, approvedBy: 'Hana');
      t = TicketEngine.changeQuantity(t, keyOf(t), -1);

      expect(pay(t, limit: tenPercent).isOk, isTrue);
    });
  });

  group('approving the growth', () {
    test('records the approver and the new amount, and payment goes on', () {
      var t = withLineDiscount(ticketOf(2), bp: 5000, approvedBy: 'Hana');
      t = TicketEngine.changeQuantity(t, keyOf(t), 1);
      final needs = pay(t, limit: tenPercent).refusal! as DiscountNeedsApproval;

      final approved = TicketEngine.approveDiscount(
        t,
        needs.discount,
        approvedByName: 'Omar',
        approvedByStaffId: 12,
        limit: DiscountLimit.unlimited,
      );

      expect(approved.isOk, isTrue);
      final d = approved.ticket!.discounts.single;
      expect(d.approvedByName, 'Omar');
      expect(d.approvedByStaffId, 12);
      expect(d.agreedAmount?.minor, 15750);
      expect(d.amount.minor, 15750);
      expect(pay(approved.ticket!, limit: tenPercent).isOk, isTrue);
    });

    test('is held to the approver\'s own limit', () {
      var t = withLineDiscount(ticketOf(2), bp: 5000, approvedBy: 'Hana');
      t = TicketEngine.changeQuantity(t, keyOf(t), 1);
      final needs = pay(t, limit: tenPercent).refusal! as DiscountNeedsApproval;

      final approved = TicketEngine.approveDiscount(
        t,
        needs.discount,
        approvedByName: 'Omar',
        approvedByStaffId: 12,
        limit: const DiscountLimit(maxBp: 2000),
      );

      expect(approved.refusal, isA<DiscountAboveLimit>());
    });
  });

  group('the order discount', () {
    test('that grew past the cashier\'s cash ceiling is refused too', () {
      var t = ticketOf(2);
      t = TicketEngine.applyCustomDiscount(
        t,
        name: 'Typed',
        kind: DiscountKind.percentage,
        appliedBy: 1,
        valueBp: 1000,
        limit: thirtyPounds,
      ).ticket!;
      t = TicketEngine.changeQuantity(t, keyOf(t), 2);

      expect(pay(t, limit: thirtyPounds).refusal, isA<DiscountNeedsApproval>());
    });
  });

  group('a bill that comes to nothing (XORD-107)', () {
    Ticket comped() => withLineDiscount(ticketOf(1), bp: 10000);

    test('closes with no tender, and stays a bill with no payments', () {
      final t = comped();
      expect(t.totals.total.isZero, isTrue);

      final result = close(t);

      expect(result.isOk, isTrue);
      expect(result.ticket!.tenders, isEmpty);
      expect(result.ticket!.totals.isSettled, isTrue);
    });

    test('is refused while anything is still owed', () {
      final result = close(ticketOf(1));

      expect(result.refusal, isA<AmountStillDue>());
      expect((result.refusal! as AmountStillDue).due.minor, greaterThan(0));
    });

    test('is refused for an empty ticket', () {
      final result = close(Ticket(id: 'empty', orderType: OrderType.takeaway));
      expect(result.refusal, isA<NothingToTender>());
    });

    test('a comp that grew past the cashier\'s limit is asked about first', () {
      // The case a no-tender close would otherwise wave through: a 100% comp
      // within 30.00 on one sandwich... that is now two.
      var t = withLineDiscount(
        ticketOf(1),
        bp: 10000,
        limit: const DiscountLimit(maxAmount: Money(10500)),
      );
      t = TicketEngine.changeQuantity(t, keyOf(t), 1);

      final result = close(
        t,
        limit: const DiscountLimit(maxAmount: Money(10500)),
      );

      expect(result.refusal, isA<DiscountNeedsApproval>());
    });
  });
}
