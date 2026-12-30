import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:xorder_pos_test_support/fakes.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/features/receipt/receipt_data.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_ops_queue.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart';

class _Api implements TableChecksApi {
  CloudReply floorReply = CloudReply(status: 200, body: {'tables': []});
  final checks = <int, Map<String, Object?>>{};
  final sentOps = <Map<String, Object?>>[];
  CloudReply Function(Map<String, Object?>)? opsReply;
  String? lastEtag;

  @override
  Future<CloudReply> floor({String? etag}) async {
    lastEtag = etag;
    return floorReply;
  }

  CloudReply? checkReply;

  @override
  Future<CloudReply> check(int tableId) async =>
      checkReply ?? CloudReply(status: 200, body: checks[tableId]!);

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async {
    sentOps.add(request);
    return opsReply!(request);
  }

  final voids = <Map<String, Object?>>[];
  CloudReply voidReply = const CloudReply(status: 200, body: {'result': 'applied'});

  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) async {
    voids.add(request);
    return voidReply;
  }
}

class _Local implements ParkedStore {
  final saved = <Ticket>[];
  ParkedFloor floor = const ParkedFloor();
  @override
  Future<ParkedFloor> load(Catalog c) async => floor;
  @override
  Future<ParkedFloor> refresh(Catalog c) async => floor;
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async {
    saved.add(t);
    return 1;
  }

  @override
  Future<void> remove({int? tableId, required String transactionId, int? expectedVersion}) async {}
}

void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  final catalog = Catalog(categories: const [], products: [coffee], modifierGroups: const [], syncedAt: DateTime(2026));

  late _Api api;
  late _Local local;
  late PlatformParkedStore store;

  setUp(() {
    api = _Api();
    local = _Local();
    store = PlatformParkedStore(
      api: api, local: local, taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2,
    );
  });

  Map<String, Object?> check({int version = 3, List<Map<String, Object?>>? lines}) => {
        'table_id': 5, 'table_label': 'T5', 'version': version, 'rounds_sent': 1, 'guests': 2,
        'lines': lines ?? [
          {'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'total_minor': 2000, 'stage': 'sent', 'round': 1},
        ],
      };

  void seat({int version = 3, List<Map<String, Object?>>? lines}) {
    api.floorReply = CloudReply(
      status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': version}]}, etag: '"a"',
    );
    api.checks[5] = check(version: version, lines: lines);
  }

  test('a table the waiter seated shows as a ticket with its version', () async {
    seat();
    final floor = await store.refresh(catalog);

    final ticket = floor.onTables[5]!;
    expect(ticket.tableLabel, 'T5');
    expect(ticket.lines.single.stage, LineStage.sent);
    expect(ticket.lines.single.quantity, 2);
    expect(floor.versions[5], 3);
  });

  // XORD-065: a table is rebuilt from the platform on every read, so a line's
  // id comes from the platform's own key for it, and two rounds of one dish
  // stay two lines with their own discounts.
  test('two rounds of one dish keep their own ids and discounts across reads', () async {
    seat(lines: [
      {'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'total_minor': 2000, 'stage': 'sent', 'round': 1},
      {
        'key': 's2', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1, 'unit_price_minor': 1000, 'total_minor': 900, 'stage': 'sent', 'round': 2,
        'discount': {'name': 'Ten', 'percent_bp': 1000, 'applied_minor': 100},
      },
    ]);
    final first = (await store.refresh(catalog)).onTables[5]!;
    api.floorReply = CloudReply(status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': 4}]}, etag: '"b"');
    final second = (await store.refresh(catalog)).onTables[5]!;

    expect(first.lines.map((l) => l.id), ['p:s1', 'p:s2']);
    expect(second.lines.map((l) => l.id), ['p:s1', 'p:s2'], reason: 'the same on every read');
    expect(first.lines[0].key, first.lines[1].key, reason: 'one dish, one key');
    expect(second.discountOn(second.lines[1])?.amount.minor, 100);
    expect(second.discountOn(second.lines[0]), isNull, reason: 'round 1 is not discounted');
    expect(second.totals.discount.minor, 100);
  });

  // XORD-181: a sent line's options are names, already in its price.
  group('the extras of a sent line', () {
    Map<String, Object?> burger(String key, List<Map<String, Object?>> extras, {Map<String, Object?>? discount}) => {
      'key': key, 'product_id': 1, 'name': {'en': 'Burger', 'ar': 'برجر'}, 'qty': 1,
      'unit_price_minor': 1500, 'total_minor': 1500, 'stage': 'sent', 'round': 1,
      'modifiers': extras, 'discount': ?discount,
    };
    const cheese = {'en': 'Cheese', 'ar': 'جبنة'};

    test('are named in both languages and change no price', () async {
      seat(lines: [burger('s1', [cheese, {'en': 'Bacon'}])]);
      final ticket = (await store.refresh(catalog)).onTables[5]!;
      final line = ticket.lines.single;

      expect(line.modifierSummary('en'), 'Cheese · Bacon');
      expect(line.modifierSummary('ar'), 'جبنة · Bacon', reason: 'no Arabic known: the English');
      expect(line.unitPrice.minor, 1500);
      expect(ticket.totals.subtotal.minor, 1500);
      expect(line.modifierIds, isEmpty, reason: 'no id is made up');
      expect(line.key, '1:');

      final slip = ReceiptData.fromTicket(ticket).lines.single;
      expect(slip.detail, 'Cheese · Bacon');
      expect(slip.detailAr, 'جبنة · Bacon');
      expect(slip.lineTotal.minor, 1500);
    });

    test('keep two dishes at one price apart on the receipt', () async {
      seat(lines: [burger('s1', [cheese]), burger('s2', [{'en': 'Bacon'}]), burger('s3', [cheese])]);
      final slip = ReceiptData.fromTicket((await store.refresh(catalog)).onTables[5]!).lines;
      expect([for (final l in slip) '${l.quantity} ${l.detail}'], ['2 Cheese', '1 Bacon']);
    });

    test('send nothing when the bill is saved again, and its discount stays', () async {
      seat(lines: [
        burger('s1', [cheese]),
        burger('s2', [{'en': 'Bacon'}], discount: {'name': 'Ten', 'percent_bp': 1000, 'applied_minor': 150}),
      ]);
      final floor = await store.refresh(catalog);
      final ticket = floor.onTables[5]!;
      expect(ticket.discountOn(ticket.lines[1])?.amount.minor, 150);
      expect(ticket.discountOn(ticket.lines[0]), isNull);

      api.opsReply = (_) => CloudReply(status: 200, body: api.checks[5]!);
      await store.save(ticket.copyWith(guestCount: 4), expectedVersion: floor.versions[5]);
      final ops = [for (final r in api.sentOps) ...(r['ops'] as List).cast<Map>()];
      expect(ops.map((o) => o['op']), ['guests']);
    });

    test('stay on an item deleted from the menu since', () async {
      seat(lines: [{...burger('s1', [cheese]), 'product_id': null}]);
      final line = (await store.refresh(catalog)).onTables[5]!.lines.single;
      expect(line.modifierSummary('ar'), 'جبنة');
      expect(line.unitPrice.minor, 1500);
    });

    test('an older platform that sends none shows none', () async {
      seat(lines: [{...burger('s1', const [])}..remove('modifiers')]);
      expect((await store.refresh(catalog)).onTables[5]!.lines.single.modifiers, isEmpty);
    });

    test('an unsent item whose option left the menu keeps it, by id', () async {
      seat(lines: [{
        'key': 'd1', 'product_id': 1, 'name': {'en': 'Burger'}, 'qty': 1, 'unit_price_minor': 1500,
        'total_minor': 1500, 'stage': 'draft', 'modifier_ids': [99], 'modifiers': [cheese],
      }]);
      final floor = await store.refresh(catalog);
      final ticket = floor.onTables[5]!;
      expect(ticket.lines.single.modifierSummary('en'), 'Cheese');
      expect(ticket.lines.single.unitPrice.minor, 1500);

      api.opsReply = (_) => CloudReply(status: 200, body: api.checks[5]!);
      await store.save(ticket.copyWith(guestCount: 4), expectedVersion: floor.versions[5]);
      final ops = [for (final r in api.sentOps) ...(r['ops'] as List).cast<Map>()];
      expect(ops.map((o) => o['op']), ['guests'], reason: 'not taken off and put back');
    });
  });

  test('an unchanged floor (304) is served from memory, with the etag sent back', () async {
    seat();
    await store.refresh(catalog);
    api.floorReply = const CloudReply.malformed(304);

    final floor = await store.refresh(catalog);

    expect(api.lastEtag, '"a"');
    expect(floor.onTables.keys, [5]);
  });

  test('an outage keeps the last tables seen and says the till is offline', () async {
    seat();
    await store.refresh(catalog);
    api.floorReply = const CloudReply.offline();

    final floor = await store.refresh(catalog);

    expect(floor.onTables.keys, [5]);
    expect(store.current.offline, isTrue);
  });

  test('a refused floor (not an outage) still throws, keeping what is on screen', () async {
    api.floorReply = const CloudReply(status: 500);
    expect(() => store.refresh(catalog), throwsStateError);
  });

  test('a new draft on a free table becomes an add op at version 0', () async {
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 1, 'lines': []});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5, guestCount: 2,
      lines: [TicketLine(product: coffee, quantity: 2)],
    );

    final version = await store.save(ticket, expectedVersion: null);

    expect(version, 1);
    final body = api.sentOps.single;
    expect(body['base_version'], 0);
    expect(body['acting_user_id'], 7);
    final ops = (body['ops'] as List).cast<Map>();
    expect(ops.map((o) => o['op']), ['guests', 'add']);
    expect(ops.last['product_id'], 1);
    expect(ops.last['qty'], 2);
    expect(ops.every((o) => (o['client_op_id'] as String).length == 36), isTrue);
  });

  test('lines sent on this till become adds then a send', () async {
    seat(lines: const []);
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 2, 'lines': []});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5,
      lines: [TicketLine(product: coffee, quantity: 1, stage: LineStage.sent, roundNumber: 1)],
      roundsSent: 1,
    );

    await store.save(ticket, expectedVersion: 0);

    final ops = ((api.sentOps.single['ops']) as List).cast<Map>();
    expect(ops.map((o) => o['op']), ['add', 'send']);
  });

  // XORD-128: the platform's floor carries `seated_at` with each open visit
  // (POS-BE-034 amendment 2026-12-15). The floor's seated timer reads the
  // ticket's `seatedAt`, as on an offline till, so the platform's instant is
  // what the ticket carries. A platform from before the amendment sends no
  // key, and the table shows no timer rather than one started by this till.
  test('XORD-128: the floor\'s seated_at is the ticket\'s seated time', () async {
    seat();
    api.floorReply = CloudReply(
      status: 200,
      body: {'tables': [{'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9, 'seated_at': '2026-12-15T09:30:00+00:00'}]},
      etag: '"a"',
    );
    api.checks[5] = {...check(), 'visit_id': 9};

    final floor = await store.refresh(catalog);

    expect(floor.onTables[5]!.seatedAt, DateTime.utc(2026, 12, 15, 9, 30));

    // Unchanged floor (304): the timer keeps its start.
    api.floorReply = const CloudReply(status: 304);
    final again = await store.refresh(catalog);
    expect(again.onTables[5]!.seatedAt, DateTime.utc(2026, 12, 15, 9, 30));
  });

  test('XORD-128: an older platform with no seated_at shows no timer', () async {
    seat();

    final floor = await store.refresh(catalog);

    expect(floor.onTables[5]!.seatedAt, isNull);
  });

  test('XORD-128: an unreadable seated_at is no timer, never a broken floor', () async {
    seat();
    api.floorReply = CloudReply(
      status: 200,
      body: {'tables': [{'id': 5, 'state': 'open', 'version': 3, 'seated_at': 'yesterday-ish'}]},
      etag: '"a"',
    );

    final floor = await store.refresh(catalog);

    expect(floor.onTables[5]!.seatedAt, isNull);
  });

  // XORD-128, on the floor the tiles read rather than the store's return:
  // the controller keeps what it shows when the versions and ids it already
  // has come back unchanged, and `seated_at` never moves a version. The day
  // the platform starts sending it, a till already showing its tables would
  // otherwise never pick it up.
  test('XORD-128: a seated_at that arrives on an unchanged floor reaches the '
      'floor the tiles read', () async {
    seat();
    api.checks[5] = {...check(), 'visit_id': 9};
    api.floorReply = CloudReply(
      status: 200,
      body: {'tables': [{'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9}]},
      etag: '"a"',
    );
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        catalogProvider.overrideWith((ref) async => catalog),
        parkedStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    final tickets = container.read(openTicketsProvider.notifier);
    await tickets.refresh();
    expect(container.read(openTicketsProvider).onTables[5]!.seatedAt, isNull);

    api.floorReply = CloudReply(
      status: 200,
      body: {'tables': [{'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9, 'seated_at': '2026-12-15T09:30:00+00:00'}]},
      etag: '"b"',
    );
    await tickets.refresh();

    expect(
      container.read(openTicketsProvider).onTables[5]!.seatedAt,
      DateTime.utc(2026, 12, 15, 9, 30),
    );
  });

  test('a stale version is ParkedTicketChanged', () async {
    api.opsReply = (_) => CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': check(version: 9)});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5, lines: [TicketLine(product: coffee, quantity: 1)],
    );

    expect(() => store.save(ticket, expectedVersion: 0), throwsA(isA<ParkedTicketChanged>()));
  });

  test('changing a line already sent is refused, not silently dropped', () async {
    seat();
    await store.refresh(catalog);
    final ticket = Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, lines: const []);

    expect(() => store.save(ticket, expectedVersion: 3), throwsA(isA<PlatformCheckUnsupported>()));
  });

  test('a draft edited on this till is a qty delta against the platform draft', () async {
    seat(lines: [
      {'key': 'dabc', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1, 'unit_price_minor': 1000, 'total_minor': 1000, 'stage': 'draft', 'modifier_ids': <int>[]},
    ]);
    await store.refresh(catalog);
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 4, 'lines': []});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5, guestCount: 2,
      lines: [TicketLine(product: coffee, quantity: 3)],
    );

    await store.save(ticket, expectedVersion: 3);

    final ops = ((api.sentOps.single['ops']) as List).cast<Map>();
    expect(ops.single['op'], 'qty');
    expect(ops.single['line'], 'dabc');
    expect(ops.single['delta'], 2);
  });

  test('a held ticket with no table never leaves the till', () async {
    final held = Ticket(id: 'h', orderType: OrderType.takeaway, lines: [TicketLine(product: coffee, quantity: 1)]);

    await store.save(held);

    expect(local.saved.single.id, 'h');
    expect(api.sentOps, isEmpty);
  });

  // ------------------------------------------------------ the offline queue

  Ticket draftTicket(int qty) => Ticket(
    id: 'x', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5', guestCount: 2,
    lines: [TicketLine(product: coffee, quantity: qty)],
  );

  test('offline, an edit is queued, shown on the floor, and nothing is lost', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();

    final version = await store.save(draftTicket(2), expectedVersion: null);

    expect(version, 0);
    expect(store.current.offline, isTrue);
    expect(store.current.pendingOps, 2); // guests + add
    final floor = await store.refresh(catalog);
    expect(floor.onTables[5]!.lines.single.quantity, 2);
    expect(floor.versions[5], 0);
  });

  test('a later edit to a queued line folds into its add, never a keyless op', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);

    await store.save(draftTicket(3), expectedVersion: 0);
    await store.save(
      Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, guestCount: 2, lines: const []),
      expectedVersion: 0,
    );

    expect(store.current.pendingOps, 1); // only the guests op is left
  });

  test('on reconnect the queue is replayed once, in order, with its op ids', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);
    final queuedIds = [
      for (final o in (api.sentOps.last['ops'] as List).cast<Map>()) o['client_op_id'],
    ];
    api.sentOps.clear();

    api.opsReply = (_) => CloudReply(status: 200, body: check(version: 4, lines: const []));
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    final sent = api.sentOps.single;
    expect(sent['base_version'], 0);
    expect(((sent['ops']) as List).cast<Map>().map((o) => o['op']), ['guests', 'add']);
    expect(((sent['ops']) as List).cast<Map>().map((o) => o['client_op_id']), queuedIds);
    expect(((sent['ops']) as List).cast<Map>().every((o) => !o.keys.any((k) => '$k'.startsWith('_'))), isTrue);
    expect(store.current.pendingOps, 0);
    expect(store.current.offline, isFalse);
  });

  test('replay onto a table someone else changed rebases onto the newer version', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);
    api.sentOps.clear();

    var calls = 0;
    api.opsReply = (req) {
      calls++;
      if (calls == 1) {
        return CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': check(version: 9)});
      }
      return CloudReply(status: 200, body: check(version: 10));
    };
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps.map((r) => r['base_version']), [0, 9]);
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 0);
  });

  test('ops the platform will never take are dropped and counted, not retried', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);

    api.opsReply = (_) => const CloudReply(status: 422, body: {'code': 'REFUSED'});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 2);
    store.dismissConflicts();
    expect(store.current.conflicts, 0);
  });

  test('a closed shift is not a refusal: the queue keeps its ops', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);

    api.opsReply = (_) => const CloudReply(status: 409, body: {'code': 'SHIFT_REQUIRED'});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(store.current.pendingOps, 2);
    expect(store.current.conflicts, 0);
  });

  test('the queue survives a restart (a new store over the same file)', () async {
    final disk = MemoryPendingOps();
    PlatformParkedStore make() => PlatformParkedStore(
      api: api, local: local, taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2, queue: disk,
    );
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await make().save(draftTicket(2), expectedVersion: null);

    final restarted = make();
    final floor = await restarted.refresh(catalog);

    expect(restarted.current.pendingOps, 2);
    expect(floor.onTables[5]!.lines.single.quantity, 2);
  });

  test('after a replay moves the version on, the floor\'s old version is still accepted', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: 3);
    api.opsReply = (_) => CloudReply(status: 200, body: check(version: 4, lines: [
      {'key': 'd1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1, 'unit_price_minor': 1000, 'stage': 'draft'},
    ]));
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog); // replay lands: version 4
    api.sentOps.clear();
    api.opsReply = (_) => CloudReply(status: 200, body: check(version: 5));

    await store.save(draftTicket(2), expectedVersion: 3); // the floor still holds 3

    expect(api.sentOps.single['base_version'], 4);
  });

  // ------------------------------------------------ void (plan 22 §9 B2/B3)

  /// T5 as the platform has it (round 1 sent, version 3), then this till
  /// offline adds a coffee and sends round 2: queued, never in the kitchen.
  Future<Ticket> seatThenQueueARound() async {
    seat();
    final seated = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    final round2 = seated.copyWith(
      lines: [
        ...seated.lines,
        TicketLine(product: coffee, quantity: 1, stage: LineStage.sent, roundNumber: 2),
      ],
      roundsSent: 2,
    );
    await store.save(round2, expectedVersion: 3);
    expect(store.current.pendingOps, greaterThan(0));
    return round2;
  }

  test('a void lands on the platform at the version it had, and the queued '
      'round is dropped, never replayed', () async {
    await seatThenQueueARound();
    api.sentOps.clear();

    final rounds = await store.voidTable(5, reason: 'guest left', actingUserId: 7, clientOpId: 'v-1');

    expect(rounds, 1, reason: 'the kitchen had round 1 only');
    expect(api.voids.single, {
      'client_op_id': 'v-1', 'base_version': 3, 'acting_user_id': 7, 'reason': 'guest left',
    });
    expect(store.current.pendingOps, 0);

    // Back online: nothing is replayed, so the voided round is never cooked.
    api.opsReply = (_) => CloudReply(status: 200, body: check(version: 9));
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);
    expect(api.sentOps, isEmpty);
  });

  test('offline, a void is refused and the queue is kept', () async {
    await seatThenQueueARound();
    api.voidReply = const CloudReply.offline();
    final before = store.current.pendingOps;

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-2'),
      throwsA(isA<TableVoidFailed>().having((e) => e.offline, 'offline', isTrue)),
    );
    expect(store.current.pendingOps, before);
  });

  test('a table changed or closed elsewhere is ParkedTicketChanged, queue kept', () async {
    await seatThenQueueARound();
    api.voidReply = CloudReply(status: 409, body: {'code': 'ALREADY_CLOSED', 'check': check(version: 5)});
    final before = store.current.pendingOps;

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-3'),
      throwsA(isA<ParkedTicketChanged>()),
    );
    expect(store.current.pendingOps, before);
  });

  test('a table that only ever existed in this till\'s queue is voided '
      'here alone: nothing was made', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);

    final rounds = await store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-4');

    expect(rounds, isNull);
    expect(api.voids, isEmpty);
    expect(store.current.pendingOps, 0);
  });

  test('a void that landed answers the same when retried, without a second call', () async {
    await seatThenQueueARound();
    expect(await store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-5'), 1);

    expect(await store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-5'), 1);
    expect(api.voids, hasLength(1));
  });

  // ------------------------------------- review fixes (2026-11-29, H1 H2 M1-M4)

  Map<String, Object?> visitCheck(int visit, {int version = 3, List<Map<String, Object?>>? lines}) =>
      {...check(version: version, lines: lines), 'visit_id': visit};

  void seatVisit(int visit, {int version = 3, List<Map<String, Object?>>? lines}) {
    seat(version: version, lines: lines);
    api.floorReply = CloudReply(
      status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': version, 'visit_id': visit}]}, etag: '"v$visit"',
    );
    api.checks[5] = visitCheck(visit, version: version, lines: lines);
  }

  Ticket withRound(Ticket seated, Product p, {int round = 2}) => seated.copyWith(
    lines: [...seated.lines, TicketLine(product: p, quantity: 1, stage: LineStage.sent, roundNumber: round)],
    roundsSent: round,
  );

  test('H1: a round queued on a visit that closed is dropped, never replayed onto the next guests', () async {
    seatVisit(41);
    final seated = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(withRound(seated, coffee), expectedVersion: 3);
    api.sentOps.clear();

    // Paid elsewhere and seated again; the new check happens to be at 3 too.
    api.opsReply = (_) => CloudReply(status: 409, body: {'code': 'VISIT_CLOSED', 'check': visitCheck(42)});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps.single['visit_id'], 41);
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, greaterThan(0));
    expect(store.current.conflictTables, ['T5']);
  });

  test('H1: a CHECK_CHANGED naming another visit is not rebased onto', () async {
    seatVisit(41);
    final seated = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(withRound(seated, coffee), expectedVersion: 3);
    api.sentOps.clear();

    api.opsReply = (_) => CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': visitCheck(42, version: 1)});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps, hasLength(1), reason: 'no second attempt on visit 42');
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, greaterThan(0));
  });

  test('H1: an old platform without visit_id answering version 0 is a closed visit too', () async {
    seat();
    final seated = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(withRound(seated, coffee), expectedVersion: 3);
    api.sentOps.clear();

    api.opsReply = (_) => CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': check(version: 0, lines: const [])});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps, hasLength(1));
    expect(store.current.pendingOps, 0);
  });

  test('H1: the ticket of a visit that closed cannot be saved onto the next one', () async {
    seatVisit(41);
    final seated = (await store.refresh(catalog)).onTables[5]!;
    seatVisit(42); // closed and seated again between two polls
    await store.refresh(catalog);
    api.opsReply = (_) => CloudReply(status: 200, body: visitCheck(42, version: 4));

    await expectLater(
      store.save(withRound(seated, coffee), expectedVersion: 3),
      throwsA(isA<ParkedTicketChanged>()),
    );
    expect(api.sentOps, isEmpty);
    final again = (await store.refresh(catalog)).onTables[5]!;
    expect(again.id, isNot(seated.id), reason: 'another party, another sale id');
  });

  test('H2: more than 50 queued ops go in requests of 50 at most, all applied', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    final lines = <TicketLine>[];
    for (var i = 0; i < 60; i++) {
      lines.add(TicketLine(product: Product(id: 100 + i, categoryId: 1, nameEn: 'P$i', price: const Money(100)), quantity: 1));
      await store.save(Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5', lines: [...lines]), expectedVersion: 0);
    }
    expect(store.current.pendingOps, 60);
    api.sentOps.clear();

    var version = 0;
    api.opsReply = (req) => CloudReply(status: 200, body: {...check(version: ++version, lines: const []), 'visit_id': 9});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps.map((r) => (r['ops'] as List).length), [50, 10]);
    expect(api.sentOps.map((r) => r['base_version']), [0, 1]);
    expect(api.sentOps.last['visit_id'], 9, reason: 'the second request is fenced to the visit the first opened');
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 0);
  });

  test('H2: one op the platform refuses costs that op alone, not the round', () async {
    final tea = Product(id: 2, categoryId: 1, nameEn: 'Tea', price: const Money(800));
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5', lines: [
      TicketLine(product: coffee, quantity: 1, stage: LineStage.sent, roundNumber: 1),
      TicketLine(product: tea, quantity: 1, stage: LineStage.sent, roundNumber: 1),
    ], roundsSent: 1), expectedVersion: 0);
    api.sentOps.clear();

    var version = 0;
    api.opsReply = (req) {
      final ops = (req['ops'] as List).cast<Map>();
      if (ops.any((o) => o['product_id'] == 2)) {
        return const CloudReply(status: 422, body: {'code': 'REFUSED', 'reason': 'unavailable'});
      }
      return CloudReply(status: 200, body: check(version: ++version, lines: const []));
    };
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    final applied = [
      for (final r in api.sentOps.skip(1))
        for (final o in (r['ops'] as List).cast<Map>()) o['op'],
    ];
    expect(applied, ['add', 'add', 'send'], reason: 'coffee, the refused tea, then the send');
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 1);
    expect(store.current.conflictTables, ['T5']);
  });

  // XORD-063, against a fake that answers as `TableCheckController::ops`
  // does: more than 50 ops is a 422 VALIDATION_FAILED for the whole request,
  // and one op it will not take (here product 155, in the second batch) is a
  // 422 REFUSED for the whole request, applied nothing. The two H2 tests above
  // use a platform that takes anything; this one would have lost the table's
  // whole queue to the first 422 before the batching and the op-by-op retry.
  test('XORD-063: 60 queued ops with one refused in the second batch: 59 land, never over 50 a request', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    final lines = <TicketLine>[];
    for (var i = 0; i < 60; i++) {
      lines.add(TicketLine(product: Product(id: 100 + i, categoryId: 1, nameEn: 'P$i', price: const Money(100)), quantity: 1));
      await store.save(Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5', lines: [...lines]), expectedVersion: 0);
    }
    expect(store.current.pendingOps, 60);
    api.sentOps.clear();

    var version = 0;
    final landed = <Object?>[];
    api.opsReply = (req) {
      final ops = (req['ops'] as List).cast<Map>();
      if (ops.length > 50) {
        return const CloudReply(status: 422, body: {'code': 'VALIDATION_FAILED'});
      }
      if (ops.any((o) => o['product_id'] == 155)) {
        return const CloudReply(status: 422, body: {'code': 'REFUSED', 'reason': 'unavailable'});
      }
      landed.addAll(ops.map((o) => o['product_id']));
      return CloudReply(status: 200, body: {...check(version: ++version, lines: const []), 'visit_id': 9});
    };
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps.map((r) => (r['ops'] as List).length).where((n) => n > 50), isEmpty,
        reason: 'the platform refuses a request over 50 ops whole');
    expect(landed, [for (var i = 100; i < 160; i++) if (i != 155) i]);
    expect(api.sentOps, hasLength(12), reason: '50, then 10 refused, then those 10 one at a time');
    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 1);
    expect(store.current.conflictTables, ['T5']);
  });

  test('M2: a table that must wait does not hold up the next one', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);
    await store.save(Ticket(id: 'y', orderType: OrderType.dineIn, tableId: 6, lines: [TicketLine(product: coffee, quantity: 1)]), expectedVersion: null);
    api.sentOps.clear();

    api.opsReply = (req) => req['ops'] is List && api.sentOps.length == 1
        ? const CloudReply(status: 401, body: {'code': 'UNAUTHENTICATED'})
        : CloudReply(status: 200, body: {...check(version: 1, lines: const []), 'table_id': 6});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps, hasLength(2));
    expect(store.current.pendingTables, 1, reason: 'table 5 waits, table 6 went');
  });

  test('M2: edits by somebody who lost pos.operate are dropped, not held for ever', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);

    api.opsReply = (_) => const CloudReply(status: 403, body: {'code': 'POS_CAPABILITY_MISSING'});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(store.current.pendingOps, 0);
    expect(store.current.conflicts, 2);
  });

  test('M4: each queued edit replays as the person who made it', () async {
    var actor = 7;
    store = PlatformParkedStore(
      api: api, local: local, taxConfig: () => const TaxConfig(),
      actingUserId: () => actor, currency: 'EGP', exponent: 2,
    );
    final tea = Product(id: 2, categoryId: 1, nameEn: 'Tea', price: const Money(800));
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);
    actor = 8;
    await store.save(Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, guestCount: 2, lines: [
      TicketLine(product: coffee, quantity: 1), TicketLine(product: tea, quantity: 1),
    ]), expectedVersion: 0);
    api.sentOps.clear();

    var version = 0;
    api.opsReply = (_) => CloudReply(status: 200, body: check(version: ++version, lines: const []));
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps.map((r) => r['acting_user_id']), [7, 8]);
  });

  test('M1: after a lost answer, a later edit is its own op, sent against the platform line', () async {
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);
    await store.save(draftTicket(3), expectedVersion: 0);
    expect(store.current.pendingOps, 3, reason: 'guests, add, and the +1 kept apart');
    api.sentOps.clear();

    // The first request had landed: the replay is a duplicate, the line is d9.
    final landed = {...check(version: 1, lines: [
      {'key': 'd9', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'stage': 'draft', 'modifier_ids': <int>[]},
    ]), 'visit_id': 3};
    api.opsReply = (_) => CloudReply(status: 200, body: landed);
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(api.sentOps, hasLength(2));
    final edit = (api.sentOps.last['ops'] as List).cast<Map>().single;
    expect(edit['op'], 'qty');
    expect(edit['line'], 'd9');
    expect(edit['delta'], 1);
    expect(store.current.pendingOps, 0);
  });

  test('M1: removing a line whose add may have landed takes back only this till\'s quantity', () async {
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);
    await store.save(
      Ticket(id: 'x', orderType: OrderType.dineIn, tableId: 5, guestCount: 2, lines: const []),
      expectedVersion: 0,
    );
    api.sentOps.clear();

    // A waiter had added one coffee too; the platform merged them: qty 3.
    final landed = {...check(version: 1, lines: [
      {'key': 'd9', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 3, 'unit_price_minor': 1000, 'stage': 'draft', 'modifier_ids': <int>[]},
    ]), 'visit_id': 3};
    api.opsReply = (_) => CloudReply(status: 200, body: landed);
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    final edit = (api.sentOps.last['ops'] as List).cast<Map>().single;
    expect(edit, containsPair('op', 'qty'));
    expect(edit['delta'], -2);
  });

  test('M3: restarted offline, a queue made on a platform visit is never voided here alone', () async {
    final disk = MemoryPendingOps();
    PlatformParkedStore make() => PlatformParkedStore(
      api: api, local: local, taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2, queue: disk,
    );
    final first = make();
    seatVisit(41);
    final seated = (await first.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await first.save(withRound(seated, coffee), expectedVersion: 3);

    final restarted = make();
    final floor = await restarted.refresh(catalog);
    expect(floor.onTables[5]!.lines.where((l) => l.roundNumber == 1), isNotEmpty,
        reason: 'the platform\'s round 1 still shows under the queued one');

    api.voidReply = const CloudReply.offline();
    await expectLater(
      restarted.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-9'),
      throwsA(isA<TableVoidFailed>().having((e) => e.offline, 'offline', isTrue)),
    );
    expect(restarted.current.pendingOps, greaterThan(0));
    expect(api.voids.single['visit_id'], 41);
  });

  test('M3: a void after a lost answer asks the platform first; offline it is refused', () async {
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);
    api.checkReply = const CloudReply.offline();

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-10'),
      throwsA(isA<TableVoidFailed>()),
    );
    expect(api.voids, isEmpty);
    expect(store.current.pendingOps, 2);

    // Reachable again and the platform never got it: voided here alone.
    api.checkReply = CloudReply(status: 200, body: {...check(version: 0, lines: const []), 'visit_id': null});
    expect(await store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-10'), isNull);
    expect(api.voids, isEmpty);
    expect(store.current.pendingOps, 0);
  });

  test('a queue file from before visit ids still reads', () {
    final p = PendingTable.fromJson({'table_id': 5, 'base_version': 2, 'acting_user_id': 7, 'ops': [
      {'client_op_id': 'a', 'op': 'guests', 'guests': 2},
    ]})!;
    expect(p.visitId, isNull);
    expect(p.base, isNull);
    expect(p.actorOf(p.ops.single), 7);
  });

  test('a queue file with a wrongly typed field keeps every table\'s rounds', () async {
    // The file is read at start-up after a crash or a power cut. One odd value
    // used to throw, the whole file read as empty, and the next write
    // overwrote it: every table's rung-up rounds gone, with no message.
    final dir = await Directory.systemTemp.createTemp('pending_ops');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/queue.json');
    await file.writeAsString(jsonEncode([
      {
        'table_id': 5, 'base_version': 2, 'acting_user_id': 7,
        'table_label': 12, // a number where a label belongs
        'visit_id': '41', // a string where an id belongs
        'ops': [
          {'client_op_id': 'a', 'op': 'guests', 'guests': 2, '_actor': 'x'},
        ],
      },
      {'table_id': 6, 'base_version': 0, 'acting_user_id': 7, 'ops': 'nonsense'},
      {'table_id': 7, 'base_version': 1, 'acting_user_id': 8, 'ops': [
        {'client_op_id': 'b', 'op': 'send'},
      ]},
    ]));

    final tables = await FilePendingOps(() async => file).read();

    expect([for (final t in tables) t.tableId], [5, 6, 7]);
    expect(tables[0].ops.single['client_op_id'], 'a');
    expect(tables[0].tableLabel, isNull);
    expect(tables[0].visitId, isNull);
    expect(tables[0].actorOf(tables[0].ops.single), 7, reason: 'falls back to the table\'s actor');
    expect(tables[1].ops, isEmpty);
    expect(tables[2].ops.single['op'], 'send');
  });

  test('void fence: a poll saw the table re-seated; the old ticket voids nothing', () async {
    seatVisit(41);
    final old = (await store.refresh(catalog)).onTables[5]!;
    seatVisit(42);
    await store.refresh(catalog);

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: old.id),
      throwsA(isA<ParkedTicketChanged>()),
    );
    expect(api.voids, isEmpty);
  });

  test('void fence: restarted offline, then the platform shows another visit', () async {
    final disk = MemoryPendingOps();
    PlatformParkedStore make() => PlatformParkedStore(
      api: api, local: local, taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2, queue: disk,
    );
    final first = make();
    seatVisit(41);
    final seated = (await first.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await first.save(withRound(seated, coffee), expectedVersion: 3);

    final restarted = make();
    await restarted.refresh(catalog);
    api.checkReply = CloudReply(status: 200, body: visitCheck(42));

    await expectLater(
      restarted.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-11'),
      throwsA(isA<ParkedTicketChanged>()),
    );
    expect(api.voids, isEmpty);
    expect(restarted.current.pendingOps, greaterThan(0), reason: 'queue kept');
  });

  test('void fence: the visit closed and nobody sat down; not "voided here"', () async {
    seatVisit(41);
    final seated = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await store.save(withRound(seated, coffee), expectedVersion: 3);
    api.checkReply = CloudReply(status: 200, body: {...check(version: 0, lines: const []), 'visit_id': null});

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: seated.id),
      throwsA(isA<ParkedTicketChanged>()),
    );
    expect(api.voids, isEmpty);
  });

  test('void fence: the matching visit is voided, and says which', () async {
    seatVisit(41);
    final seated = (await store.refresh(catalog)).onTables[5]!;

    expect(await store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: seated.id), 1);
    expect(api.voids.single['visit_id'], 41);
  });

  // ------------------------------- XORD-069 / 070 / 071 (the tracker's checks)

  PlatformParkedStore storeOn(PendingOpsStore disk) => PlatformParkedStore(
    api: api, local: local, taxConfig: () => const TaxConfig(),
    actingUserId: () => 7, currency: 'EGP', exponent: 2, queue: disk,
  );

  test('XORD-069: a replay whose answer is lost keeps a later edit apart, across a restart', () async {
    // Queued while the till really was offline: nothing left the building.
    final disk = MemoryPendingOps();
    final first = storeOn(disk);
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await first.save(draftTicket(2), expectedVersion: null);

    // Back online for a moment: the replay reaches the platform, which applies
    // it, and the answer is lost on the way back.
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    await first.refresh(catalog);

    // Restarted, still offline, and the cashier makes it three coffees.
    api.opsReply = (_) => const CloudReply.offline();
    final restarted = storeOn(disk);
    await restarted.save(draftTicket(3), expectedVersion: 0);
    api.sentOps.clear();

    // The platform has the add (as d9, qty 2) and answers its replay duplicate.
    final landed = {...check(version: 1, lines: [
      {'key': 'd9', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'stage': 'draft', 'modifier_ids': <int>[]},
    ]), 'visit_id': 3};
    api.opsReply = (_) => CloudReply(status: 200, body: landed);
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await restarted.refresh(catalog);

    final edit = (api.sentOps.last['ops'] as List).cast<Map>().single;
    expect(edit['op'], 'qty', reason: 'the +1 was folded into an add the platform calls duplicate');
    expect(edit['line'], 'd9');
    expect(edit['delta'], 1);
    expect(restarted.current.pendingOps, 0);
  });

  test('XORD-069: a ticket thrown away after a lost answer takes its drafts back off the platform', () async {
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);

    // The cashier throws the ticket away, still offline.
    await store.remove(tableId: 5, transactionId: 'x', expectedVersion: 0);
    api.sentOps.clear();

    // The first request had landed: two coffees sit on the platform as d9.
    final landed = {...check(version: 1, lines: [
      {'key': 'd9', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'stage': 'draft', 'modifier_ids': <int>[]},
    ]), 'visit_id': 3};
    api.opsReply = (_) => CloudReply(status: 200, body: landed);
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    final last = (api.sentOps.last['ops'] as List).cast<Map>().single;
    expect(last['op'], 'qty', reason: 'dropping the queue left the drafts on the platform');
    expect(last['line'], 'd9');
    expect(last['delta'], -2);
    expect(store.current.pendingOps, 0);
  });

  test('XORD-069: a ticket thrown away whose queue was never sent leaves nothing to replay', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);

    await store.remove(tableId: 5, transactionId: 'x', expectedVersion: 0);

    expect(store.current.pendingOps, 0);
  });

  test('XORD-069: a table seated here whose replay answer was lost is not voided here alone', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(2), expectedVersion: null);
    // The replay may have seated the table on the platform.
    api.opsReply = (_) => const CloudReply.offline(maybeDelivered: true);
    await store.refresh(catalog);
    api.checkReply = const CloudReply.offline();

    await expectLater(
      store.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-13'),
      throwsA(isA<TableVoidFailed>().having((e) => e.offline, 'offline', isTrue)),
    );
    expect(store.current.pendingOps, 2, reason: 'the queue is kept');
  });

  test('XORD-070: one table refused 403 on replay does not stop the others, and is named', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await store.save(draftTicket(1), expectedVersion: null);
    await store.save(
      Ticket(id: 'y', orderType: OrderType.dineIn, tableId: 6, tableLabel: 'T6', lines: [TicketLine(product: coffee, quantity: 1)]),
      expectedVersion: null,
    );
    api.sentOps.clear();

    final replayed = <int>[];
    var toT6 = false;
    api.opsReply = (req) {
      final ops = (req['ops'] as List).cast<Map>();
      // Table 5's queue starts with its guests op; table 6 has none.
      if (ops.first['op'] == 'guests') {
        return const CloudReply(status: 403, body: {'code': 'POS_CAPABILITY_MISSING'});
      }
      toT6 = true;
      replayed.add(ops.length);
      return CloudReply(status: 200, body: {...check(version: 1, lines: const []), 'table_id': 6});
    };
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    expect(toT6, isTrue, reason: 'table 6 replayed in the same refresh');
    expect(store.current.pendingTables, 0, reason: 'nothing held for ever');
    expect(store.current.conflictTables, ['T5'], reason: 'the cashier is told which table');
  });

  test('XORD-071: a queue from an older build (no saved check) is never voided here alone offline', () async {
    // A file written before the queue kept the platform's check: only its
    // version says the table was on the platform when the edit was made.
    final disk = MemoryPendingOps([
      PendingTable(tableId: 5, baseVersion: 3, actingUserId: 7, tableLabel: 'T5', ops: [
        {'client_op_id': 'a1', 'op': 'add', 'product_id': 1, 'qty': 1, 'modifier_ids': <int>[]},
        {'client_op_id': 's1', 'op': 'send'},
      ]),
    ]);
    final restarted = storeOn(disk);
    api.floorReply = const CloudReply.offline();
    api.opsReply = (_) => const CloudReply.offline();
    api.checkReply = const CloudReply.offline();
    await restarted.refresh(catalog);

    await expectLater(
      restarted.voidTable(5, reason: 'x', actingUserId: 7, clientOpId: 'v-12'),
      throwsA(isA<TableVoidFailed>().having((e) => e.offline, 'offline', isTrue)),
    );
    expect(api.voids, isEmpty);
    expect(restarted.current.pendingOps, 2, reason: 'the queue is kept');
  });

  test('XORD-071: restarted offline, the floor still shows the platform\'s rounds under the queued one', () async {
    final disk = MemoryPendingOps();
    final first = storeOn(disk);
    seatVisit(41);
    final seated = (await first.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();
    await first.save(withRound(seated, coffee), expectedVersion: 3);

    final floor = await storeOn(disk).refresh(catalog);

    final lines = floor.onTables[5]!.lines;
    expect(
      lines.where((l) => l.roundNumber == 1 && l.quantity == 2),
      hasLength(1),
      reason: 'the platform\'s two coffees of round 1',
    );
    expect(lines.where((l) => l.roundNumber == 2), hasLength(1), reason: 'the queued round');
  });
}
