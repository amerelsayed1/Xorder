import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/receipt/receipt_dialog.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-148: a recorded sale gives up its id the moment it is recorded.
///
/// The id used to change only when the receipt's New sale or Print was
/// pressed. The idle lock and Switch user close the receipt without either,
/// so the paid ticket stayed live under its old id; the next items rung up
/// and seated on a table were settled with an id the platform already held
/// for another order ("Already used for another order").
void main() {
  late WidgetRef ref;
  late GlobalKey<NavigatorState> navigator;

  Future<String> payTakeaway(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: fakeRepositoryOverrides(),
        child: MaterialApp(
          navigatorKey: navigator,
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
    final paidId = ref.read(ticketProvider).id;

    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsNothing);
    expect(find.byType(ReceiptDialog), findsOneWidget);
    return paidId;
  }

  testWidgets('the live ticket has a new id while the receipt is still open', (
    tester,
  ) async {
    final paidId = await payTakeaway(tester);

    final live = ref.read(ticketProvider);
    expect(live.id, isNot(paidId));
    expect(live.lines, isEmpty, reason: 'the paid lines left with the sale');
    expect(live.tenders, isEmpty);
  });

  testWidgets('a receipt closed without New sale (the idle lock) still leaves '
      'a fresh ticket', (tester) async {
    final paidId = await payTakeaway(tester);

    // What the lock does to an open dialog: it goes, no button pressed.
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptDialog), findsNothing);

    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    final next = ref.read(ticketProvider);
    expect(next.id, isNot(paidId));
    expect(next.lines, hasLength(1), reason: 'only the new item');
  });

  testWidgets("the receipt's New sale does not clear a ticket started since", (
    tester,
  ) async {
    await payTakeaway(tester);
    final fresh = ref.read(ticketProvider).id;

    await tester.tap(find.text('New sale'));
    await tester.pumpAndSettle();

    expect(ref.read(ticketProvider).id, fresh,
        reason: 'one sale, one new id: New sale has nothing left to clear');
  });
}
