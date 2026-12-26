import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/reason_code.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/authorization.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// XORD-107, owner's rules of 2026-12-14: a bill of 0.00 closes only as a
/// free bill — a supervisor's PIN every time, a reason from its own list, and
/// who ate it (the member of staff for a staff meal, otherwise a customer's
/// name and phone). The engine is where the rule lives; the payment screen
/// only asks the questions.
void main() {
  const sandwich = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Kofta sandwich',
    price: Money(10000),
  );

  const supervisor = PosStaff(
    id: 9,
    name: 'Hany',
    capabilities: {PosCapability.discountApply},
  );
  const cashier = PosStaff(id: 4, name: 'Nour');

  ReasonCode reason(String code, {ReasonScope scope = ReasonScope.freeBill}) =>
      ReasonCode(id: 30, scope: scope, code: code, nameEn: code, nameAr: 'ع');

  final staffMeal = reason('staff_meal');
  final complaint = reason('complaint');

  /// One sandwich at 100.00, dine-in so it carries service and VAT, with a
  /// 100% discount on the line: a bill of 0.00.
  Ticket comped({String id = 'free-1'}) {
    var t = TicketEngine.addLine(
      Ticket(id: id, orderType: OrderType.dineIn),
      sandwich,
    ).ticket!;
    t = TicketEngine.applyCustomDiscount(
      t,
      name: 'Comp',
      kind: DiscountKind.percentage,
      appliedBy: 9,
      valueBp: 10000,
      lineKey: t.lines.single.key,
    ).ticket!;
    expect(t.totals.total.isZero, isTrue);
    return t;
  }

  Approval? approvalFor(Ticket t, {PosStaff approver = supervisor}) {
    final decision = Authorization.approve(
      approver: approver,
      capability: PosCapability.discountApply,
      subject: t.id,
    );
    return decision is Allowed ? decision.approval : null;
  }

  const customer = CustomerRecipient(name: ' Salma ', phone: '٠١٠٠ 123 4567');

  group('closes', () {
    test('a complaint comped to a customer, with the value given away', () {
      final t = comped();
      final result = TicketEngine.closeWithNothingDue(
        t,
        freeBill: FreeBillRequest(reason: complaint, recipient: customer),
        approval: approvalFor(t),
      );

      expect(result.isOk, isTrue, reason: '${result.refusal}');
      final free = result.ticket!.freeBill!;
      expect(free.approvedByStaffId, 9);
      expect(free.approvedByName, 'Hany');
      expect(free.reasonCode, 'complaint');
      expect(free.reasonId, 30);
      // Trimmed, and the phone normalised the way the customer list keeps it.
      final who = free.recipient as CustomerRecipient;
      expect(who.name, 'Salma');
      expect(who.phone, '01001234567');
      // What the customer would have paid: the sandwich with the discount
      // taken back off, service and VAT included — never the 0.00 charged.
      expect(free.value, TicketEngine.freeBillValue(t));
      expect(
        free.value.minor,
        t.copyWith(discounts: const []).totals.total.minor,
      );
      expect(free.value.minor, greaterThan(10000));
      expect(result.ticket!.tenders, isEmpty);
      expect(result.ticket!.totals.isSettled, isTrue);
    });

    test('a staff meal to the member of staff who ate it', () {
      final t = comped();
      final result = TicketEngine.closeWithNothingDue(
        t,
        freeBill: FreeBillRequest(
          reason: staffMeal,
          recipient: const StaffRecipient(staffId: 12, name: 'Karim'),
        ),
        approval: approvalFor(t),
      );

      expect(result.isOk, isTrue, reason: '${result.refusal}');
      expect(result.ticket!.freeBill!.isStaffMeal, isTrue);
      expect(
        (result.ticket!.freeBill!.recipient as StaffRecipient).staffId,
        12,
      );
    });

    test('a supervisor may approve their own bill with their own PIN', () {
      // Always a PIN, not always a second person: a café with one supervisor
      // on shift must still be able to give a meal away.
      final t = comped();
      expect(
        TicketEngine.closeWithNothingDue(
          t,
          freeBill: FreeBillRequest(reason: complaint, recipient: customer),
          approval: approvalFor(t),
        ).isOk,
        isTrue,
      );
    });
  });

  group('refuses', () {
    TicketResult close(
      Ticket t,
      FreeBillRequest? request, {
      Approval? approval,
      bool approve = true,
    }) => TicketEngine.closeWithNothingDue(
      t,
      freeBill: request,
      approval: approval ?? (approve ? approvalFor(t) : null),
    );

    FreeBillProblem? problemOf(TicketResult r) => switch (r.refusal) {
      FreeBillIncomplete(:final problem) => problem,
      _ => null,
    };

    test('with no approval, even though the discount was approved', () {
      // The comp's discount carries its own approval; that was for a price.
      final result = close(
        comped(),
        FreeBillRequest(reason: complaint, recipient: customer),
        approve: false,
      );
      expect(result.refusal, isA<FreeBillNeedsApproval>());
    });

    test('an approval given for another ticket', () {
      final other = comped(id: 'free-other');
      final result = close(
        comped(),
        FreeBillRequest(reason: complaint, recipient: customer),
        approval: approvalFor(other),
      );
      expect(result.refusal, isA<FreeBillNeedsApproval>());
    });

    test('an approval already used', () {
      final t = comped();
      final approval = approvalFor(t);
      const request = FreeBillRequest(
        reason: ReasonCode(
          id: 30,
          scope: ReasonScope.freeBill,
          code: 'complaint',
          nameEn: 'Complaint',
        ),
        recipient: customer,
      );
      expect(close(t, request, approval: approval).isOk, isTrue);
      expect(
        close(t, request, approval: approval).refusal,
        isA<FreeBillNeedsApproval>(),
      );
    });

    test('an approver who may not give discounts', () {
      final t = comped();
      // Authorization will not even lend it to a cashier.
      expect(approvalFor(t, approver: cashier), isNull);
      expect(
        close(
          t,
          FreeBillRequest(reason: complaint, recipient: customer),
          approve: false,
        ).refusal,
        isA<FreeBillNeedsApproval>(),
      );
    });

    test('with no reason', () {
      expect(
        problemOf(close(comped(), null)),
        FreeBillProblem.reasonMissing,
      );
      expect(
        problemOf(close(comped(), const FreeBillRequest(recipient: customer))),
        FreeBillProblem.reasonMissing,
      );
    });

    test('with a reason from another list', () {
      expect(
        problemOf(
          close(
            comped(),
            FreeBillRequest(
              reason: reason('staff_meal', scope: ReasonScope.discount),
              recipient: customer,
            ),
          ),
        ),
        FreeBillProblem.reasonNotForFreeBill,
      );
    });

    test('a reason that needs a note, without one', () {
      const other = ReasonCode(
        id: 31,
        scope: ReasonScope.freeBill,
        code: 'other',
        nameEn: 'Other',
        requiresNote: true,
      );
      expect(
        problemOf(
          close(
            comped(),
            const FreeBillRequest(reason: other, note: '  ', recipient: customer),
          ),
        ),
        FreeBillProblem.noteMissing,
      );
    });

    test('a staff meal with nobody picked, or with a customer', () {
      expect(
        problemOf(close(comped(), FreeBillRequest(reason: staffMeal))),
        FreeBillProblem.staffMealNeedsStaff,
      );
      expect(
        problemOf(
          close(
            comped(),
            FreeBillRequest(reason: staffMeal, recipient: customer),
          ),
        ),
        FreeBillProblem.staffMealNeedsStaff,
      );
    });

    test('a customer reason given to a member of staff', () {
      expect(
        problemOf(
          close(
            comped(),
            FreeBillRequest(
              reason: complaint,
              recipient: const StaffRecipient(staffId: 12, name: 'Karim'),
            ),
          ),
        ),
        FreeBillProblem.customerNeedsName,
      );
    });

    test('a customer with no name', () {
      expect(
        problemOf(
          close(
            comped(),
            FreeBillRequest(
              reason: complaint,
              recipient: const CustomerRecipient(name: ' ', phone: '0100'),
            ),
          ),
        ),
        FreeBillProblem.customerNeedsName,
      );
    });

    test('a customer with no phone, or one with no digits', () {
      for (final phone in ['', '   ', '+', 'none']) {
        expect(
          problemOf(
            close(
              comped(),
              FreeBillRequest(
                reason: complaint,
                recipient: CustomerRecipient(name: 'Salma', phone: phone),
              ),
            ),
          ),
          FreeBillProblem.customerNeedsPhone,
          reason: 'phone "$phone"',
        );
      }
    });

    test('incomplete details do not spend the PIN', () {
      final t = comped();
      final approval = approvalFor(t);
      expect(
        close(t, FreeBillRequest(reason: complaint), approval: approval)
            .refusal,
        isA<FreeBillIncomplete>(),
      );
      expect(approval!.isSpent, isFalse);
      expect(
        close(
          t,
          FreeBillRequest(reason: complaint, recipient: customer),
          approval: approval,
        ).isOk,
        isTrue,
      );
    });

    test('a bill with something still owed', () {
      final owed = TicketEngine.addLine(
        Ticket(id: 'owed', orderType: OrderType.takeaway),
        sandwich,
      ).ticket!;
      expect(
        close(owed, FreeBillRequest(reason: complaint, recipient: customer))
            .refusal,
        isA<AmountStillDue>(),
      );
    });
  });

  test('the four seeded reasons, staff meal among them, are a list of their '
      'own and required', () {
    final codes = [
      for (final r in SystemReasons.seededFor(ReasonScope.freeBill)) r.code,
    ];
    expect(codes, ['staff_meal', 'complaint', 'owner_guest', 'promotion']);
    expect(codes, contains(staffMealReasonCode));
    expect(SystemReasons.seededScopes, contains(ReasonScope.freeBill));
    expect(
      SystemReasons.defaultRequirement(ReasonScope.freeBill),
      ReasonRequirement.required,
    );
    for (final r in SystemReasons.seededFor(ReasonScope.freeBill)) {
      expect(r.nameAr, isNot(r.nameEn));
    }
    expect(ReasonScope.fromWire('free_bill'), ReasonScope.freeBill);
  });
}
