import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/app.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/screens/widgets.dart';
import 'package:xorder_pos_waiter/state.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

/// The handheld on a fake till whose names are long and mixed Arabic and
/// English, for the layout suite: what a real branch types, not "T1" and "Tea".

const longStaff = 'Abdelrahman عبد الرحمن Mahmoud El-Sayed';
const longArea = 'التراس الخارجي Outdoor Terrace – Nile View';
const longLabel = 'طاولة VIP 12';
const longServer = 'الكاشير الرئيسي Main till – فرع المعادي Maadi Corniche Branch';
const longProduct = WaiterName(
  'Grilled chicken with rice, vegetables and garlic sauce',
  'فراخ مشوية مع أرز وخضار وصوص الثوم Garlic Sauce',
);

const _egp = WaiterCurrency('EGP', 2);

class LayoutTill {
  bool onShift = true;
  bool grouped = true;
  bool asksCertificate = false;
  bool unreachable = false;

  WaiterMenu get menu => const WaiterMenu(
    currency: _egp,
    categories: [
      WaiterCategory(id: 1, name: WaiterName('Hot drinks & specialty coffee', 'المشروبات الساخنة والقهوة المختصة')),
      WaiterCategory(id: 2, name: WaiterName('Mains', 'رئيسي')),
    ],
    products: [
      WaiterProduct(id: 10, categoryId: 2, name: longProduct, priceMinor: 1234550, groupIds: [5, 6]),
      WaiterProduct(id: 11, categoryId: 1, name: WaiterName('Tea', 'شاي'), priceMinor: 3000),
      WaiterProduct(id: 12, categoryId: 1, name: longProduct, priceMinor: 3000, available: false),
    ],
    groups: [
      WaiterModifierGroup(
        id: 5,
        name: WaiterName('Choose your size and preparation', 'اختر الحجم وطريقة التحضير المناسبة'),
        minSelect: 1,
        modifiers: [
          WaiterModifier(id: 50, name: longProduct, deltaMinor: 150000),
          WaiterModifier(id: 51, name: WaiterName('Regular', 'عادي'), deltaMinor: 0),
        ],
      ),
      WaiterModifierGroup(
        id: 6,
        name: WaiterName('Extras', 'إضافات'),
        minSelect: 0,
        maxSelect: 3,
        modifiers: [WaiterModifier(id: 60, name: WaiterName('Cheese', 'جبنة'), deltaMinor: 1500)],
      ),
    ],
  );

  WaiterFloor get floor => WaiterFloor(currency: _egp, tables: [
    WaiterTable(id: 1, label: longLabel, area: longArea, state: WaiterTableState.billAsked,
        totalMinor: 123456750, items: 24, guests: 12, roundsToCheck: 1),
    WaiterTable(id: 2, label: 'T2', area: grouped ? null : longArea, seats: 4),
    WaiterTable(id: 3, label: 'T3', area: longArea, state: WaiterTableState.open, totalMinor: 4500, items: 1, guests: 2),
  ]);

  WaiterCheck check(int tableId) => tableId != 1
      ? WaiterCheck.empty(tableId: tableId, tableLabel: 'T$tableId', currency: _egp)
      : const WaiterCheck(
          tableId: 1,
          tableLabel: longLabel,
          currency: _egp,
          version: 3,
          lines: [
            WaiterLine(key: 'a', name: WaiterName('Tea', 'شاي'), quantity: 1, totalMinor: 3000, stage: WaiterLineStage.sent, round: 1),
            WaiterLine(key: 'b', name: longProduct, quantity: 1, totalMinor: 0, stage: WaiterLineStage.voided, round: 1),
            WaiterLine(key: 'd', name: longProduct, quantity: 12, totalMinor: 123456750, productId: 10,
                modifiers: [longProduct, WaiterName('Cheese', 'جبنة')], note: 'بدون بصل no onions please'),
          ],
          subtotalMinor: 108000000,
          discountMinor: 100000,
          serviceMinor: 100000,
          taxMinor: 15456750,
          totalMinor: 123456750,
          roundsSent: 1,
          guests: 12,
          roundsToCheck: [WaiterRoundToCheck(round: 1, reasons: ['off_network', 'no_phone'])],
        );
}

class LayoutConnection implements ConnectionStore {
  LayoutConnection({this.saved});
  SavedConnection? saved;
  @override
  Future<SavedConnection?> load() async => saved;
  @override
  Future<void> save(SavedConnection connection) async => saved = connection;
  @override
  Future<void> clear() async => saved = null;
}

class LayoutClient implements WaiterClient {
  LayoutClient(this.till, this.pin);
  final LayoutTill till;
  final String? pin;

  @override
  String? deviceToken = 't';

  void _reach() {
    if (till.unreachable) throw const WaiterLinkUnreachable();
  }

  @override
  Future<String> hello() async => longServer;
  @override
  Future<WaiterSession> signIn({required String username, required String pin, required String deviceName}) async {
    _reach();
    if (till.asksCertificate && this.pin == null) {
      throw WaiterLinkUntrustedCertificate(
        WaiterCertificate(sha256: 'ab12' * 16, notAfter: DateTime.utc(2029, 2, 11)),
        pinned: false,
      );
    }
    return WaiterSession(
      token: 's',
      staff: const WaiterStaff(id: 1, name: longStaff, capabilities: {'pos.operate'}),
      shift: till.onShift
          ? WaiterShift(id: 1, startedAt: DateTime.now().subtract(const Duration(hours: 11, minutes: 5)))
          : null,
    );
  }

  @override
  Future<void> signOut() async {}
  @override
  Future<WaiterMenu> menu() async => till.menu;
  @override
  Future<WaiterFloor> floor() async {
    _reach();
    return till.floor;
  }

  @override
  Future<WaiterCheck> check(int tableId) async {
    _reach();
    return till.check(tableId);
  }

  @override
  Future<WaiterCheck> apply({required int tableId, required int? version, required List<WaiterOp> ops}) async {
    _reach();
    return till.check(tableId);
  }

  @override
  Future<WaiterCheck> checkRound({required int tableId, required int round}) async => till.check(tableId);
  @override
  Future<WaiterShift?> shift() async => null;
  @override
  Future<WaiterShift> startShift() async => WaiterShift(id: 1, startedAt: DateTime.now());
  @override
  Future<WaiterShift> finishShift() async => throw const WaiterLinkFailure(WaiterError.noOpenShift, 409);
  @override
  void close() {}
}

/// The app's own faces. The test default draws every glyph as a square as wide
/// as it is tall, which overflows what fits on a phone and hides what does not.
Future<void> loadWaiterFonts() async {
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': ['IBMPlexSansArabic-Regular', 'IBMPlexSansArabic-Medium', 'IBMPlexSansArabic-SemiBold', 'IBMPlexSansArabic-Bold'],
    'IBM Plex Mono': ['IBMPlexMono-Regular', 'IBMPlexMono-Medium', 'IBMPlexMono-SemiBold'],
  };
  for (final entry in families.entries) {
    final loader = FontLoader(entry.key);
    for (final name in entry.value) {
      loader.addFont(File('assets/fonts/$name.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await loader.load();
  }
}

class LayoutCase {
  const LayoutCase(this.size, {required this.arabic, this.scale = 1});
  final Size size;
  final bool arabic;
  final double scale;

  bool get tablet => size.width >= 700;

  @override
  String toString() => '${size.width.toInt()}x${size.height.toInt()} ${arabic ? 'ar' : 'en'} text ×$scale';
}

/// Phones (the smallest still sold, common, large), a phone on its side,
/// tablets both ways; both languages; text at 100% and at the 130% the design
/// promises (docs/pos/21, §6).
final layoutCases = [
  for (final size in const [Size(320, 568), Size(360, 640), Size(390, 844), Size(844, 390), Size(768, 1024), Size(1280, 800)])
    for (final arabic in const [true, false])
      for (final scale in const [1.0, 1.3]) LayoutCase(size, arabic: arabic, scale: scale),
];

Future<void> bootLayout(
  WidgetTester tester,
  LayoutCase c,
  LayoutTill till, {
  WaiterMode mode = WaiterMode.offline,
  bool remembered = true,
}) async {
  tester.view.physicalSize = c.size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = c.scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      waiterModeProvider.overrideWithValue(mode),
      connectionStoreProvider.overrideWithValue(LayoutConnection(
        saved: remembered
            ? const SavedConnection(target: '192.168.100.120:8787', username: 'mona', deviceToken: 't', serverName: longServer)
            : null,
      )),
      clientFactoryProvider.overrideWithValue((mode, target, token, pin) => LayoutClient(till, pin)),
    ],
    child: const WaiterApplication(),
  ));
  await tester.pumpAndSettle();
  if (!c.arabic) {
    ProviderScope.containerOf(tester.element(find.byType(WaiterApplication))).read(waiterAppProvider.notifier).toggleLanguage();
    await tester.pumpAndSettle();
  }
}

Future<void> tapInView(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> signInLayout(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('pin')));
  await tester.enterText(find.byKey(const Key('pin')), '1111');
  await tapInView(tester, find.byKey(const Key('sign-in')));
}

/// Every screen, sheet and dialog in turn; [look] is called with the name of
/// each once it has settled.
Future<void> walkScreens(WidgetTester tester, LayoutCase c, Future<void> Function(String screen) look) async {
  var till = LayoutTill()..onShift = false;
  await bootLayout(tester, c, till, mode: WaiterMode.cloud, remembered: false);
  await tapInView(tester, find.byKey(const Key('sign-in')));
  await look('sign-in cloud, empty, with error');

  till = LayoutTill()
    ..onShift = false
    ..asksCertificate = true;
  await bootLayout(tester, c, till);
  await look('sign-in offline, remembered');
  await signInLayout(tester);
  await look('certificate');
  await tapInView(tester, find.byKey(const Key('certificate-match')));
  await look('shift start');

  till = LayoutTill()..grouped = false;
  await bootLayout(tester, c, till);
  await signInLayout(tester);
  await look('floor, one area');

  till = LayoutTill();
  await bootLayout(tester, c, till);
  await signInLayout(tester);
  await look('floor, grouped');
  await tapInView(tester, find.byKey(const Key('shift-finish')));
  await look('finish shift');
  await tester.tapAt(const Offset(2, 2));
  await tester.pumpAndSettle();

  await tapInView(tester, find.byKey(const Key('table-1')));
  await look('check: menu');
  tester.view.viewInsets = FakeViewPadding(bottom: c.size.height * 0.45);
  await tester.pumpAndSettle();
  await look('check: menu, keyboard up');
  tester.view.resetViewInsets();
  await tester.pumpAndSettle();
  await tapInView(tester, find.byKey(const Key('product-10')));
  await look('item sheet');
  await tapInView(tester, find.byKey(const Key('option-50')));
  await tapInView(tester, find.byKey(const Key('add-item')));
  if (!c.tablet) {
    await tapInView(tester, find.byKey(const Key('check-tab')));
  }
  await look('check: lines');
  await tapInView(tester, find.text('12×').last);
  await look('line sheet');
  tester.view.viewInsets = FakeViewPadding(bottom: c.size.height * 0.45);
  await tester.pumpAndSettle();
  await look('line sheet, keyboard up');
  tester.view.resetViewInsets();
  await tester.pumpAndSettle();
  // A note that did not get through (XORD-161), then the sheet again.
  till.unreachable = true;
  await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'حساسية مكسرات NO NUTS at all, please');
  await tapInView(tester, find.byKey(const Key('save-line')));
  await look('not saved');
  till.unreachable = false;
  await tapInView(tester, find.byKey(const Key('not-saved-ok')));
  await tapInView(tester, find.text('12×').last);
  await tester.tapAt(const Offset(2, 2));
  await tester.pumpAndSettle();
  await tapInView(tester, find.byIcon(Icons.people_outline));
  await look('guests');
  await tester.tapAt(const Offset(2, 2));
  await tester.pumpAndSettle();

  // Back to the floor, a free table, then the till out of reach.
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  await tapInView(tester, find.byKey(const Key('table-2')));
  if (!c.tablet) {
    await tapInView(tester, find.byKey(const Key('check-tab')));
  }
  await look('check: empty');
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
  till.unreachable = true;
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
  // The note stands above the grid, which may have been left scrolled.
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
  await tester.pumpAndSettle();
  expect(find.byType(ErrorNote), findsOneWidget);
  await look('floor, till out of reach');
}
