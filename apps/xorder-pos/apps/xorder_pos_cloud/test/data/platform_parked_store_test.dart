import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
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

  @override
  Future<CloudReply> check(int tableId) async =>
      CloudReply(status: 200, body: checks[tableId]!);

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async {
    sentOps.add(request);
    return opsReply!(request);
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

  test('an unchanged floor (304) is served from memory, with the etag sent back', () async {
    seat();
    await store.refresh(catalog);
    api.floorReply = const CloudReply.malformed(304);

    final floor = await store.refresh(catalog);

    expect(api.lastEtag, '"a"');
    expect(floor.onTables.keys, [5]);
  });

  test('an outage throws, so the floor already on screen is kept', () async {
    api.floorReply = const CloudReply.offline();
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
}
