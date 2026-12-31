import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/admin_mode/supervisor_override.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/receipt/receipt_dialog.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// Answers each submit as [answer] says; null saves it.
class _Orders extends FakeOrdersRepository {
  Object? answer;
  List<Tender>? paidAs;
  final tried = <Ticket>[];

  @override
  Future<SubmitOrderResult> submit(
    Ticket ticket, {
    PosStaff? servedBy,
    int? parkedVersion,
  }) async {
    tried.add(ticket);
    if (answer case final fails?) throw fails;
    await super.submit(ticket, servedBy: servedBy, parkedVersion: parkedVersion);
    return SubmitOrderResult(
      clientTransactionId: ticket.id,
      queued: true,
      settledAs: paidAs,
    );
  }
}

/// XORD-157 and XORD-158: money that may already have been taken is never
/// dropped from the screen in silence.
void main() {
  const en = EnStrings();

  Future<(WidgetRef, _Orders)> paying(
    WidgetTester tester, {
    bool table = false,
    Size size = const Size(1440, 900),
  }) async {
    late WidgetRef ref;
    final orders = _Orders()..answer = StateError('settle failed');
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakeRepositoryOverrides(),
          ordersRepositoryProvider.overrideWithValue(orders),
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
    if (table) {
      ref
          .read(ticketProvider.notifier)
          .attachTable(const DiningTable(id: 12, label: 'T12', seats: 4));
    } else {
      ref.read(ticketProvider.notifier).setOrderType(OrderType.takeaway);
    }
    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
    return (ref, orders);
  }

  Future<void> payByCard(WidgetTester tester) async {
    await tester.tap(find.text('Card').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '445566');
    await tester.tap(find.byKey(const Key('payment-take')));
    await tester.pumpAndSettle();
  }

  testWidgets('a card that did not save stays on the bill with its number, '
      'says not to charge again, and holds the lock off', (tester) async {
    final (ref, _) = await paying(tester);
    await payByCard(tester);

    expect(ref.read(ticketProvider).tenders.single.reference, '445566');
    expect(find.textContaining('445566'), findsOneWidget);
    expect(find.text(en.paymentNotSavedTitle), findsOneWidget);
    expect(find.text(en.savePaymentAgain), findsOneWidget);
    expect(find.text(en.takePayment), findsNothing);
    expect(ref.read(idleLockGuardProvider).isHeld, isTrue);
  });

  testWidgets('saving again sends the same payment under the same sale, once',
      (tester) async {
    final (ref, orders) = await paying(tester);
    await payByCard(tester);
    final id = orders.tried.single.id;

    orders.answer = null;
    await tester.tap(find.byKey(const Key('payment-take')));
    await tester.pumpAndSettle();

    expect(orders.tried, hasLength(2));
    expect(orders.tried.last.id, id);
    expect(orders.tried.last.tenders, hasLength(1), reason: 'not charged twice');
    expect(orders.tried.last.tenders.single.reference, '445566');
    expect(orders.submitted, hasLength(1));
    expect(find.byType(ReceiptDialog), findsOneWidget);
    expect(ref.read(ticketProvider).id, isNot(id));
  });

  testWidgets('closing the payment screen and coming back still says so',
      (tester) async {
    await paying(tester);
    await payByCard(tester);
    await tester.tap(find.text(en.backToTicket));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payment-not-saved')), findsOneWidget);
    expect(find.text(en.savePaymentAgain), findsOneWidget);
  });

  testWidgets('taking the unsaved card off needs a supervisor', (tester) async {
    final (ref, _) = await paying(tester);
    await payByCard(tester);
    await tester.tap(find.text('×'));
    await tester.pumpAndSettle();

    expect(find.byType(SupervisorOverrideDialog), findsOneWidget);
    expect(ref.read(ticketProvider).tenders, hasLength(1));
  });

  testWidgets('throwing the bill away names the card first', (tester) async {
    await paying(tester);
    await payByCard(tester);
    await tester.tap(find.text(en.backToTicket));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.voidTicket).first);
    await tester.pumpAndSettle();

    expect(find.text(en.clearTicketTitle), findsOneWidget);
    expect(find.textContaining('445566'), findsOneWidget);
  });

  testWidgets('cash that did not save goes back as before', (tester) async {
    final (ref, _) = await paying(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(ref.read(ticketProvider).tenders, isEmpty);
    expect(find.text(en.paymentCouldNotBeRecorded), findsOneWidget);
    expect(find.byKey(const Key('payment-not-saved')), findsNothing);
  });

  testWidgets('a table changed elsewhere names the card before letting it go',
      (tester) async {
    final (ref, orders) = await paying(tester, table: true);
    orders.answer = const CheckChangedElsewhere(12);
    await payByCard(tester);

    expect(find.byKey(const Key('payment-notice')), findsOneWidget);
    expect(find.textContaining('445566'), findsOneWidget);
    await tester.tap(find.byKey(const Key('payment-notice-ok')));
    await tester.pumpAndSettle();
    expect(ref.read(ticketProvider).tenders, isEmpty);
    expect(find.text(en.paymentCheckChanged('T12')), findsOneWidget);
  });

  testWidgets('split cash and card, then the table changed: the cash stays on '
      'the bill and the card is named', (tester) async {
    final (ref, orders) = await paying(tester, table: true);
    ref.read(ticketProvider.notifier).applyEdit(
          ref.read(ticketProvider).copyWith(tenders: const [
            Tender(typeId: 1, label: 'Cash', amount: Money(500), countsAsCash: true),
          ]),
        );
    await tester.pumpAndSettle();
    await payByCard(tester);
    expect(ref.read(ticketProvider).tenders, hasLength(2));

    orders.answer = const CheckChangedElsewhere(12);
    await tester.tap(find.byKey(const Key('payment-take')));
    await tester.pumpAndSettle();
    expect(find.textContaining('445566'), findsOneWidget);
    await tester.tap(find.byKey(const Key('payment-notice-ok')));
    await tester.pumpAndSettle();
    expect(ref.read(ticketProvider).tenders.single.amount.minor, 500);
  });

  testWidgets('already paid by card: cash is said to be given back, and the '
      'receipt shows the card', (tester) async {
    final (_, orders) = await paying(tester, table: true);
    orders
      ..answer = null
      ..paidAs = const [Tender(typeId: 2, label: 'Card', amount: Money(1000))];
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text(en.tableAlreadyPaidTitle), findsOneWidget);
    expect(find.textContaining('give it back'), findsOneWidget);
    expect(find.byType(ReceiptDialog), findsNothing, reason: 'read this first');
    await tester.tap(find.byKey(const Key('payment-notice-ok')));
    await tester.pumpAndSettle();
    final receipt = tester.widget<ReceiptDialog>(find.byType(ReceiptDialog));
    expect(receipt.ticket.tenders.single.label, 'Card');
  });

  testWidgets('already paid but edited since: nothing more is collected',
      (tester) async {
    final (ref, orders) = await paying(tester, table: true);
    orders.answer = const TableAlreadyPaid(12, [
      Tender(typeId: 2, label: 'Card', amount: Money(500)),
    ]);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('payment-notice')), findsOneWidget);
    expect(ref.read(ticketProvider).tenders, isEmpty);
    expect(orders.submitted, isEmpty);
  });

  testWidgets('the warning fits a small till screen', (tester) async {
    await paying(tester, size: const Size(1024, 768));
    await payByCard(tester);
    expect(find.byKey(const Key('payment-not-saved')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Arabic has its own words, with the amount kept readable', () {
    const ar = ArStrings();
    expect(ar.tableAlreadyPaidBody('X 100.00'), contains('X 100.00'));
    expect(ar.paymentNotSavedBody, contains(ar.savePaymentAgain));
    expect(ar.paymentNotSavedTitle, isNot(en.paymentNotSavedTitle));
  });
}
