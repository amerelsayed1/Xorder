import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// The platform refusing to settle while a diner's order waits (XORD-119).
class _PendingOnDashboard extends FakeOrdersRepository {
  _PendingOnDashboard(this.count);

  final int? count;
  int submits = 0;

  @override
  Future<SubmitOrderResult> submit(
    Ticket ticket, {
    PosStaff? servedBy,
    int? parkedVersion,
  }) async {
    submits++;
    throw TableHasPendingOrders(ticket.tableId!, count);
  }
}

/// XORD-119, the till half: a table the platform will not settle because a
/// WhatsApp order from it is still waiting for acceptance on the dashboard.
///
/// The platform answers 422 `REFUSED` `reason: pending_orders` (the cloud
/// app's `platform_settling_orders_test.dart` proves the reply becomes
/// [TableHasPendingOrders]); this is what the cashier sees: their own message,
/// how many orders, nothing taken, and the table still open.
void main() {
  Future<WidgetRef> payAtTable(
    WidgetTester tester,
    _PendingOnDashboard orders,
  ) async {
    late WidgetRef ref;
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
    ref
        .read(ticketProvider.notifier)
        .attachTable(const DiningTable(id: 12, label: 'T12', seats: 4));
    await tester.tap(find.text('Soft Drink'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);

    // Enter with nothing typed tenders the whole amount due and settles.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    return ref;
  }

  testWidgets('says how many orders wait on the dashboard, takes nothing, and '
      'leaves the table open', (tester) async {
    final orders = _PendingOnDashboard(2);
    final ref = await payAtTable(tester, orders);

    expect(orders.submits, 1);
    expect(find.byType(PaymentScreen), findsOneWidget, reason: 'not settled');
    expect(
      find.text(const EnStrings().paymentTablePendingOrders(2)),
      findsOneWidget,
    );
    expect(find.textContaining('2 orders from this table'), findsOneWidget);
    expect(
      find.text(const EnStrings().paymentCouldNotBeRecorded),
      findsNothing,
      reason: 'not the generic failure',
    );
    expect(ref.read(ticketProvider).tenders, isEmpty);
    expect(ref.read(ticketProvider).tableId, 12, reason: 'still on its table');
    expect(ref.read(ticketProvider).lines, hasLength(1));
  });

  testWidgets('one order, or a count the platform did not give, reads as one',
      (tester) async {
    await payAtTable(tester, _PendingOnDashboard(null));

    expect(
      find.text(const EnStrings().paymentTablePendingOrders(null)),
      findsOneWidget,
    );
  });

  test('Arabic has its own words for it, digits kept Latin', () {
    const ar = ArStrings();
    expect(ar.paymentTablePendingOrders(3), contains('3'));
    expect(ar.paymentTablePendingOrders(3), contains('لوحة التحكم'));
    expect(
      ar.paymentTablePendingOrders(null),
      isNot(const EnStrings().paymentTablePendingOrders(null)),
    );
  });
}
