@Tags(['integration'])
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/postgres/postgres_orders_repository.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/table_mover.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;

/// XORD-044, through the real provider graph: two tills on one branch database.
///
/// Each till is its own [ProviderContainer] with its own floor in memory, both
/// bound to the same PostgreSQL — which is exactly a business with a counter
/// till and a second till by the terrace. Before the fix the second till's
/// floor never changed after boot, and parking on a table it believed free
/// replaced the first till's check on that table.
void main() {
  if (PgFixture.host == null) {
    test('two tills, one floor (skipped — set POS_PG_HOST to run)', () {},
        skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late int businessId;
  late int branchId;
  late DiningTable t3;

  setUp(() async {
    pg = await PgFixture.open('floor_two_tills');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');

    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('floor', 'Floor') "
      'RETURNING id',
    )).first[0]! as int;
    branchId = (await db.query(
      pg.config,
      'INSERT INTO pos_branches (business_id, code, name) '
      "VALUES (@r, 'MAIN', 'Main') RETURNING id",
      parameters: {'r': businessId},
    )).first[0]! as int;
    final tableId = (await db.query(
      pg.config,
      'INSERT INTO pos_dining_tables (business_id, branch_id, label, seats) '
      "VALUES (@r, @b, 'T3', 4) RETURNING id",
      parameters: {'r': businessId, 'b': branchId},
    )).first[0]! as int;
    t3 = DiningTable(id: tableId, label: 'T3', seats: 4);
  });

  tearDown(() => pg.close());

  Future<ProviderContainer> till(String terminalId, {CatalogRepository? menu}) async {
    final container = ProviderContainer(
      overrides: [
        posDatabaseProvider.overrideWithValue(db),
        posDbCredentialsProvider
            .overrideWithValue(InMemoryPosDbCredentials(PgFixture.password)),
        catalogRepositoryProvider.overrideWithValue(menu ?? FakeCatalogRepository()),
      ],
    );
    addTearDown(container.dispose);
    container.read(deploymentProvider.notifier).apply(pg.config);
    container.read(terminalProfileProvider.notifier).apply(TerminalProfile(
          businessId: businessId,
          branchId: branchId,
          branchCode: 'MAIN',
          branchName: 'Main',
          terminalName: 'Till $terminalId',
          terminalId: terminalId,
          provisioned: true,
        ));
    // Build the floor and let its boot hydration finish.
    container.read(openTicketsProvider);
    await container.read(catalogProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    return container;
  }

  Future<Product> anyProduct(ProviderContainer c) async =>
      (await c.read(catalogProvider.future)).products.first;

  /// Seat [table] on [c]'s screen, ring up [count] of a product, and return
  /// the live ticket.
  Future<Ticket> ringUp(ProviderContainer c, DiningTable table, int count) async {
    final tickets = c.read(ticketProvider.notifier);
    tickets.attachTable(table);
    tickets.addProduct(await anyProduct(c), quantity: count);
    return c.read(ticketProvider);
  }

  Future<int> rowsOnT3() async => (await db.query(
        pg.config,
        'SELECT count(*) FROM pos_parked_tickets WHERE table_id = @t',
        parameters: {'t': t3.id},
      )).first[0]! as int;

  test('a till whose floor still shows the table free cannot replace its check',
      () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    final b = await till('7f8c3a52-0000-4000-8000-0000000000b2');

    final first = await ringUp(a, t3, 2);
    expect(await a.read(openTicketsProvider.notifier).park(first),
        ParkOutcome.parked);

    // B booted before A seated T3 and has not refreshed: T3 looks free there.
    expect(b.read(openTicketsProvider.notifier).at(t3.id), isNull);
    final second = await ringUp(b, t3, 1);
    expect(await b.read(openTicketsProvider.notifier).park(second),
        ParkOutcome.changedElsewhere);

    // The stored check is still A's, lines and all.
    expect(await rowsOnT3(), 1);
    final stored = await db.query(
      pg.config,
      'SELECT client_transaction_id::text FROM pos_parked_tickets '
      'WHERE table_id = @t',
      parameters: {'t': t3.id},
    );
    expect(stored.single[0], first.id);

    // And the refusal asked B's floor to catch up.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(b.read(openTicketsProvider.notifier).at(t3.id)?.id, first.id);
  });

  test('a stale copy of the same check cannot overwrite a newer one', () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    final first = await ringUp(a, t3, 1);
    expect(await a.read(openTicketsProvider.notifier).park(first),
        ParkOutcome.parked);

    // B boots now and sees T3 with A's check; both open it.
    final b = await till('7f8c3a52-0000-4000-8000-0000000000b2');
    final onB = b.read(openTicketsProvider.notifier).at(t3.id)!;
    expect(onB.id, first.id);

    // A adds a round and parks: the row moves on.
    a.read(ticketProvider.notifier).adopt(first);
    a.read(ticketProvider.notifier).addProduct(await anyProduct(a));
    expect(
      await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider)),
      ParkOutcome.parked,
    );

    // B, still holding the older copy, adds something and parks.
    b.read(ticketProvider.notifier).adopt(onB);
    b.read(ticketProvider.notifier).addProduct(await anyProduct(b));
    expect(
      await b.read(openTicketsProvider.notifier).park(b.read(ticketProvider)),
      ParkOutcome.changedElsewhere,
    );

    await b.read(openTicketsProvider.notifier).refresh();
    expect(
      b.read(openTicketsProvider.notifier).at(t3.id)!.lines.single.quantity,
      2,
      reason: "A's newer check, not B's stale one",
    );
  });

  test('another till sees a seated table without a restart', () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    final b = await till('7f8c3a52-0000-4000-8000-0000000000b2');
    expect(b.read(openTicketsProvider.notifier).at(t3.id), isNull);
    // B has its floor on screen: since XORD-114 the floor is only re-read
    // while a screen that shows it is open (floor_poll_test.dart).
    final release = b.read(openTicketsProvider.notifier).watchFloor();
    addTearDown(release);

    final first = await ringUp(a, t3, 1);
    await a.read(openTicketsProvider.notifier).park(first);

    // No call from the test: the till's own periodic refresh picks it up.
    await Future<void>.delayed(
      OpenTicketsController.refreshEvery + const Duration(seconds: 2),
    );
    expect(b.read(openTicketsProvider.notifier).at(t3.id)?.id, first.id);

    // And a settlement on A frees the table on B the same way.
    await a.read(openTicketsProvider.notifier).settle(first);
    await b.read(openTicketsProvider.notifier).refresh();
    expect(b.read(openTicketsProvider.notifier).at(t3.id), isNull);
  });

  // XORD-187: food already sent took the menu's new price when next read.
  test('a menu price change moves no sent item, only an unsent one', () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    await ringUp(a, t3, 1);
    a.read(ticketProvider.notifier).sendRound();
    a.read(ticketProvider.notifier).addProduct(await anyProduct(a));
    final before = a.read(ticketProvider);
    expect(before.lines.map((l) => l.stage), [LineStage.sent, LineStage.draft]);
    expect(await a.read(openTicketsProvider.notifier).park(before), ParkOutcome.parked);

    final b = await till('7f8c3a52-0000-4000-8000-0000000000b2', menu: _DearerMenu());
    final read = b.read(openTicketsProvider.notifier).at(t3.id)!;
    final old = before.lines.first.unitPrice.minor;
    expect(read.lines.map((l) => l.unitPrice.minor), [old, old + 500]);
  });

  // XORD-185 keeps a cloud till's sent order on its table; here the check is
  // this branch's own, and it still switches.
  test('a sent order still switches to takeaway on a branch till', () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    await ringUp(a, t3, 1);
    final tickets = a.read(ticketProvider.notifier)..sendRound();
    expect(tickets.setOrderType(OrderType.takeaway), isTrue);
    expect(a.read(ticketProvider).tableId, isNull);
  });

  test('two tills cannot overwrite the same held ticket (XORD-046)', () async {
    final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
    final b = await till('7f8c3a52-0000-4000-8000-0000000000b2');

    final tickets = a.read(ticketProvider.notifier);
    tickets.setOrderType(OrderType.takeaway);
    tickets.addProduct(await anyProduct(a));
    final takeaway = a.read(ticketProvider);
    expect(await a.read(openTicketsProvider.notifier).park(takeaway),
        ParkOutcome.parked);

    await b.read(openTicketsProvider.notifier).refresh();
    final onB = b.read(openTicketsProvider).held.single;
    expect(onB.id, takeaway.id);

    // Both resume it; A adds an item and puts it down first.
    a.read(ticketProvider.notifier).adopt(takeaway);
    a.read(ticketProvider.notifier).addProduct(await anyProduct(a));
    expect(
      await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider)),
      ParkOutcome.parked,
    );

    b.read(ticketProvider.notifier).adopt(onB);
    b.read(ticketProvider.notifier).addProduct(await anyProduct(b));
    b.read(ticketProvider.notifier).addProduct(await anyProduct(b));
    expect(
      await b.read(openTicketsProvider.notifier).park(b.read(ticketProvider)),
      ParkOutcome.changedElsewhere,
    );

    await b.read(openTicketsProvider.notifier).refresh();
    expect(
      b.read(openTicketsProvider).held.single.lines.single.quantity,
      2,
      reason: "A's copy, not B's",
    );
  });

  // XORD-180: the floor's refresh used to renew the version of the bill the
  // cashier had open without renewing the bill, so an out-of-date bill passed
  // the check that exists to refuse it.
  group('XORD-180: a bill another device changed while it was open', () {
    /// A opens T3 with one item; B (a waiter's save goes through the same
    /// store) adds two more, sent or not; A's floor then refreshes.
    Future<(ProviderContainer, ProviderContainer)> openThenChanged({
      required bool sent,
    }) async {
      final a = await till('7f8c3a52-0000-4000-8000-0000000000a1');
      final b = await till('7f8c3a52-0000-4000-8000-0000000000b2');
      final openA = a.read(openTicketsProvider.notifier);
      expect(await openA.park(await ringUp(a, t3, 1)), ParkOutcome.parked);
      a.read(ticketProvider.notifier).adopt(openA.at(t3.id)!);

      final openB = b.read(openTicketsProvider.notifier);
      await openB.refresh();
      final onB = b.read(ticketProvider.notifier)..adopt(openB.at(t3.id)!);
      onB.addProduct(await anyProduct(b), quantity: 2);
      if (sent) onB.sendRound();
      expect(await openB.park(b.read(ticketProvider)), ParkOutcome.parked);

      await openA.refresh();
      expect(openA.at(t3.id)!.lines.fold<int>(0, (n, l) => n + l.quantity), 3);
      return (a, b);
    }

    Future<void> pay(ProviderContainer c, Ticket bill) async {
      final paid = bill.copyWith(tenders: [
        Tender(typeId: 1, label: 'cash', amount: bill.totals.total, countsAsCash: true),
      ]);
      await c.read(ordersRepositoryProvider).submit(
        paid,
        parkedVersion: c.read(openTicketsProvider.notifier).versionOf(paid),
      );
    }

    Future<int> count(String table) async => (await db.query(
      pg.config, 'SELECT count(*) FROM $table')).first[0]! as int;

    for (final sent in [false, true]) {
      test('${sent ? 'food already sent' : 'an unsent item'} is not left off '
          'the payment', () async {
        final (a, _) = await openThenChanged(sent: sent);
        final stale = a.read(ticketProvider);
        expect(stale.lines.single.quantity, 1, reason: 'the bill on screen');

        await expectLater(pay(a, stale), throwsA(isA<CheckChangedElsewhere>()));
        expect(await count('pos_orders'), 0);
        expect(await rowsOnT3(), 1, reason: 'the table keeps its check');

        // Opened again, the whole bill is paid.
        final now = a.read(openTicketsProvider.notifier).at(t3.id)!;
        a.read(ticketProvider.notifier).adopt(now);
        await pay(a, now);
        final total = (await db.query(
          pg.config, 'SELECT total_minor FROM pos_orders')).single[0];
        expect(total, now.totals.total.minor);
        expect(await rowsOnT3(), 0);
      });
    }

    test('putting it down does not overwrite the other device', () async {
      final (a, b) = await openThenChanged(sent: true);
      a.read(ticketProvider.notifier).addProduct(await anyProduct(a));
      expect(
        await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider)),
        ParkOutcome.changedElsewhere,
      );
      await b.read(openTicketsProvider.notifier).refresh();
      expect(
        b.read(openTicketsProvider.notifier).at(t3.id)!.lines
            .fold<int>(0, (n, l) => n + l.quantity),
        3,
      );
    });

    test('voiding it does not leave the other device\'s food out', () async {
      final (a, _) = await openThenChanged(sent: true);
      final stale = TicketEngine.sendRound(a.read(ticketProvider));
      final staffId = (await db.query(
        pg.config,
        'INSERT INTO pos_users (business_id, branch_id, name, username, '
        "  pin_salt, pin_hash) VALUES (@r, @b, 'Mona', 'mona', 's', 'h') "
        'RETURNING id',
        parameters: {'r': businessId, 'b': branchId},
      )).first[0]! as int;
      final supervisor = PosStaff(
        id: staffId,
        name: 'Mona',
        role: const PosRole(
          id: 1,
          code: SystemRoles.supervisorCode,
          nameEn: 'Supervisor',
          capabilities: SystemRoles.supervisor,
        ),
      );
      await expectLater(
        a.read(ordersRepositoryProvider).voidOrder(
          stale,
          by: supervisor,
          note: 'left',
          parkedVersion: a.read(openTicketsProvider.notifier).versionOf(stale),
        ),
        throwsA(isA<CheckChangedElsewhere>()),
      );
      expect(await rowsOnT3(), 1);
    });

    test('a bill paid on the other device cannot be put back on the floor',
        () async {
      final (a, b) = await openThenChanged(sent: false);
      final stale = a.read(ticketProvider);
      await pay(b, b.read(openTicketsProvider.notifier).at(t3.id)!);
      await a.read(openTicketsProvider.notifier).refresh();
      expect(a.read(openTicketsProvider.notifier).at(t3.id), isNull);

      expect(
        await a.read(openTicketsProvider.notifier).park(stale),
        ParkOutcome.changedElsewhere,
      );
      expect(await rowsOnT3(), 0);
    });

    test('it is not moved to another table without the other device\'s items',
        () async {
      final (a, _) = await openThenChanged(sent: true);
      expect(
        await a.read(ticketProvider.notifier)
            .moveTo(const DiningTable(id: 999999, label: 'T9', seats: 2)),
        TableMove.changedElsewhere,
      );
      expect(a.read(ticketProvider).tableId, t3.id);
      expect(await rowsOnT3(), 1);
    });
  });

  // XORD-180. The tests above hold a copy the till has NOT re-read; these hold
  // one it has, which is what a till on the sale screen does every 5 seconds.
  // The guards compared the table's newest version with itself and let the old
  // copy through.
  group('a bill open on the till while another device changes it', () {
    const idA = '7f8c3a52-0000-4000-8000-0000000000a1';
    const idB = '7f8c3a52-0000-4000-8000-0000000000b2';

    int count(Ticket t) => t.lines.fold(0, (n, l) => n + l.quantity);

    Future<int?> stored() async {
      final c = await till('7f8c3a52-0000-4000-8000-0000000000c3');
      final there = c.read(openTicketsProvider.notifier).at(t3.id);
      return there == null ? null : count(there);
    }

    Future<int> ordersRecorded() async => (await db.query(
          pg.config,
          'SELECT count(*) FROM pos_orders WHERE business_id = @b',
          parameters: {'b': businessId},
        )).first[0]! as int;

    Future<PostgresOrdersRepository> ordersOf(String terminal) async {
      await db.query(
        pg.config,
        'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
        "VALUES (@t::uuid, @r, @b, 'Till')",
        parameters: {'t': terminal, 'r': businessId, 'b': branchId},
      );
      return PostgresOrdersRepository(
        database: db,
        config: pg.config,
        context: PosWriteContext(
          businessId: businessId,
          branchId: branchId,
          terminalId: terminal,
          branchCode: 'MAIN',
        ),
      );
    }

    Ticket paid(Ticket ticket) => TicketEngine.addTender(
          ticket,
          typeId: 1,
          label: 'Cash',
          countsAsCash: true,
        ).ticket!;

    /// T3 with one item, open on B; A then adds two (and sends them), and B's
    /// five-second read has seen it.
    Future<(ProviderContainer, ProviderContainer)> changedUnderB({
      required bool sent,
    }) async {
      final a = await till(idA);
      final first = await ringUp(a, t3, 1);
      await a.read(openTicketsProvider.notifier).park(first);

      final b = await till(idB);
      b
          .read(ticketProvider.notifier)
          .adopt(b.read(openTicketsProvider.notifier).at(t3.id)!);

      a.read(ticketProvider.notifier).adopt(first);
      a
          .read(ticketProvider.notifier)
          .addProduct(await anyProduct(a), quantity: 2);
      if (sent) a.read(ticketProvider.notifier).sendRound();
      expect(
        await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider)),
        ParkOutcome.parked,
      );
      await b.read(openTicketsProvider.notifier).refresh();
      return (a, b);
    }

    for (final sent in [true, false]) {
      final what = sent ? 'sent' : 'unsent';

      test('$what items added elsewhere: paying the old copy is refused',
          () async {
        final (_, b) = await changedUnderB(sent: sent);
        final orders = await ordersOf(idB);
        final old = b.read(ticketProvider);
        expect(count(old), 1);

        await expectLater(
          orders.submit(
            paid(old),
            parkedVersion: b.read(openTicketsProvider.notifier).versionOf(old),
          ),
          throwsA(isA<CheckChangedElsewhere>()),
        );
        expect(await ordersRecorded(), 0);
        expect(await stored(), 3, reason: 'the table keeps every item');
      });

      test('$what items added elsewhere: saving the old copy is refused',
          () async {
        final (_, b) = await changedUnderB(sent: sent);
        b.read(ticketProvider.notifier).addProduct(await anyProduct(b));
        expect(
          await b
              .read(openTicketsProvider.notifier)
              .park(b.read(ticketProvider)),
          ParkOutcome.changedElsewhere,
        );
        expect(await stored(), 3);
      });
    }

    test('voiding or letting go of the old copy leaves the table', () async {
      final (_, b) = await changedUnderB(sent: true);
      await b.read(openTicketsProvider.notifier).settle(b.read(ticketProvider));
      expect(await stored(), 3);
    });

    test('a counted item sent on one till and paid on another leaves stock',
        () async {
      final water = Product(
        id: (await db.query(
          pg.config,
          'INSERT INTO pos_products (business_id, name_en, price_minor, is_stocked) '
          "VALUES (@r, 'Water', 1000, true) RETURNING id",
          parameters: {'r': businessId},
        )).first[0]! as int,
        categoryId: 0,
        nameEn: 'Water',
        price: const Money(1000),
        isStocked: true,
      );
      final menu = _Menu(Catalog(
        categories: const [],
        products: [water],
        modifierGroups: const [],
        syncedAt: DateTime(2026, 8, 26),
      ));
      final a = await till(idA, menu: menu);
      await ringUp(a, t3, 2);
      a.read(ticketProvider.notifier).sendRound();
      await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider));

      final b = await till(idB, menu: menu);
      final open = b.read(openTicketsProvider.notifier);
      final bill = open.at(t3.id)!;
      await (await ordersOf(idB))
          .submit(paid(bill), parkedVersion: open.versionOf(bill));

      final moved = await db.query(
        pg.config,
        'SELECT kind, quantity_milli FROM pos_stock_movements WHERE product_id = @p',
        parameters: {'p': water.id},
      );
      expect([for (final row in moved) (row[0], row[1])], [('sale', -2000)]);
    });

    // XORD-181: a cloud table's sent line knows its options by name only.
    test('extras known only by name are stored by name, with no id', () async {
      final orders = await ordersOf(idA);
      await orders.submit(paid(Ticket(
        id: '7f8c3a52-0000-4000-8000-0000000000f9',
        orderType: OrderType.takeaway,
        lines: [
          TicketLine(
            product: const Product(
              id: 1, categoryId: 1, nameEn: 'Burger', price: Money(1500)),
            quantity: 1,
            stage: LineStage.sent,
            modifiers: const [
              Modifier.named(nameEn: 'Cheese', nameAr: 'جبنة', free: Money(0)),
            ],
          ),
        ],
      )));
      final row = (await db.query(
        pg.config,
        'SELECT line_key, modifier_ids, modifier_summary, unit_price_minor '
        'FROM pos_order_lines',
      )).single;
      expect(row[0], '1:');
      expect('${row[1]}', '[]');
      expect(row[2], 'Cheese');
      expect(row[3], 1500);
    });

    test('opened again, the bill is current and is paid whole', () async {
      final (_, b) = await changedUnderB(sent: true);
      final orders = await ordersOf(idB);
      b
          .read(ticketProvider.notifier)
          .adopt(b.read(openTicketsProvider.notifier).at(t3.id)!);
      final now = b.read(ticketProvider);
      expect(count(now), 3);
      await orders.submit(
        paid(now),
        parkedVersion: b.read(openTicketsProvider.notifier).versionOf(now),
      );
      expect(await ordersRecorded(), 1);
      expect(await stored(), isNull);
    });

    test('paid elsewhere: the copy still on screen cannot be paid again',
        () async {
      final a = await till(idA);
      final first = await ringUp(a, t3, 1);
      await a.read(openTicketsProvider.notifier).park(first);
      final b = await till(idB);
      b
          .read(ticketProvider.notifier)
          .adopt(b.read(openTicketsProvider.notifier).at(t3.id)!);

      // Voided on A: its row goes, and no order carries this id.
      await a.read(openTicketsProvider.notifier).settle(first);
      await b.read(openTicketsProvider.notifier).refresh();

      final orders = await ordersOf(idB);
      final old = b.read(ticketProvider);
      await expectLater(
        orders.submit(
          paid(old),
          parkedVersion: b.read(openTicketsProvider.notifier).versionOf(old),
        ),
        throwsA(isA<CheckChangedElsewhere>()),
      );
      expect(await ordersRecorded(), 0);
    });

    test('saved twice by this till with nobody else there: both go through',
        () async {
      final a = await till(idA);
      await a
          .read(openTicketsProvider.notifier)
          .park(await ringUp(a, t3, 1));
      for (var i = 0; i < 2; i++) {
        await a.read(openTicketsProvider.notifier).refresh();
        a.read(ticketProvider.notifier).addProduct(await anyProduct(a));
        expect(
          await a
              .read(openTicketsProvider.notifier)
              .park(a.read(ticketProvider)),
          ParkOutcome.parked,
        );
      }
      expect(await stored(), 3);
    });

    test('a held takeaway changed elsewhere is refused the same way', () async {
      final a = await till(idA);
      final tickets = a.read(ticketProvider.notifier)
        ..setOrderType(OrderType.takeaway)
        ..addProduct(await anyProduct(a));
      final takeaway = a.read(ticketProvider);
      await a.read(openTicketsProvider.notifier).park(takeaway);

      final b = await till(idB);
      b
          .read(ticketProvider.notifier)
          .adopt(b.read(openTicketsProvider).held.single);

      tickets.addProduct(await anyProduct(a));
      await a.read(openTicketsProvider.notifier).park(a.read(ticketProvider));
      await b.read(openTicketsProvider.notifier).refresh();

      final orders = await ordersOf(idB);
      final old = b.read(ticketProvider);
      await expectLater(
        orders.submit(
          paid(old),
          parkedVersion: b.read(openTicketsProvider.notifier).versionOf(old),
        ),
        throwsA(isA<CheckChangedElsewhere>()),
      );
      expect(
        await b.read(openTicketsProvider.notifier).park(old),
        ParkOutcome.changedElsewhere,
      );
    });
  });
}

/// The same menu, every item 5.00 dearer.
class _DearerMenu extends FakeCatalogRepository {
  @override
  Future<Catalog> load({DateTime? since}) async {
    final menu = await super.load(since: since);
    return Catalog(
      categories: menu.categories,
      products: [
        for (final p in menu.products)
          p.copyWith(price: p.price + const Money(500)),
      ],
      modifierGroups: menu.modifierGroups,
      syncedAt: menu.syncedAt,
      combos: menu.combos,
    );
  }
}

class _Menu extends FakeCatalogRepository {
  _Menu(this.menu);
  final Catalog menu;
  @override
  Future<Catalog> load({DateTime? since}) async => menu;
}
