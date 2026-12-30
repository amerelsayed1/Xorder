import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/labels.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/table_mover.dart';
import 'package:shared_module/features/floor/floor_screen.dart';
import 'package:shared_module/features/licensing/domain/license.dart';
import 'package:shared_module/features/sale/sale_screen.dart';
import 'package:xorder_pos_test_support/fakes.dart';

const _burger = Product(id: 101, categoryId: 1, nameEn: 'Burger', price: Money(9500));

/// One sent bill on T12, kept off the till as a cloud till's is.
class _Tables implements ParkedStore, TableMover {
  int table = 12;
  LineStage stage = LineStage.sent;
  TableMove? refuse;
  bool removed = false;

  Ticket get bill => Ticket(
    id: 'visit', orderType: OrderType.dineIn, tableId: table, tableLabel: 'T$table', guestCount: 3,
    roundsSent: 1,
    lines: [
      TicketLine(id: 'l1', product: _burger, quantity: 1, stage: stage, roundNumber: stage == LineStage.sent ? 1 : null),
    ],
  );

  @override
  Future<ParkedFloor> load(Catalog c) => refresh(c);
  @override
  Future<ParkedFloor> refresh(Catalog c) async =>
      ParkedFloor(onTables: {table: bill}, versions: {table: 1});
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async => 1;
  @override
  Future<void> remove({int? tableId, required String transactionId, int? expectedVersion}) async =>
      removed = true;
  @override
  Future<int> moveTable(Ticket ticket, int toTableId, {int? expectedVersion}) async {
    if (refuse case final why?) throw TableMoveFailed(why);
    table = toTableId;
    return 1;
  }
}

/// XORD-160 through the real app: the cart's "Change table", for an order
/// the kitchen already has.
void main() {
  late _Tables tables;
  late ProviderContainer till;

  Future<void> onFloor(WidgetTester tester, {String? locale, LineStage stage = LineStage.sent}) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    tables = _Tables()..stage = stage;
    till = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        shiftProvider.overrideWith((ref) async => PosShift(
          id: 3, openedAt: DateTime(2026, 12, 29, 9), openingFloat: const Money(0),
          openedByName: 'Rana A.', openedById: 1,
        )),
        licenceEntitlementProvider.overrideWith((ref) async => const LicenseEntitlement(
          state: LicenseState.valid, canOpenShift: true, canSell: true, canChangeConfiguration: true,
        )),
        parkedStoreProvider.overrideWithValue(tables),
      ],
    );
    addTearDown(till.dispose);
    till.read(setupCompleteProvider.notifier).markComplete();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: till, child: const XorderPosApp()),
    );
    till.read(signedInStaffProvider.notifier).signIn(const PosStaff(
      id: 1, name: 'Rana A.', username: 'rana', role: FakeSessionRepository.cashier,
    ));
    await tester.pumpAndSettle();
    final open = till.read(openTicketsProvider.notifier);
    await open.refresh();
    till.read(ticketProvider.notifier).adopt(open.at(12)!);
    till.read(routerProvider).go(PosRoutes.floor, extra: SaleIntent.moveTable);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> act(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }

  final mac = TargetPlatformVariant.only(TargetPlatform.macOS);

  testWidgets('picking a free table moves the order and goes back to it', (tester) async {
    await onFloor(tester);
    await act(tester, find.text('T1'));

    expect(find.byType(SaleScreen), findsOneWidget);
    final bill = till.read(ticketProvider);
    expect((bill.tableLabel, bill.guestCount, bill.lines.length), ('T1', 3, 1));
    expect(tables.table, 1);
    await close(tester);
  }, variant: mac);

  testWidgets('with no connection it says so, and the order keeps its table', (tester) async {
    await onFloor(tester);
    tables.refuse = TableMove.offline;
    await act(tester, find.text('T1'));

    expect(find.textContaining('still on table T12'), findsOneWidget);
    expect(find.byType(FloorScreen), findsOneWidget);
    expect(till.read(ticketProvider).tableId, 12);
    expect(tables.removed, isFalse);
    await close(tester);
  }, variant: mac);

  testWidgets('"Sell without a table" is refused for an order already sent', (tester) async {
    await onFloor(tester);
    final strings = till.read(stringsProvider);
    await act(tester, find.text(strings.sellWithoutTable));

    expect(find.text(strings.sentOrderNeedsTable('T12')), findsOneWidget);
    final bill = till.read(ticketProvider);
    expect((bill.tableId, bill.orderType), (12, OrderType.dineIn));
    expect(tables.removed, isFalse);
    await close(tester);
  }, variant: mac);

  // XORD-185: the top bar's own switch, which used to take the order off its
  // table here and leave it open there.
  Future<void> tapTakeaway(WidgetTester tester) async {
    till.read(routerProvider).go(PosRoutes.sale);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await act(tester, find.descendant(
      of: find.byKey(const Key('order-type-switch')),
      matching: find.text(OrderType.takeaway.label(till.read(stringsProvider))),
    ));
  }

  for (final language in ['en', 'ar']) {
    testWidgets('the top bar keeps a sent order on its table ($language)', (tester) async {
      await onFloor(tester);
      till.read(localeProvider.notifier).apply(language);
      await tester.pump(const Duration(milliseconds: 500));
      await tapTakeaway(tester);

      expect(find.text(till.read(stringsProvider).sentOrderNeedsTable('T12')), findsOneWidget);
      final bill = till.read(ticketProvider);
      expect((bill.tableId, bill.orderType, bill.lines.length), (12, OrderType.dineIn, 1));
      expect(till.read(openTicketsProvider).held, isEmpty);
      await close(tester);
    }, variant: mac);
  }

  testWidgets('an unsent order still switches', (tester) async {
    await onFloor(tester, stage: LineStage.draft);
    await tapTakeaway(tester);
    final bill = till.read(ticketProvider);
    expect((bill.tableId, bill.orderType), (null, OrderType.takeaway));
    await close(tester);
  }, variant: mac);

  testWidgets('Home opens a sent order as it is, and says why', (tester) async {
    await onFloor(tester);
    till.read(routerProvider).go(PosRoutes.home);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await act(tester, find.text(OrderType.takeaway.label(till.read(stringsProvider))));

    expect(find.byType(SaleScreen), findsOneWidget);
    expect(find.text(till.read(stringsProvider).sentOrderNeedsTable('T12')), findsOneWidget);
    expect(till.read(ticketProvider).tableId, 12);
    await close(tester);
  }, variant: mac);
}
