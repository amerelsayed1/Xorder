import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/reason_code.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:shared_module/features/admin_mode/supervisor_override.dart';
import 'package:shared_module/features/payment/free_bill_dialog.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-107 at the payment screen: a bill of 0.00 closes only as a free bill
/// — why, who received it, then a supervisor's PIN, every time — and what was
/// asked is what is recorded.
void main() {
  const en = EnStrings();
  late WidgetRef ref;
  late FakeOrdersRepository orders;

  const rana = PosStaff(
    id: 2,
    name: 'Rana A.',
    username: 'rana',
    role: FakeSessionRepository.cashier,
  );

  Future<void> atPayment(WidgetTester tester, {PosStaff signedIn = rana}) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    orders = FakeOrdersRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakeRepositoryOverrides(),
          ordersRepositoryProvider.overrideWithValue(orders),
          reasonsRepositoryProvider.overrideWithValue(const _FreeBillReasons()),
        ],
        child: MaterialApp(
          theme: buildPosTheme(),
          home: Consumer(
            builder: (context, r, _) {
              ref = r;
              return SaleScreen(onLock: () {}, onTables: () {}, onOrders: () {});
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ref.read(signedInStaffProvider.notifier).signIn(signedIn);
    ref.read(ticketProvider.notifier).setOrderType(OrderType.takeaway);

    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    // Comped whole, already approved: the free bill must still ask.
    final ticket = ref.read(ticketProvider);
    final comped = TicketEngine.applyCustomDiscount(
      ticket,
      name: 'Comp',
      kind: DiscountKind.percentage,
      appliedBy: 1,
      valueBp: 10000,
      lineKey: ticket.lines.single.key,
      approvedByName: 'Amer M.',
      approvedByStaffId: 1,
    );
    ref.read(ticketProvider.notifier).applyEdit(comped.ticket!);
    expect(ref.read(ticketProvider).totals.total.isZero, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(find.text(en.closeWithNothingDue), findsOneWidget);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(FreeBillDialog), findsOneWidget);
    expect(orders.submitted, isEmpty, reason: 'nothing closes before the PIN');
  }

  Future<void> pickReason(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  Future<void> customer(WidgetTester tester, {String? name, String? phone}) async {
    if (name != null) {
      await tester.enterText(find.byKey(const Key('free-bill-name')), name);
    }
    if (phone != null) {
      await tester.enterText(find.byKey(const Key('free-bill-phone')), phone);
    }
    await tester.pump();
  }

  Future<void> continueToPin(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('free-bill-continue')));
    await tester.pumpAndSettle();
  }

  Future<void> pin(WidgetTester tester, String digits) async {
    expect(find.byType(SupervisorOverrideDialog), findsOneWidget);
    for (final digit in digits.split('')) {
      await tester.tap(find.widgetWithText(InkWell, digit).last);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.freeBillApproveAction).last);
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('a complaint, to a customer by name and phone, closes with a '
      "supervisor's PIN and is recorded as asked", (tester) async {
    await atPayment(tester);
    await close(tester);
    await pickReason(tester, 'Complaint compensation');
    await customer(tester, name: 'Salma', phone: '٠١٠٠١٢٣٤٥٦٧');
    await continueToPin(tester);
    expect(orders.submitted, isEmpty, reason: 'the PIN comes before the close');
    await pin(tester, '1234');
    await done(tester);

    expect(orders.submitted, hasLength(1));
    final sale = orders.submitted.single;
    expect(sale.tenders, isEmpty);
    final free = sale.freeBill!;
    expect(free.reasonCode, 'complaint');
    expect(free.approvedByStaffId, 1);
    expect(free.approvedByName, 'Amer M.');
    final who = free.recipient as CustomerRecipient;
    expect(who.name, 'Salma');
    expect(who.phone, '01001234567', reason: 'Arabic digits folded');
    expect(free.value, TicketEngine.freeBillValue(sale));
    expect(free.value.isPositive, isTrue);
    expect(find.byType(PaymentScreen), findsNothing, reason: 'closed');
  });

  testWidgets('a customer with no phone is refused before any PIN', (
    tester,
  ) async {
    await atPayment(tester);
    await close(tester);
    await pickReason(tester, 'Complaint compensation');
    await customer(tester, name: 'Salma');
    await continueToPin(tester);

    expect(find.byKey(const Key('free-bill-error')), findsOneWidget);
    expect(find.text(en.freeBillNeedsPhone), findsOneWidget);
    expect(find.byType(SupervisorOverrideDialog), findsNothing);
    expect(orders.submitted, isEmpty);
  });

  testWidgets('with no reason picked it says so', (tester) async {
    await atPayment(tester);
    await close(tester);
    await customer(tester, name: 'Salma', phone: '0100');
    await continueToPin(tester);

    expect(find.text(en.freeBillNeedsReason), findsOneWidget);
    expect(find.byType(SupervisorOverrideDialog), findsNothing);
  });

  testWidgets('a staff meal names a member of staff from the till, not a '
      'phone', (tester) async {
    await atPayment(tester);
    await close(tester);
    await pickReason(tester, 'Staff meal');

    expect(find.byKey(const Key('free-bill-phone')), findsNothing);
    await continueToPin(tester);
    expect(find.text(en.freeBillNeedsStaff), findsOneWidget);
    expect(find.byType(SupervisorOverrideDialog), findsNothing);

    await tester.tap(find.byKey(const Key('free-bill-staff-2')));
    await tester.pumpAndSettle();
    await continueToPin(tester);
    await pin(tester, '1234');
    await done(tester);

    final free = orders.submitted.single.freeBill!;
    expect(free.reasonCode, staffMealReasonCode);
    final who = free.recipient as StaffRecipient;
    expect(who.staffId, 2);
    expect(who.name, 'Rana A.');
  });

  testWidgets('the PIN is asked even of an owner who could give it alone', (
    tester,
  ) async {
    await atPayment(
      tester,
      signedIn: const PosStaff(
        id: 1,
        name: 'Amer M.',
        username: 'amer',
        role: FakeSessionRepository.owner,
      ),
    );
    await close(tester);
    await pickReason(tester, 'Promotion');
    await customer(tester, name: 'Salma', phone: '0100');
    await continueToPin(tester);

    expect(find.byType(SupervisorOverrideDialog), findsOneWidget);
    expect(orders.submitted, isEmpty);
  });

  testWidgets('a PIN that cannot approve it closes nothing', (tester) async {
    await atPayment(tester);
    await close(tester);
    await pickReason(tester, 'Complaint compensation');
    await customer(tester, name: 'Salma', phone: '0100');
    await continueToPin(tester);
    // Rana's own PIN: a cashier may not give a discount, so may not approve.
    await pin(tester, '5678');

    expect(find.text('Done'), findsNothing);
    expect(orders.submitted, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(ref.read(ticketProvider).freeBill, isNull);
  });

  testWidgets('backing out of the PIN leaves the bill open', (tester) async {
    await atPayment(tester);
    await close(tester);
    await pickReason(tester, 'Complaint compensation');
    await customer(tester, name: 'Salma', phone: '0100');
    await continueToPin(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(orders.submitted, isEmpty);
    expect(ref.read(ticketProvider).freeBill, isNull);
  });

  test('every free-bill problem has words in both languages', () {
    for (final problem in FreeBillProblem.values) {
      final english = freeBillProblemText(const EnStrings(), problem);
      final arabic = freeBillProblemText(const ArStrings(), problem);
      expect(english, isNotEmpty);
      expect(arabic, isNot(english), reason: '$problem');
    }
  });
}

/// The four seeded free-bill reasons, as a business starts with them.
class _FreeBillReasons implements ReasonsRepository {
  const _FreeBillReasons();

  @override
  Future<List<ReasonCode>> forScope(ReasonScope scope) async => [
    if (scope == ReasonScope.freeBill)
      for (final (i, r) in SystemReasons.seededFor(scope).indexed)
        ReasonCode(
          id: 100 + i,
          scope: scope,
          code: r.code,
          nameEn: r.nameEn,
          nameAr: r.nameAr,
          requiresNote: r.requiresNote,
          sortOrder: i + 1,
        ),
  ];
}
