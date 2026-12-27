// XORD-149: custom amounts on platform table checks (POS-BE-034 amendment
// 2026-12-27). Harness copied from platform_parked_store_test.dart.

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
  late PlatformParkedStore store;

  setUp(() {
    api = _Api();
    store = PlatformParkedStore(
      api: api, local: _Local(), taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2,
    );
  });

  void seat(List<Map<String, Object?>> lines, {int version = 3}) {
    api.floorReply = CloudReply(
      status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': version}]}, etag: '"a"',
    );
    api.checks[5] = {
      'table_id': 5, 'table_label': 'Table 10', 'version': version, 'rounds_sent': 1, 'lines': lines,
    };
  }

  Product custom(int id, String name, int minor) =>
      Product.openPrice(id: id, name: name, price: Money(minor));

  // XORD-149: Table 10 — a custom amount went out as `product_id: -1` and the
  // platform refused it (`unknown_product`).
  test('a custom amount goes out as a custom block, never a made-up product id', () async {
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 1, 'lines': []});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5,
      lines: [
        TicketLine(product: coffee, quantity: 1),
        TicketLine(product: custom(-1, 'Custom amount', 25000), quantity: 3),
      ],
    );

    await store.save(ticket, expectedVersion: null);

    final adds = ((api.sentOps.single['ops']) as List).cast<Map>().where((o) => o['op'] == 'add').toList();
    expect(adds, hasLength(2));
    expect(adds[0]['product_id'], 1);
    expect(adds[1].containsKey('product_id'), isFalse);
    expect(adds[1]['custom'], {'name': 'Custom amount', 'unit_price_minor': 25000});
    expect(adds[1]['qty'], 3);
  });

  test('a custom draft the platform holds is read back, priced and kept', () async {
    seat([
      {'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1, 'unit_price_minor': 1000, 'total_minor': 1000, 'stage': 'sent', 'round': 1},
      {
        'key': 'dabc', 'product_id': null, 'custom': {'name': 'Corkage', 'unit_price_minor': 2500},
        'name': {'en': 'Corkage', 'ar': 'Corkage'}, 'qty': 2, 'unit_price_minor': 2500, 'total_minor': 5000,
        'stage': 'draft', 'modifier_ids': <int>[],
      },
    ]);

    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(ticket.lines, hasLength(2), reason: 'the custom line is not dropped');
    final line = ticket.lines[1];
    expect(line.product.isOpenPrice, isTrue);
    expect(line.product.id, isNegative);
    expect(line.product.nameEn, 'Corkage');
    expect(line.quantity, 2);
    expect(line.stage, LineStage.draft);
    expect(line.id, 'p:dabc');
    expect(ticket.totals.subtotal.minor, 6000);
  });

  test('a sent custom line (no product, no custom block) is read at its frozen price', () async {
    seat([
      {'key': 's9', 'product_id': null, 'name': {'en': 'Custom amount', 'ar': 'Custom amount'}, 'qty': 3, 'unit_price_minor': 25000, 'total_minor': 75000, 'stage': 'sent', 'round': 1},
    ]);

    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(ticket.lines.single.stage, LineStage.sent);
    expect(ticket.lines.single.product.nameEn, 'Custom amount');
    expect(ticket.totals.subtotal.minor, 75000);
  });

  test('a custom draft edited here is a qty delta, matched by name and price', () async {
    seat([
      {
        'key': 'dabc', 'product_id': null, 'custom': {'name': 'Corkage', 'unit_price_minor': 2500},
        'name': {'en': 'Corkage'}, 'qty': 2, 'unit_price_minor': 2500, 'total_minor': 5000,
        'stage': 'draft', 'modifier_ids': <int>[],
      },
    ]);
    final read = (await store.refresh(catalog)).onTables[5]!;
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 4, 'lines': []});

    // A ticket the cashier built here: its own negative id, the same line.
    final mine = Ticket(
      id: read.id, orderType: OrderType.dineIn, tableId: 5,
      lines: [TicketLine(product: custom(-7, 'Corkage', 2500), quantity: 3)],
    );
    await store.save(mine, expectedVersion: 3);

    final ops = ((api.sentOps.single['ops']) as List).cast<Map>();
    expect(ops.single['op'], 'qty', reason: 'matched by name and price, not by the made-up id');
    expect(ops.single['line'], 'dabc');
    expect(ops.single['delta'], 1);
  });

  test('two custom amounts at different prices stay two lines', () async {
    api.opsReply = (_) => CloudReply(status: 200, body: {'version': 1, 'lines': []});
    final ticket = Ticket(
      id: 'x', orderType: OrderType.dineIn, tableId: 5,
      lines: [
        TicketLine(product: custom(-1, 'Cake', 1000), quantity: 1),
        TicketLine(product: custom(-2, 'Cake', 1500), quantity: 1),
      ],
    );

    await store.save(ticket, expectedVersion: null);

    final adds = ((api.sentOps.single['ops']) as List).cast<Map>().where((o) => o['op'] == 'add').toList();
    expect(adds.map((o) => (o['custom'] as Map)['unit_price_minor']), [1000, 1500]);
  });

  Ticket corkage(int qty) => Ticket(
        id: 'x', orderType: OrderType.dineIn, tableId: 5,
        lines: [TicketLine(product: custom(-1, 'Corkage', 2500), quantity: qty)],
      );

  test('offline, a custom amount is queued, shown on the floor, and replayed as custom', () async {
    api.opsReply = (_) => const CloudReply.offline();
    api.floorReply = const CloudReply.offline();

    await store.save(corkage(2), expectedVersion: null);
    // A later edit folds into the queued add (matched by name and price).
    await store.save(corkage(3), expectedVersion: 0);

    final floor = await store.refresh(catalog);
    final shown = floor.onTables[5]!.lines.single;
    expect(shown.product.nameEn, 'Corkage');
    expect(shown.product.isOpenPrice, isTrue);
    expect(shown.quantity, 3);
    expect(floor.onTables[5]!.totals.subtotal.minor, 7500);

    api.sentOps.clear();
    api.opsReply = (_) => CloudReply(status: 200, body: {'table_id': 5, 'version': 1, 'lines': []});
    api.floorReply = CloudReply(status: 200, body: {'tables': []});
    await store.refresh(catalog);

    final adds = (api.sentOps.single['ops'] as List).cast<Map>().where((o) => o['op'] == 'add').toList();
    expect(adds.single['custom'], {'name': 'Corkage', 'unit_price_minor': 2500});
    expect(adds.single['qty'], 3);
    expect(adds.single.containsKey('product_id'), isFalse);
    expect(store.current.pendingOps, 0);
  });

  test('a custom amount the platform refuses (no pos.price_override) fails the save, never shows as saved', () async {
    api.opsReply = (_) => const CloudReply(
          status: 403,
          body: {'code': 'POS_CAPABILITY_MISSING', 'details': {'capability': 'pos.price_override'}},
        );

    await expectLater(store.save(corkage(1), expectedVersion: null), throwsA(isA<StateError>()));
    expect(store.current.pendingOps, 0, reason: 'not queued to be lost later');
  });

  test('a discount on a sent custom line is read back onto that line', () async {
    seat([
      {'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1, 'unit_price_minor': 1000, 'total_minor': 1000, 'stage': 'sent', 'round': 1},
      {
        'key': 's9', 'product_id': null, 'name': {'en': 'Cake'}, 'qty': 1, 'unit_price_minor': 2000, 'total_minor': 1800,
        'stage': 'sent', 'round': 1, 'discount': {'name': 'Ten', 'percent_bp': 1000, 'applied_minor': 200},
      },
    ]);

    final first = (await store.refresh(catalog)).onTables[5]!;
    api.floorReply = CloudReply(status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': 4}]}, etag: '"b"');
    final second = (await store.refresh(catalog)).onTables[5]!;

    for (final t in [first, second]) {
      expect(t.discountOn(t.lines[1])?.amount.minor, 200);
      expect(t.discountOn(t.lines[0]), isNull);
      expect(t.totals.discount.minor, 200);
    }
  });
}
