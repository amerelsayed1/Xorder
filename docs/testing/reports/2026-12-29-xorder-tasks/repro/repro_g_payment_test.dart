// Agent G, 2026-12-29. Asserts TODAY'S behaviour: passes while the finding exists.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

class _CannotSave extends FakeOrdersRepository {
  final tried = <Ticket>[];
  @override
  Future<SubmitOrderResult> submit(
    Ticket ticket, {
    PosStaff? servedBy,
    int? parkedVersion,
  }) async {
    tried.add(ticket);
    throw StateError('settle failed (offline)');
  }
}

void main() {
  testWidgets('G-04 a card taken outside the till is dropped when saving fails',
      (tester) async {
    late WidgetRef ref;
    final orders = _CannotSave();
    tester.view
      ..physicalSize = const Size(1440, 900)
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
          home: Consumer(builder: (context, r, _) {
            ref = r;
            return SaleScreen(onLock: () {}, onTables: () {}, onOrders: () {});
          }),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ref.read(signedInStaffProvider.notifier).signIn(const PosStaff(
          id: 2, name: 'Rana A.', username: 'rana',
          role: FakeSessionRepository.cashier));
    ref.read(ticketProvider.notifier).setOrderType(OrderType.takeaway);
    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);

    await tester.tap(find.text('Card').first);
    await tester.pumpAndSettle();
    // The approval number from the bank's own terminal.
    await tester.enterText(find.byType(TextField).last, '445566');
    await tester.tap(find.text('TAKE PAYMENT'));
    await tester.pumpAndSettle();

    expect(orders.tried.single.tenders.single.reference, '445566');
    expect(orders.tried.single.tenders.single.countsAsCash, isFalse);
    expect(ref.read(ticketProvider).tenders, isEmpty,
        reason: 'nothing on the bill says a card was approved');
    expect(ref.read(idleLockGuardProvider).isHeld, isFalse,
        reason: 'and the till may now lock on it');
    expect(find.textContaining('445566'), findsNothing,
        reason: 'the approval number is gone too');
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      if ((t.data ?? '').toLowerCase().contains('record')) {
        debugPrint('message: ${t.data}');
      }
    }
  });
}
