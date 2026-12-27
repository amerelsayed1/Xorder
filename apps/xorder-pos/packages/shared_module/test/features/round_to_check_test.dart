import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/floor_overlay.dart';
import 'package:shared_module/features/floor/floor_screen.dart';
import 'package:shared_module/features/sale/widgets/cart_panel.dart';

/// POS-BE-038 (dine-in-order-review-flag): a diner round flagged "needs a
/// check" shows on the table tile and in the cart, in English and Arabic,
/// and the cart's "Checked" names the round it clears.
void main() {
  setUp(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.physicalSize = const Size(1440, 1200);
    view.devicePixelRatio = 1.0;
  });

  tearDown(() {
    final view = TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetPhysicalSize();
    view.resetDevicePixelRatio();
  });

  final line = TicketLine(
    product: const Product(id: 1, categoryId: 11, nameEn: 'Coffee', price: Money(1000)),
    quantity: 1,
  );

  Ticket seated({List<RoundToCheck> toCheck = const [], String id = 'txn-1'}) => Ticket(
    id: id,
    orderType: OrderType.dineIn,
    tableId: 5,
    tableLabel: '10',
    taxConfig: const TaxConfig(serviceBp: 0, vatBp: 0),
    lines: [line],
    roundsToCheck: toCheck,
  );

  Future<void> host(WidgetTester tester, String locale, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        theme: buildPosTheme(PosPalette.light),
        localizationsDelegates: const [
          AppLocalizations(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget cart(Ticket t, {ValueChanged<int>? onChecked}) => CartPanel(
    ticket: t,
    cashierName: 'Nour',
    online: true,
    onQuantityChanged: (_, _) {},
    onHold: () {},
    onVoid: () {},
    onCharge: () {},
    onRoundChecked: onChecked,
  );

  const flagged = RoundToCheck(round: 2, reasons: ['off_network', 'new_customer']);

  testWidgets('the cart shows a flagged round, its reasons, and Checked clears that round', (tester) async {
    int? cleared;
    await host(tester, 'en', cart(seated(toCheck: [flagged]), onChecked: (r) => cleared = r));

    expect(find.text('Needs a check · Round 2'), findsOneWidget);
    expect(find.text('Not on the restaurant Wi-Fi'), findsOneWidget);
    expect(find.text('First visit with this phone number'), findsOneWidget);

    await tester.tap(find.byKey(const Key('cart-round-checked-2')));
    expect(cleared, 2);
  });

  testWidgets('in Arabic the same banner reads in Arabic', (tester) async {
    await host(tester, 'ar', cart(seated(toCheck: [flagged]), onChecked: (_) {}));

    expect(find.text('يحتاج إلى تحقق · الجولة 2'), findsOneWidget);
    expect(find.text('ليس على شبكة Wi-Fi المطعم'), findsOneWidget);
    expect(find.text('تم التحقق'), findsOneWidget);
  });

  testWidgets('without a clearer the flag shows but no button is drawn', (tester) async {
    await host(tester, 'en', cart(seated(toCheck: [flagged])));

    expect(find.byKey(const Key('cart-round-to-check-2')), findsOneWidget);
    expect(find.byKey(const Key('cart-round-checked-2')), findsNothing);
  });

  testWidgets('a ticket with nothing to check draws no banner', (tester) async {
    await host(tester, 'en', cart(seated(), onChecked: (_) {}));

    expect(find.textContaining('Needs a check'), findsNothing);
  });

  testWidgets('the floor tile carries a marker only while a round needs a check', (tester) async {
    const table = DiningTable(id: 5, label: '10', seats: 4);
    final open = overlayOpenTickets([table], {5: seated(toCheck: [flagged])}).single;
    final clear = overlayOpenTickets([table], {5: seated()}).single;

    await host(tester, 'en', SizedBox(width: 220, height: 140, child: TableCard(table: open, now: DateTime(2026))));
    expect(find.byKey(const Key('table-needs-check-5')), findsOneWidget);
    expect(find.text('Check'), findsOneWidget);

    await host(tester, 'ar', SizedBox(width: 220, height: 140, child: TableCard(table: open, now: DateTime(2026))));
    expect(find.text('تحقق'), findsOneWidget);

    await host(tester, 'en', SizedBox(width: 220, height: 140, child: TableCard(table: clear, now: DateTime(2026))));
    expect(find.byKey(const Key('table-needs-check-5')), findsNothing);
  });

  test('an open table follows a flag raised or cleared elsewhere; nothing else changes', () {
    final live = seated(toCheck: [flagged]).copyWith(guestCount: 4);

    final cleared = followRoundsToCheck(live, {5: seated()});
    expect(cleared!.roundsToCheck, isEmpty);
    expect(cleared.lines, live.lines);
    expect(cleared.guestCount, 4, reason: 'only the flag follows');

    final raised = followRoundsToCheck(seated(), {5: seated(toCheck: [flagged])});
    expect(raised!.roundsToCheck.single.round, 2);

    expect(followRoundsToCheck(live, {5: seated(toCheck: [flagged])}), isNull, reason: 'same rounds');
    expect(followRoundsToCheck(live, const {}), isNull, reason: 'the floor no longer holds it');
    expect(
      followRoundsToCheck(live, {5: seated(id: 'someone-else')}),
      isNull,
      reason: 'another ticket on that table',
    );
  });

  test('copyWith keeps the flags, and clearing the table drops them', () {
    final t = seated(toCheck: [flagged]);
    expect(t.copyWith(guestCount: 3).roundsToCheck, [flagged]);
    expect(t.copyWith(clearTable: true).roundsToCheck, isEmpty);
    expect(t.copyWith(roundsToCheck: const []).roundsToCheck, isEmpty);
  });
}
