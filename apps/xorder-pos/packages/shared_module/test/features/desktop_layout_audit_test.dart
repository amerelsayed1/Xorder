import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/business_day.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/order_record.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/cash/presentation/cash_dialogs.dart';
import 'package:shared_module/features/cash/presentation/day_close_dialog.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/receipt/receipt_preview_dialog.dart';
import 'package:shared_module/features/refund/presentation/refund_sheet.dart';
import 'package:shared_module/features/sale/widgets/discount_sheet.dart';
import 'package:shared_module/features/sale/widgets/product_grid.dart';
import 'package:shared_module/features/shift/presentation/shift_dialogs.dart';
import 'package:xorder_pos_test_support/fakes.dart';
import 'package:xorder_pos_test_support/fonts.dart';

/// The till's working screens at the desktop sizes it is sold on, in both
/// languages, inside the real app — with the names a real menu mixes: Arabic
/// with Latin in it, Latin on an Arabic till, and a branch name that is too
/// long. Nothing may overflow.
///
/// With `--dart-define=AUDIT_PICTURES=/some/folder` each screen is drawn to a
/// PNG as well, for a person to look at.
const _folder = String.fromEnvironment('AUDIT_PICTURES');

const _longBranch = 'فرع المعادي الجديد - Maadi Corniche, Street 9 (الدور الأرضي)';

const _cashier = PosStaff(
  id: 2,
  name: 'رنا عبد الرحمن Rana Abdelrahman',
  username: 'rana',
  role: FakeSessionRepository.cashier,
);

final _now = DateTime.now();

class _Menu implements CatalogRepository {
  @override
  Future<Catalog> load({DateTime? since}) async {
    final base = await FakeCatalogRepository().load();
    Product named(Product p, String en, String ar) => Product(
      id: p.id,
      categoryId: p.categoryId,
      nameEn: en,
      nameAr: ar,
      price: p.price,
      sku: p.sku,
      barcode: p.barcode,
    );
    return Catalog(
      categories: base.categories,
      modifierGroups: base.modifierGroups,
      syncedAt: base.syncedAt,
      products: [
        named(
          base.products[0],
          'Mixed Grill Platter (1 kg) with Rice & Salad',
          'مشويات مشكلة 1 كجم مع أرز وسلطة',
        ),
        named(base.products[1], 'كفتة', 'Kofta Plate 330g'),
        named(base.products[2], 'Pepsi 330ml', 'بيبسي 330ml'),
        ...base.products.skip(3),
      ],
    );
  }
}

class _Tables implements TablesRepository {
  @override
  Future<List<DiningTable>> liveFloor() async => [
    const DiningTable(id: 1, label: 'T1', seats: 2, areaName: 'التراس'),
    DiningTable(
      id: 2,
      label: 'VIP 2 - صالة كبار الزوار',
      seats: 12,
      areaName: 'التراس',
      state: TableState.open,
      openLineCount: 11,
      openTotal: const Money(1234550),
      guestCount: 10,
      seatedAt: _now.subtract(const Duration(hours: 1, minutes: 12)),
      lastSentAt: _now.subtract(const Duration(minutes: 40)),
      roundsToCheck: 1,
    ),
    DiningTable(
      id: 3,
      label: 'T3',
      seats: 4,
      areaName: 'Main hall',
      state: TableState.billAsked,
      openLineCount: 3,
      openTotal: const Money(74250),
      guestCount: 4,
      seatedAt: _now.subtract(const Duration(hours: 2, minutes: 5)),
      lastSentAt: _now.subtract(const Duration(minutes: 15)),
    ),
    DiningTable(
      id: 4,
      label: 'طاولة 4',
      seats: 4,
      areaName: 'Main hall',
      state: TableState.open,
      openLineCount: 2,
      openTotal: const Money(43000),
      seatedAt: _now.subtract(const Duration(minutes: 4)),
      lastSentAt: _now.subtract(const Duration(minutes: 3)),
      hasUnsentDraft: true,
    ),
    for (var i = 5; i < 14; i++)
      DiningTable(id: i, label: 'T$i', seats: 4, areaName: 'Main hall'),
  ];
}

OrderRecord _order(int id, {String? table, String? customer}) => OrderRecord(
  id: id,
  clientTransactionId: 'txn-$id',
  invoiceNumber: 'MAIN-2026-00048$id',
  status: OrderStatus.paid,
  orderType: table == null ? OrderType.takeaway : OrderType.dineIn,
  occurredAt: _now.subtract(Duration(minutes: 7 * id)),
  subtotal: const Money(1234550),
  discount: const Money(5000),
  service: const Money(147546),
  vat: const Money(192793),
  total: const Money(1569889),
  paidTotal: const Money(1569889),
  tableLabel: table,
  servedByStaffId: 2,
  servedByName: _cashier.name,
  terminalName: 'Counter 1 - الكاشير الرئيسي',
  customerName: customer,
  customerPhone: customer == null ? null : '+20 100 123 4567',
  dayOrderNumber: id,
);

OrderRecordDetail _detail(OrderRecord order) => OrderRecordDetail(
  order: order,
  lines: const [
    OrderRecordLine(
      id: 10,
      lineKey: 'L1',
      name: 'مشويات مشكلة 1 كجم Mixed Grill مع أرز وسلطة',
      quantity: 3,
      unitPrice: Money(378500),
      lineTotal: Money(1135500),
    ),
    OrderRecordLine(
      id: 11,
      lineKey: 'L2',
      name: 'Pepsi 330ml',
      quantity: 2,
      unitPrice: Money(49525),
      lineTotal: Money(99050),
    ),
  ],
  payments: const [
    OrderRecordPayment(label: 'Cash', amount: Money(1000000), tenderTypeId: 1),
    OrderRecordPayment(label: 'Visa', amount: Money(569889), tenderTypeId: 2),
  ],
  discounts: const [],
);

typedef _Open =
    Future<void> Function(WidgetTester tester, ProviderContainer container);

void main() {
  setUpAll(loadPosFonts);

  const ar = ArStrings();

  const sizes = [Size(1024, 768), Size(1366, 768), Size(1920, 1080)];
  final orders = [
    _order(1, table: 'VIP 2 - صالة كبار الزوار', customer: 'محمد Hassan'),
    _order(2, table: 'T3'),
    _order(3, customer: 'Sara N.'),
  ];

  Future<void> go(
    WidgetTester tester,
    ProviderContainer container,
    String path,
  ) async {
    container.read(routerProvider).go(path);
    await tester.pumpAndSettle();
  }

  Future<void> dialog(
    WidgetTester tester,
    Future<Object?> Function(BuildContext context) open,
  ) async {
    unawaited(open(rootNavigatorKey.currentContext!));
    await tester.pumpAndSettle();
  }

  /// Three lines on a table's ticket.
  Future<void> ring(WidgetTester tester, ProviderContainer container) async {
    await go(tester, container, PosRoutes.sale);
    final catalog = await tester.runAsync(
      () => container.read(catalogProvider.future),
    );
    final ticket = container.read(ticketProvider.notifier)
      ..setOrderType(OrderType.takeaway);
    for (final product in catalog!.products.take(3)) {
      ticket
        ..addProduct(product)
        ..addProduct(product);
    }
    await tester.pumpAndSettle();
  }

  final screens = <String, _Open>{
    'lock': (t, c) => go(t, c, PosRoutes.lock),
    'home': (t, c) => go(t, c, PosRoutes.home),
    'floor': (t, c) => go(t, c, PosRoutes.floor),
    'sale': ring,
    'payment': (t, c) async {
      await ring(t, c);
      await dialog(t, PaymentScreen.show);
    },
    'payment-split': (t, c) async {
      await ring(t, c);
      await dialog(t, PaymentScreen.show);
      for (final digit in ['1', '0', '0']) {
        await t.tap(
          find.descendant(
            of: find.byType(PaymentScreen),
            matching: find.text(digit),
          ).last,
        );
        await t.pump();
      }
      await t.tap(find.byKey(const Key('payment-take')));
      await t.pumpAndSettle();
    },
    'discount': (t, c) async {
      await ring(t, c);
      await dialog(
        t,
        (x) => DiscountSheet.show(x, ticket: c.read(ticketProvider)),
      );
    },
    'orders': (t, c) async {
      await go(t, c, PosRoutes.orders);
      await t.tap(find.textContaining('MAIN-2026-000481').first);
      await t.pumpAndSettle();
    },
    'refund': (t, c) => dialog(
      t,
      (x) => RefundSheet.show(x, detail: _detail(orders[0]), previous: []),
    ),
    'receipt': (t, c) => dialog(
      t,
      (x) =>
          ReceiptPreviewDialog.show(x, detail: _detail(orders[0]), refunds: []),
    ),
    'shift-open': (t, c) =>
        dialog(t, (x) => OpenShiftDialog.show(x, by: _cashier)),
    'shift-close': (t, c) => dialog(
      t,
      (x) => CloseShiftDialog.show(x, shift: c.read(shiftProvider).value!),
    ),
    'cash-out': (t, c) => dialog(
      t,
      (x) => CashMovementDialog.show(x, kind: CashMovementKind.payOut),
    ),
    'day-close': (t, c) => dialog(t, DayCloseDialog.show),
  };

  RenderParagraph paragraph(WidgetTester tester, Finder text) =>
      tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );

  /// What the review of these pictures found wrong once, held here.
  final checks = <String, void Function(WidgetTester tester, bool arabic)>{
    'floor': (t, arabic) {
      final label = find.text('VIP 2 - صالة كبار الزوار');
      final badge = find.byKey(const Key('table-needs-check-2'));
      expect(t.widget<Text>(label).textDirection, TextDirection.ltr);
      expect(
        t.getRect(badge).top,
        greaterThan(t.getRect(label).bottom),
        reason: 'the badge must not take the table name\'s room',
      );
      // An Arabic branch is cut at its own end on an English till too.
      expect(
        t.widget<Text>(find.text(_longBranch)).textDirection,
        TextDirection.rtl,
      );
    },
    'sale': (t, arabic) {
      final prices = find.descendant(
        of: find.byType(ProductTile),
        matching: find.textContaining(arabic ? 'ج.م' : 'EGP'),
      );
      expect(prices, findsWidgets);
      for (var i = 0; i < prices.evaluate().length; i++) {
        expect(paragraph(t, prices.at(i)).didExceedMaxLines, isFalse);
        expect(t.widget<Text>(prices.at(i)).overflow, isNull);
      }
    },
    'payment-split': (t, arabic) {
      double x(String key) => t
          .getCenter(
            find
                .descendant(
                  of: find.byType(PaymentScreen),
                  matching: find.text(key),
                )
                .last,
          )
          .dx;
      expect(x('7'), lessThan(x('8')));
      expect(x('8'), lessThan(x('9')));
      if (arabic) {
        expect(
          find.textContaining('${const Money(10000).shownIn(ar)}\u2069 من '),
          findsOneWidget,
        );
      }
    },
    'orders': (t, arabic) {
      final row = find.byKey(const Key('order-number-2'));
      final table = find.text('T3');
      expect(
        t.getCenter(find.descendant(of: row, matching: find.byType(Text))).dy,
        closeTo(t.getCenter(table).dy, 2),
        reason: 'one row, one line',
      );
      final totals = find.text(
        const Money(1569889).shownIn(arabic ? ar : const EnStrings()),
      );
      expect(totals, findsWidgets);
      for (var i = 0; i < totals.evaluate().length; i++) {
        expect(t.getSize(totals.at(i)).height, lessThan(28));
      }
    },
    'shift-close': (t, arabic) {
      expect(
        find.textContaining('SHIFT #'),
        arabic ? findsNothing : findsWidgets,
      );
      expect(find.textContaining('0003'), findsWidgets);
    },
  };

  for (final MapEntry(key: name, value: open) in screens.entries) {
    for (final size in sizes) {
      for (final language in ['en', 'ar']) {
        final label = '$name-$language-${size.width.toInt()}';
        testWidgets(label, (tester) async {
          tester.view
            ..physicalSize = size
            ..devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);
          final container = ProviderContainer(
            overrides: [
              ...fakeRepositoryOverrides(appMode: DeploymentMode.offline),
              branchDatabaseProvider.overrideWith((ref) async => null),
              catalogRepositoryProvider.overrideWithValue(_Menu()),
              tablesRepositoryProvider.overrideWithValue(_Tables()),
              orderHistoryRepositoryProvider.overrideWithValue(
                FakeOrderHistoryRepository(
                  orders: orders,
                  details: {for (final o in orders) o.id: _detail(o)},
                ),
              ),
              shiftProvider.overrideWith(
                (ref) async => PosShift(
                  id: 3,
                  openedAt: _now.subtract(const Duration(hours: 5)),
                  openingFloat: const Money(50000),
                  openedByName: _cashier.name,
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.read(localeProvider.notifier).apply(language);
          container.read(brightnessProvider.notifier).apply(Brightness.light);
          container
              .read(terminalProfileProvider.notifier)
              .apply(
                const TerminalProfile(
                  branchName: _longBranch,
                  terminalName: 'Counter 1 - الكاشير الرئيسي',
                ),
              );
          container.read(setupCompleteProvider.notifier).markComplete();
          container.read(signedInStaffProvider.notifier).signIn(_cashier);

          const picture = Key('audit-picture');
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const RepaintBoundary(key: picture, child: XorderPosApp()),
            ),
          );
          await tester.pumpAndSettle();
          await open(tester, container);

          if (_folder != '') {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(picture),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              File('$_folder/$label.png')
                ..parent.createSync(recursive: true)
                ..writeAsBytesSync(data!.buffer.asUint8List());
            });
          }
          expect(tester.takeException(), isNull);
          checks[name]?.call(tester, language == 'ar');
          // Every amount in ج.م, the slip's too.
          if (language == 'ar') {
            expect(
              find.textContaining('EGP', findRichText: true),
              findsNothing,
            );
          }

          // Some screens keep a timer of their own; let it run out.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(minutes: 1));
        }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
      }
    }
  }
}
