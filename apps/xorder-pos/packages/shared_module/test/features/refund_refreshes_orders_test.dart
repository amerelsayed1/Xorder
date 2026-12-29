import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/order_record.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/reason_code.dart';
import 'package:shared_module/domain/models/refund.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/admin_repositories.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/refund_engine.dart';
import 'package:shared_module/features/admin_mode/supervisor_override.dart';
import 'package:shared_module/features/history/presentation/order_detail_pane.dart';
import 'package:shared_module/features/history/presentation/order_history_screen.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// A refund shows on the orders list at once.
///
/// On a real till (2026-12-28) the list and the open order both stayed "paid"
/// after a refund. The pane had asked for a re-read; the re-read never ran.
/// Opening the shift had switched the tax settings to the shift's own, and the
/// live ticket's listeners rebuilt a provider while Riverpod was walking its
/// dependencies. That threw, and Riverpod's refresh queue stays stuck after a
/// throw: from then on nothing invalidated was re-read until the app restarted.
///
/// So the shift is opened here first. Without that step the list refreshes
/// even with the defect.
void main() {
  testWidgets('a refund given after the shift opened shows at once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final history = FakeOrderHistoryRepository(
      orders: [_order(OrderStatus.paid)],
      details: {1: _detail(OrderStatus.paid)},
    );
    final refunds = _Refunds(history);
    Map<String, Object?>? pinned;
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        orderHistoryRepositoryProvider.overrideWithValue(history),
        refundsRepositoryProvider.overrideWithValue(refunds),
        reasonsRepositoryProvider.overrideWithValue(const _Reasons()),
        staffDirectoryRepositoryProvider.overrideWithValue(const _Directory()),
        auditRepositoryProvider.overrideWithValue(FakeAuditRepository()),
        staffDirectoryProvider.overrideWith((ref) async => const []),
        secretStoreProvider.overrideWithValue(InMemorySecretStore()),
        signedInStaffProvider.overrideWith(_Till.new),
        shiftMoneyPayloadProvider.overrideWith((ref) async => pinned),
        liveMoneyPayloadProvider.overrideWith(
          (ref) async => _money('inclusive'),
        ),
      ],
    );
    addTearDown(container.dispose);
    // The sale screen and the status bar hold the ticket for the app's life.
    container.listen(ticketProvider, (_, _) {});

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(PosPalette.light),
          localizationsDelegates: const [
            AppLocalizations(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: OrderHistoryScreen(onClose: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The shift opens and pins its own tax settings.
    pinned = _money('exclusive');
    container.invalidate(shiftMoneyPayloadProvider);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    const s = EnStrings();
    expect(find.text('REFUNDED'), findsNothing);
    await tester.tap(find.text('INV-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.refundAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(SystemReasons.seeded.first.nameEn));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refund 15.00 EGP'));
    await tester.pumpAndSettle();

    // The cashier may not refund alone: a supervisor's PIN, then Continue.
    expect(find.byType(SupervisorOverrideDialog), findsOneWidget);
    for (final key in const [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(refunds.issued, hasLength(1));
    // The row in the list and the head of the open order, two chips each.
    expect(
      find.descendant(
        of: find.byType(OrderDetailPane),
        matching: find.text('REFUNDED'),
      ),
      findsWidgets,
    );
    expect(find.text('REFUNDED').evaluate().length, greaterThanOrEqualTo(4));
    // Nothing left to give back, so the button is dead.
    final refund = tester.widget<PosButton>(
      find.widgetWithText(PosButton, s.refundAction),
    );
    expect(refund.onPressed, isNull);
  });
}

Map<String, Object?> _money(String mode) => {
  'revision': 1,
  'tax_rules': [
    {'id': 1, 'name': 'VAT', 'rate_bp': 1400, 'mode': mode, 'applies_to': null},
  ],
  'charges': <Object?>[],
};

OrderRecord _order(OrderStatus status) => OrderRecord(
  id: 1,
  clientTransactionId: 'txn-1',
  invoiceNumber: 'INV-1',
  status: status,
  orderType: OrderType.takeaway,
  occurredAt: DateTime.now(),
  subtotal: const Money(1500),
  discount: Money.zero,
  service: Money.zero,
  vat: Money.zero,
  total: const Money(1500),
  paidTotal: const Money(1500),
  refundedTotal: Money(status == OrderStatus.refunded ? 1500 : 0),
  servedByStaffId: _cashier.id,
);

OrderRecordDetail _detail(OrderStatus status) => OrderRecordDetail(
  order: _order(status),
  lines: [
    OrderRecordLine(
      id: 10,
      lineKey: 'L1',
      name: 'Water',
      quantity: 1,
      unitPrice: const Money(1500),
      lineTotal: const Money(1500),
      refundedQuantity: status == OrderStatus.refunded ? 1 : 0,
    ),
  ],
  payments: const [
    OrderRecordPayment(label: 'Cash', amount: Money(1500), tenderTypeId: 1),
  ],
  discounts: const [],
);

const _cashier = PosStaff(
  id: 5,
  name: 'Rana A.',
  capabilities: {PosCapability.operate},
);

class _Till extends SignedInStaffController {
  @override
  PosStaff? build() => _cashier;
}

/// Issues for real, then says so in the history, as one database would.
class _Refunds extends FakeRefundsRepository {
  _Refunds(this.history);

  final FakeOrderHistoryRepository history;

  @override
  Future<RefundResult> issue({
    required OrderRecord order,
    required RefundQuote quote,
    required PosStaff by,
    required List<RefundTender> tenders,
    required String clientRefundId,
    Approval? approval,
    int? reasonId,
    String? note,
  }) async {
    final result = await super.issue(
      order: order,
      quote: quote,
      by: by,
      tenders: tenders,
      clientRefundId: clientRefundId,
      approval: approval,
      reasonId: reasonId,
      note: note,
    );
    history.orders[0] = _order(OrderStatus.refunded);
    history.details[1] = _detail(OrderStatus.refunded);
    return result;
  }
}

class _Reasons implements ReasonsRepository {
  const _Reasons();

  @override
  Future<List<ReasonCode>> forScope(ReasonScope scope) async => [
    ReasonCode(
      id: 1,
      scope: scope,
      code: SystemReasons.seeded.first.code,
      nameEn: SystemReasons.seeded.first.nameEn,
      nameAr: SystemReasons.seeded.first.nameAr,
      sortOrder: 1,
    ),
  ];
}

class _Directory implements StaffDirectoryRepository {
  const _Directory();

  @override
  Future<PosStaff?> byPin(String pin) async => const PosStaff(
    id: 9,
    name: 'Hana M.',
    capabilities: {PosCapability.operate, PosCapability.orderRefund},
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}
