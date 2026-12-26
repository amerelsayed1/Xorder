import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:shared_module/features/admin_mode/supervisor_override.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// The payment screen's half of three till fixes found on 2026-12-14.
///
/// - XORD-103 follow-up: a discount that grew past what was agreed, beyond
///   the cashier's own ceiling, brings a supervisor to the screen before any
///   money is taken — the engine refuses, the screen asks.
/// - XORD-107: a bill of 0.00 closes only as a free bill (see
///   payment_free_bill_test.dart).
/// - XORD-102 follow-up: no "CHANGE DUE" previewed for a card over-entry.
void main() {
  late WidgetRef ref;
  late FakeOrdersRepository orders;

  // Rana, the fakes' cashier, may take off 30.00; Amer (PIN 1234), the owner,
  // anything.
  const cashierCeiling = DiscountLimit(maxAmount: Money(3000));

  Future<void> atSale(WidgetTester tester) async {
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
          discountsRepositoryProvider.overrideWithValue(
            const _Ceilings(cashierCeiling),
          ),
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
    ref.read(signedInStaffProvider.notifier).signIn(
          const PosStaff(
            id: 2,
            name: 'Rana A.',
            username: 'rana',
            role: FakeSessionRepository.cashier,
          ),
        );
    ref.read(ticketProvider.notifier).setOrderType(OrderType.takeaway);
  }

  Future<void> addSoftDrink(WidgetTester tester) async {
    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
  }

  Future<void> toPayment(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
  }

  /// A percentage off the one line, put on within [limit].
  void discountLine(int bp, {DiscountLimit? limit}) {
    final ticket = ref.read(ticketProvider);
    final result = TicketEngine.applyCustomDiscount(
      ticket,
      name: 'Regular',
      kind: DiscountKind.percentage,
      appliedBy: 2,
      valueBp: bp,
      lineKey: ticket.lines.single.key,
      limit: limit,
    );
    expect(result.isOk, isTrue, reason: '${result.refusal}');
    ref.read(ticketProvider.notifier).applyEdit(result.ticket!);
  }

  group('a discount that grew past the cashier\'s ceiling (XORD-103)', () {
    Future<Money> grown(WidgetTester tester) async {
      await atSale(tester);
      await addSoftDrink(tester);
      // 50% of one drink is within 30.00; of ten it is not.
      discountLine(5000, limit: cashierCeiling);
      final agreed = ref.read(ticketProvider).discounts.single.amount;
      expect(agreed.minor, lessThanOrEqualTo(3000));
      final key = ref.read(ticketProvider).lines.single.key;
      ref.read(ticketProvider.notifier).changeQuantity(key, 9);
      await tester.pumpAndSettle();
      expect(
        ref.read(ticketProvider).discounts.single.amount.minor,
        greaterThan(3000),
      );
      return agreed;
    }

    testWidgets('brings a supervisor before any money is taken', (
      tester,
    ) async {
      await grown(tester);
      await toPayment(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.byType(SupervisorOverrideDialog), findsOneWidget);
      expect(ref.read(ticketProvider).tenders, isEmpty);
      expect(orders.submitted, isEmpty);
    });

    testWidgets('declined, nothing is taken and the discount is not kept '
        'as approved', (tester) async {
      await grown(tester);
      await toPayment(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(PaymentScreen), findsOneWidget);
      expect(ref.read(ticketProvider).tenders, isEmpty);
      expect(ref.read(ticketProvider).discounts.single.approvedByName, isNull);
      expect(orders.submitted, isEmpty);
    });

    testWidgets('approved, the sale goes through with the approver on the '
        'discount', (tester) async {
      await grown(tester);
      await toPayment(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (final digit in '1234'.split('')) {
        await tester.tap(find.widgetWithText(InkWell, digit).last);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text(const EnStrings().discountApplyAction).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(orders.submitted, hasLength(1));
      final paid = orders.submitted.single.discounts.single;
      expect(paid.approvedByName, 'Amer M.');
      expect(paid.agreedAmount?.minor, paid.amount.minor);
    });
  });

  group('a bill that comes to nothing (XORD-107)', () {
    testWidgets('asks why and who before anything closes; the whole flow '
        'is payment_free_bill_test', (tester) async {
      await atSale(tester);
      await addSoftDrink(tester);
      discountLine(10000);
      expect(ref.read(ticketProvider).totals.total.isZero, isTrue);
      await toPayment(tester);

      expect(
        find.text(const EnStrings().closeWithNothingDue),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('payment-take')));
      await tester.pumpAndSettle();

      // Owner's rule of 2026-12-14: a 0.00 bill is a free bill — a reason,
      // who received it and a supervisor's PIN — never a silent close. The
      // fakes have no free-bill reasons, so the screen says so and waits.
      expect(find.text(const EnStrings().enterAmountAboveZero), findsNothing);
      expect(find.text(const EnStrings().freeBillNoReasons), findsOneWidget);
      expect(orders.submitted, isEmpty);
      expect(find.byType(PaymentScreen), findsOneWidget);
    });

    test('the button reads as closing in Arabic too', () {
      expect(
        const ArStrings().closeWithNothingDue,
        isNot(const EnStrings().closeWithNothingDue),
      );
    });
  });

  group('the preview under the due (XORD-102)', () {
    testWidgets('shows no change for a card typed above the due', (
      tester,
    ) async {
      await atSale(tester);
      await addSoftDrink(tester);
      await toPayment(tester);

      await tester.tap(find.text('Card').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('1000'));
      await tester.pump();

      expect(find.text(const EnStrings().changeDue), findsNothing);
      expect(find.byKey(const Key('payment-after-entry')), findsNothing);
    });

    testWidgets('still shows the change for cash', (tester) async {
      await atSale(tester);
      await addSoftDrink(tester);
      await toPayment(tester);

      await tester.tap(find.text('1000'));
      await tester.pump();

      expect(find.text(const EnStrings().changeDue), findsOneWidget);
    });
  });
}

/// The cashier's ceiling, and none for the owner who approves.
class _Ceilings implements DiscountsRepository {
  const _Ceilings(this.cashier);

  final DiscountLimit cashier;

  @override
  Future<List<Discount>> all() async => const [];

  @override
  Future<DiscountLimit> limitFor(PosStaff? staff) async =>
      staff?.id == 1 ? DiscountLimit.unlimited : cashier;
}
