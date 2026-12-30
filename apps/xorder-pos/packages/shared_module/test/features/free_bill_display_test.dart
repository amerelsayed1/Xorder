import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/order_record.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:shared_module/features/history/presentation/order_detail_pane.dart';
import 'package:shared_module/features/receipt/receipt_data.dart';
import 'package:shared_module/features/receipt/receipt_document.dart';
import 'package:shared_module/features/shift/presentation/shift_dialogs.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-107: where a free bill is seen after it closes — the slip, the sale in
/// history and the shift's Z report. Each one makes a claim a manager reads
/// back later; these assert the claim, not that something rendered.
void main() {
  const free = FreeBill(
    approvedByStaffId: 1,
    approvedByName: 'Amer M.',
    reasonId: 100,
    reasonCode: 'complaint',
    reasonNameEn: 'Complaint compensation',
    reasonNameAr: 'تعويض عن شكوى',
    recipient: CustomerRecipient(name: 'Salma', phone: '01001234567'),
    value: Money(11400),
  );

  ReceiptDocument slip(ReceiptData data, AppStrings strings) =>
      ReceiptDocument.of(
        data,
        strings: strings,
        tenantName: 'Cafe Nile',
        terminalCode: 'T1',
        cashierName: 'Rana A.',
      );

  Iterable<String> texts(ReceiptDocument doc) sync* {
    for (final block in doc.blocks) {
      switch (block) {
        case SlipStamp(:final text):
          yield text;
        case SlipRow(:final label, :final value):
          yield '$label=$value';
        default:
          break;
      }
    }
  }

  group('the slip', () {
    final ticket = TicketEngine.addLine(
      Ticket(id: 'free', orderType: OrderType.takeaway),
      const Product(id: 1, categoryId: 1, nameEn: 'Soft Drink', price: Money(0)),
    ).ticket!.copyWith(freeBill: free);

    test('says it was given away, why, to whom, by whom and what it was worth',
        () {
      const en = EnStrings();
      final lines = texts(slip(ReceiptData.fromTicket(ticket), en)).toList();
      expect(lines, contains(en.freeBillLabel));
      expect(lines, contains('${en.freeBillReasonLabel}=Complaint compensation'));
      expect(
        lines,
        contains('${en.freeBillReceivedByLabel}=Salma · 01001234567'),
      );
      expect(lines, contains('${en.freeBillApprovedByLabel}=Amer M.'));
      expect(
        lines,
        contains('${en.freeBillValueGiven}=${free.value.format(withCurrency: true)}'),
      );
    });

    test('in Arabic, with the reason in Arabic and the figure in Latin digits',
        () {
      const ar = ArStrings();
      final lines = texts(slip(ReceiptData.fromTicket(ticket), ar)).toList();
      expect(lines, contains(ar.freeBillLabel));
      expect(lines, contains('${ar.freeBillReasonLabel}=تعويض عن شكوى'));
      expect(lines, contains('${ar.freeBillValueGiven}=${ar.amountShown('114.00', 'EGP')}'));
    });

    test('a reprint from history carries it too, and a paid sale does not', () {
      final order = OrderRecord(
        id: 5,
        clientTransactionId: 'txn-5',
        invoiceNumber: 'T1-0005',
        status: OrderStatus.paid,
        orderType: OrderType.takeaway,
        occurredAt: DateTime(2026, 12, 14, 13),
        subtotal: const Money(10000),
        discount: const Money(10000),
        service: Money.zero,
        vat: Money.zero,
        total: Money.zero,
      );
      final given = ReceiptData.fromOrder(
        OrderRecordDetail(
          order: order,
          lines: const [],
          payments: const [],
          discounts: const [],
          freeBill: free,
        ),
      );
      expect(given.freeBill, same(free));
      expect(
        texts(slip(given, const EnStrings())),
        contains(const EnStrings().freeBillLabel),
      );
      // Numbered by the platform afterwards: still the same slip.
      expect(given.numbered('P-1').freeBill, same(free));

      final paid = ReceiptData.fromOrder(
        OrderRecordDetail(
          order: order,
          lines: const [],
          payments: const [],
          discounts: const [],
        ),
      );
      expect(
        texts(slip(paid, const EnStrings())),
        isNot(contains(const EnStrings().freeBillLabel)),
      );
    });
  });

  group('the Z report', () {
    final shift = PosShift(
      id: 7,
      openedAt: DateTime(2026, 12, 14, 9),
      openingFloat: const Money(20000),
      openedByName: 'Amer M.',
      openedById: 1,
    );

    Future<void> pump(WidgetTester tester, ShiftSummary summary) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPosTheme(),
          home: Scaffold(
            body: SingleChildScrollView(child: ZReportView(summary: summary)),
          ),
        ),
      );
    }

    testWidgets('counts the free bills and what they were worth', (
      tester,
    ) async {
      await pump(
        tester,
        ShiftSummary(
          shift: shift,
          saleCount: 5,
          gross: const Money(30000),
          tenders: const [],
          freeBillCount: 2,
          freeBillValue: const Money(22800),
        ),
      );

      final row = find.byKey(const Key('z-free-bills'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.text(const EnStrings().zFreeBills(2)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('228.00')),
        findsOneWidget,
      );
    });

    testWidgets('says nothing about free bills on a shift that gave none', (
      tester,
    ) async {
      await pump(
        tester,
        ShiftSummary(
          shift: shift,
          saleCount: 5,
          gross: const Money(30000),
          tenders: const [],
        ),
      );
      expect(find.byKey(const Key('z-free-bills')), findsNothing);
    });
  });

  testWidgets('history shows the free bill under the sale', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final order = OrderRecord(
      id: 5,
      clientTransactionId: 'txn-5',
      invoiceNumber: 'T1-0005',
      status: OrderStatus.paid,
      orderType: OrderType.takeaway,
      occurredAt: DateTime(2026, 12, 14, 13),
      subtotal: const Money(10000),
      discount: const Money(10000),
      service: Money.zero,
      vat: Money.zero,
      total: Money.zero,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakeRepositoryOverrides(),
          orderDetailProvider(5).overrideWith(
            (ref) async => OrderRecordDetail(
              order: order,
              lines: const [],
              payments: const [],
              discounts: const [],
              freeBill: free,
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildPosTheme(),
          home: const Scaffold(
            body: SizedBox(width: 420, child: OrderDetailPane(orderId: 5)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('order-detail-free-bill'));
    expect(card, findsOneWidget);
    for (final text in [
      'Complaint compensation',
      'Salma · 01001234567',
      'Amer M.',
    ]) {
      expect(find.descendant(of: card, matching: find.text(text)), findsOneWidget);
    }
    expect(
      find.descendant(of: card, matching: find.textContaining('114.00')),
      findsOneWidget,
    );
  });
}
