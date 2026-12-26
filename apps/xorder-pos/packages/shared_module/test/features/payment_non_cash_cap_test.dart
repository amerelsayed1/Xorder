import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-102 on the screen: a card for more than the bill is refused, and the
/// cashier is told why — not "enter an amount above zero", which is what any
/// refusal used to read as, and which would have sent them hunting for a
/// typo in a perfectly good 1000.
void main() {
  late WidgetRef ref;

  Future<void> atPayment(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: fakeRepositoryOverrides(),
        child: MaterialApp(
          theme: buildPosTheme(),
          home: Consumer(
            builder: (context, r, _) {
              ref = r;
              return SaleScreen(
                onLock: () {},
                onTables: () {},
                onOrders: () {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ref.read(ticketProvider.notifier).setOrderType(OrderType.takeaway);
    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
  }

  testWidgets('a card above the due is refused with its own message, and '
      'nothing is taken', (tester) async {
    await atPayment(tester);
    final due = ref.read(ticketProvider).totals.due;

    await tester.tap(find.text('Card').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Authorisation / reference'),
      '4471',
    );
    await tester.tap(find.text('1000'));
    await tester.pump();
    await tester.tap(find.text('TAKE PAYMENT'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        const EnStrings().nonCashAboveDue(due.format(withCurrency: true)),
      ),
      findsOneWidget,
    );
    expect(find.text(const EnStrings().enterAmountAboveZero), findsNothing);
    expect(ref.read(ticketProvider).tenders, isEmpty);
    expect(find.byType(PaymentScreen), findsOneWidget);
  });

  testWidgets('cash above the due is still taken, with change', (tester) async {
    await atPayment(tester);
    final total = ref.read(ticketProvider).totals.total;

    await tester.tap(find.text('1000'));
    await tester.pump();
    await tester.tap(find.text('TAKE PAYMENT'));
    await tester.pumpAndSettle();

    // Settled, so the screen closed over a sale with change in it.
    expect(find.byType(PaymentScreen), findsNothing);
    expect(
      find.text(
        const EnStrings().nonCashAboveDue(total.format(withCurrency: true)),
      ),
      findsNothing,
    );
  });

  test('both languages say it, with the amount in Latin digits', () {
    const due = Money(77885);
    final en = const EnStrings().nonCashAboveDue(due.format());
    final ar = const ArStrings().nonCashAboveDue(due.format());
    expect(en, contains('778.85'));
    expect(ar, contains('778.85'));
    expect(ar, isNot(en));
  });
}
