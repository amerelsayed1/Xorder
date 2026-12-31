// F, waiter app. GREEN MEANS THE BEHAVIOUR DESCRIBED IS REPRODUCED.
// Run: copy to apps/xorder_pos_waiter/test/zz_repro_f_waiter_test.dart,
// `flutter test test/zz_repro_f_waiter_test.dart`, delete the copy.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/app.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/state.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

import 'support/layout_harness.dart';

const _egp = WaiterCurrency('EGP', 2);
const _tea = WaiterName('Tea', 'شاي');

/// A till that keeps one check with a version, like the real one.
class _Till {
  List<WaiterLine> lines = [];
  int version = 1;
  int menuReads = 0, checkReads = 0, floorReads = 0;
  final ops = <WaiterOp>[];
  Completer<void>? hold;
  bool loseAnswer = false;
  Completer<void>? signOutHold;

  WaiterCheck get check => WaiterCheck(
    tableId: 2, tableLabel: 'T2', currency: _egp, version: version, lines: List.of(lines),
    subtotalMinor: 0, discountMinor: 0, serviceMinor: 0, taxMinor: 0, totalMinor: 0,
    roundsSent: 0, guests: 2,
  );

  void addTea([int n = 1]) {
    final had = lines.isEmpty ? 0 : lines.single.quantity;
    lines = [WaiterLine(key: 'a', name: _tea, quantity: had + n, totalMinor: 0, stage: WaiterLineStage.draft, productId: 11)];
    version++;
  }
}

class _Client extends LayoutClient {
  _Client(this.t) : super(LayoutTill(), null);
  final _Till t;
  @override
  Future<WaiterMenu> menu() async {
    t.menuReads++;
    return const WaiterMenu(currency: _egp, categories: [WaiterCategory(id: 1, name: _tea)],
        products: [WaiterProduct(id: 11, categoryId: 1, name: _tea, priceMinor: 3000)], groups: []);
  }
  @override
  Future<WaiterFloor> floor() async {
    t.floorReads++;
    return const WaiterFloor(currency: _egp, tables: [WaiterTable(id: 2, label: 'T2', seats: 4)]);
  }
  @override
  Future<WaiterCheck> check(int tableId) async {
    t.checkReads++;
    return t.check;
  }
  @override
  Future<WaiterCheck> apply({required int tableId, required int? version, required List<WaiterOp> ops}) async {
    if (version != t.version) throw WaiterCheckChanged(t.check);
    t.ops.addAll(ops);
    await t.hold?.future;
    for (final op in ops) {
      if (op is WaiterAdd) t.addTea(op.quantity);
    }
    if (t.loseAnswer) {
      t.loseAnswer = false;
      throw const WaiterLinkUnreachable();
    }
    return t.check;
  }
  @override
  Future<void> signOut() async => t.signOutHold?.future;
}

Future<void> _open(WidgetTester tester, _Till till, {bool table = true}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      waiterModeProvider.overrideWithValue(WaiterMode.offline),
      connectionStoreProvider.overrideWithValue(LayoutConnection(
          saved: const SavedConnection(target: '1.2.3.4:8787', username: 'mona', serverName: 'Till'))),
      clientFactoryProvider.overrideWithValue((_, _, _, _) => _Client(till)),
    ],
    child: const WaiterApplication(),
  ));
  await tester.pumpAndSettle();
  ProviderScope.containerOf(tester.element(find.byType(WaiterApplication))).read(waiterAppProvider.notifier).toggleLanguage();
  await tester.pumpAndSettle();
  await signInLayout(tester);
  if (table) await tapInView(tester, find.byKey(const Key('table-2')));
}

void main() {
  testWidgets('F-1 an edit saved while another change is in flight is lost, and nothing says so', (tester) async {
    final till = _Till()..addTea();
    await _open(tester, till);
    till.hold = Completer<void>();
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pump(const Duration(milliseconds: 50));
    // The sheet can be opened and saved while the add is still out.
    await tester.tap(find.text('1×').last);
    for (var i = 0; i < 10; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'NO NUTS');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-line')));
    for (var i = 0; i < 10; i++) { await tester.pump(const Duration(milliseconds: 100)); }
    till.hold!.complete();
    await tester.pumpAndSettle();
    expect(till.ops.whereType<WaiterSetNote>(), isEmpty, reason: 'the note never left the phone');
    expect(find.byType(SnackBar), findsNothing, reason: 'and the waiter was not told');
  });

  testWidgets('F-2 the till saved the tap but its answer was lost: a second tap says redo, though the item is on', (tester) async {
    final till = _Till()..addTea();
    await _open(tester, till);
    till.loseAnswer = true;
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(till.lines.single.quantity, 2, reason: 'the till has the second tea');
    expect(find.text('1×'), findsWidgets, reason: 'the phone still shows one');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(find.textContaining('another device'), findsOneWidget, reason: 'it was this phone');
    expect(till.lines.single.quantity, 2, reason: 'refused, never doubled by itself');
  });

  testWidgets('F-3 an open table is never re-read, and the menu is read once per sign-in', (tester) async {
    final till = _Till()..addTea();
    await _open(tester, till);
    final checks = till.checkReads, floors = till.floorReads;
    till.addTea(5); // another waiter
    await tester.pump(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    expect(till.checkReads, checks);
    expect(find.text('6×'), findsNothing);
    debugPrint('floor reads while a table is open for 5 min: ${till.floorReads - floors}');
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('6×'), findsWidgets, reason: 'the refresh button does read it');
    expect(till.menuReads, 1, reason: 'not the menu');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tapInView(tester, find.byKey(const Key('table-2')));
    expect(till.menuReads, 1);
  });

  testWidgets('F-4 sign-out waits for the till with the floor still up', (tester) async {
    final till = _Till()..signOutHold = Completer<void>();
    await _open(tester, till, table: false);
    final container = ProviderScope.containerOf(tester.element(find.byType(WaiterApplication)));
    unawaited(container.read(waiterAppProvider.notifier).signOut());
    await tester.pump(const Duration(seconds: 8));
    expect(container.read(waiterAppProvider).phase, WaiterPhase.signedIn);
    till.signOutHold!.complete();
    await tester.pumpAndSettle();
    expect(container.read(waiterAppProvider).phase, WaiterPhase.signedOut);
  });
}
