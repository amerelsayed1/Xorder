import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/payment/payment_screen.dart';
import 'package:shared_module/features/sale/sale_screen.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// The branch's tables, with the real stores' rule: a save names the version
/// it replaces.
class _Tables implements ParkedStore {
  Ticket? on;
  int version = 1;
  bool down = false;
  Completer<void>? slow;

  void changedElsewhere(Ticket? ticket) {
    on = ticket;
    version++;
  }

  @override
  Future<ParkedFloor> load(Catalog c) => refresh(c);
  @override
  Future<ParkedFloor> refresh(Catalog c) async => ParkedFloor(
    onTables: {if (on != null) 12: on!},
    versions: {if (on != null) 12: version},
  );
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async {
    await slow?.future;
    if (down) throw StateError('down');
    if (on != null && expectedVersion != version) throw const ParkedTicketChanged(12);
    on = t;
    return ++version;
  }

  @override
  Future<void> remove({int? tableId, required String transactionId, int? expectedVersion}) async {
    on = null;
  }
}

/// A payment that does not get through, though its items did.
class _Dropped extends FakeOrdersRepository {
  _Dropped(this.tables);
  final _Tables tables;
  bool drop = true;
  Object failure = StateError('no answer');
  bool lands = true;
  final versions = <int?>[];

  @override
  Future<SubmitOrderResult> submit(Ticket ticket, {PosStaff? servedBy, int? parkedVersion}) {
    versions.add(parkedVersion);
    if (!drop) return super.submit(ticket, servedBy: servedBy, parkedVersion: parkedVersion);
    if (!lands) throw failure;
    tables.changedElsewhere(ticket.copyWith(tenders: const [], lines: [
      for (final l in ticket.lines) l.copyWith(stage: LineStage.sent, roundNumber: 1),
    ]));
    throw failure;
  }
}

/// XORD-180 on screen: the open bill follows its table, and never lets an old
/// amount be paid.
void main() {
  late WidgetRef ref;
  late _Tables tables;
  late Product drink;
  late Product other;
  late FakeOrdersRepository orders;
  var closed = 0;

  Ticket table(List<(Product, int)> items) => Ticket(
    id: 'visit', orderType: OrderType.dineIn, tableId: 12, tableLabel: 'T12', guestCount: 2,
    lines: [
      for (final (i, (product, quantity)) in items.indexed)
        TicketLine(id: 'l$i', product: product, quantity: quantity),
    ],
  );

  Future<void> open(
    WidgetTester tester, {
    String locale = 'en',
    Size size = const Size(1440, 900),
    FakeOrdersRepository Function(_Tables)? repository,
  }) async {
    closed = 0;
    tables = _Tables();
    orders = repository?.call(tables) ?? FakeOrdersRepository();
    final products = (await tester.runAsync(FakeCatalogRepository().load))!.products
        .where((p) => p.modifierGroupIds.isEmpty && p.isAvailable).toList();
    drink = products[0];
    other = products[1];
    tables.on = table([(drink, 1)]);
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakeRepositoryOverrides(),
          ordersRepositoryProvider.overrideWithValue(orders),
          parkedStoreProvider.overrideWithValue(tables),
        ],
        child: MaterialApp(
          theme: buildPosTheme(),
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(builder: (context, r, _) {
            ref = r;
            return SaleScreen(onLock: () {}, onTables: () => closed++, onOrders: () {});
          }),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ref.read(signedInStaffProvider.notifier).signIn(const PosStaff(
      id: 2, name: 'Rana A.', username: 'rana', role: FakeSessionRepository.cashier,
    ));
    await ref.read(openTicketsProvider.notifier).refresh();
    ref.read(ticketProvider.notifier).adopt(ref.read(openTicketsProvider.notifier).at(12)!);
    await tester.pumpAndSettle();
  }

  Future<void> read(WidgetTester tester) async {
    await ref.read(openTicketsProvider.notifier).refresh();
    await tester.pumpAndSettle();
  }

  int count() => ref.read(ticketProvider).lines.fold(0, (n, l) => n + l.quantity);

  /// Let the floor's timer and any toast go before the test ends.
  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  }

  for (final locale in ['en', 'ar']) {
    for (final size in const [Size(1440, 900), Size(1280, 800)]) {
      testWidgets('$locale ${size.width.toInt()}: an untouched bill follows and '
          'says what changed; an edited one waits for Update', (tester) async {
        await open(tester, locale: locale, size: size);
        final strings = locale == 'ar' ? const ArStrings() : const EnStrings();
        tables.changedElsewhere(table([(drink, 1), (other, 2)]));
        await read(tester);
        expect(count(), 3);
        expect(
          find.text(strings.billUpdatedElsewhere('T12', '+2 ${other.displayName(locale)}')),
          findsOneWidget,
        );

        ref.read(ticketProvider.notifier).addProduct(other);
        tables.changedElsewhere(table([(drink, 4), (other, 2)]));
        await read(tester);
        expect(count(), 4, reason: 'not replaced under the cashier');
        expect(find.byKey(const Key('bill-out-of-date')), findsOneWidget);
        expect(find.text(strings.billOutOfDate('T12')), findsOneWidget);

        await tester.tap(find.byKey(const Key('bill-update')));
        await tester.pumpAndSettle();
        expect(count(), 7, reason: 'the table\'s 6 and the 1 added here');
        expect(find.byKey(const Key('bill-out-of-date')), findsNothing);
        expect(
          await ref.read(openTicketsProvider.notifier).park(ref.read(ticketProvider)),
          ParkOutcome.parked,
        );
        expect(tester.takeException(), isNull);
        await leave(tester);
      });
    }
  }

  testWidgets('with payment open the amount stays, nothing is taken, and the '
      'bill is current when it closes', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    final due = ref.read(ticketProvider).totals.total;

    tables.changedElsewhere(table([(drink, 1), (other, 2)]));
    await read(tester);
    expect(find.text(const EnStrings().paymentBillOutOfDate('T12')), findsOneWidget);
    expect(ref.read(ticketProvider).totals.total, due);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(orders.submitted, isEmpty);
    expect(ref.read(ticketProvider).tenders, isEmpty);

    await tester.tap(find.text(const EnStrings().backToTicket));
    await tester.pumpAndSettle();
    expect(count(), 3);
    await leave(tester);
  });

  testWidgets('a payment that dropped is tried again: this till\'s own items '
      'are not another device\'s change', (tester) async {
    await open(tester, repository: _Dropped.new);
    ref.read(ticketProvider.notifier).addProduct(other);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await read(tester);
    expect(find.text(const EnStrings().paymentBillOutOfDate('T12')), findsNothing);

    (orders as _Dropped).drop = false;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(orders.submitted.single.lines, hasLength(2));
    expect((orders as _Dropped).versions.last, 2, reason: 'the table\'s version now');
    await leave(tester);
  });

  // What a refusal says about the cashier's own new item, when a waiter adds
  // the same kind of item before "Update bill" is pressed.
  for (final (name, failure, lands, items) in <(String, Object, bool, int)>[
    ('an order waits on the dashboard', const TableHasPendingOrders(12, 1), true, 2),
    ('the table changed after the items landed',
        const CheckChangedElsewhere(12, itemsSaved: true), true, 2),
    ('the table changed before they did', const CheckChangedElsewhere(12), false, 1),
  ]) {
    testWidgets('$name: Update bill counts every item once', (tester) async {
      await open(tester, repository: (t) => _Dropped(t)
        ..failure = failure
        ..lands = lands);
      ref.read(ticketProvider.notifier).addProduct(other);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      tables.changedElsewhere(tables.on!.copyWith(lines: [
        ...tables.on!.lines,
        TicketLine(id: 'w', product: other, quantity: 1, stage: LineStage.sent, roundNumber: 2),
      ]));
      await read(tester);
      await tester.tap(find.text(const EnStrings().backToTicket));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bill-update')));
      await tester.pumpAndSettle();
      expect(tables.on!.lines, hasLength(items + 1));
      expect(count(), 3, reason: 'the first item, the cashier\'s and the waiter\'s');
      await leave(tester);
    });
  }

  testWidgets('a bill closed on another device says so and can be cleared',
      (tester) async {
    await open(tester);
    tables.changedElsewhere(null);
    await read(tester);
    expect(find.text(const EnStrings().billClosedElsewhere('T12')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bill-update')));
    await tester.pumpAndSettle();
    expect(ref.read(ticketProvider).isEmpty, isTrue);
    expect(closed, 1);
    expect(find.byKey(const Key('bill-out-of-date')), findsNothing);
    await leave(tester);
  });

  testWidgets('a round is said to be sent only once it is saved', (tester) async {
    await open(tester);
    tables.changedElsewhere(table([(drink, 1), (other, 2)]));
    // F4 before this till has read the change.
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pump();
    await tester.pump();
    expect(find.text(const EnStrings().roundSentToKitchen), findsNothing);
    await tester.pumpAndSettle();
    expect(ref.read(ticketProvider).lines.every((l) => l.stage == LineStage.draft), isTrue);
    expect(count(), 3, reason: 'and it caught up');

    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();
    expect(tables.on!.lines.every((l) => l.stage == LineStage.sent), isTrue);
    await leave(tester);
  });

  testWidgets('a round refused while another item was tapped in goes back to '
      'unsent, and the item stays', (tester) async {
    await open(tester);
    tables
      ..slow = Completer<void>()
      ..down = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pump();
    ref.read(ticketProvider.notifier).addProduct(other);
    tables.slow!.complete();
    await tester.pumpAndSettle();
    expect(ref.read(ticketProvider).lines.every((l) => l.stage == LineStage.draft), isTrue);
    expect(count(), 2);
    await leave(tester);
  });
}
