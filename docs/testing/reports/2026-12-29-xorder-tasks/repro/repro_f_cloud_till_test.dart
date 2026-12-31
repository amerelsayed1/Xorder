// F, the cloud till's tables. GREEN MEANS THE BEHAVIOUR DESCRIBED IS REPRODUCED.
// Run: copy to apps/xorder_pos_cloud/test/data/zz_repro_f_cloud_till_test.dart,
// `flutter test` that file, delete the copy. Fakes are taken from
// platform_parked_store_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/floor_overlay.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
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
        'visit_id': 90, 'table_id': 5, 'table_label': 'T5', 'version': version, 'rounds_sent': 1, 'guests': 2,
        'lines': lines ?? [
          {'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 2, 'unit_price_minor': 1000, 'total_minor': 2000, 'stage': 'sent', 'round': 1},
        ],
      };

  void seat({int version = 3, List<Map<String, Object?>>? lines}) {
    api.floorReply = CloudReply(
      status: 200, body: {'tables': [{'id': 5, 'state': 'open', 'version': version, 'visit_id': 90, 'seated_at': '2026-12-29T18:00:00Z'}]}, etag: '"a"',
    );
    api.checks[5] = check(version: version, lines: lines);
  }

  test('F-9 moving a sent platform table on the cloud till: the new table is refused, the old one keeps the order', () async {
    seat();
    api.opsReply = (_) => CloudReply(status: 200, body: {...check(version: 1), 'table_id': 6, 'visit_id': 91});
    final ticket = (await store.refresh(catalog)).onTables[5]!;
    // What TicketNotifier.moveTo does: release the old table, seat the new one, then park.
    await store.remove(tableId: 5, transactionId: ticket.id, expectedVersion: 3);
    expect(api.voids, isEmpty);
    expect(api.sentOps, isEmpty, reason: 'the platform was told nothing about the move');
    final moved = TicketEngine.attachTable(ticket, 6, 'T6');
    await expectLater(store.save(moved), throwsA(isA<ParkedTicketChanged>()));
    final floor = await store.refresh(catalog);
    expect(floor.onTables.keys, [5], reason: 'the order is back on the table it was moved from');
  });

  test('F-10 a cloud table has a seated time but no last-order time, so "quiet" counts from seating', () async {
    seat();
    final ticket = (await store.refresh(catalog)).onTables[5]!;
    expect(ticket.seatedAt, isNotNull);
    expect(ticket.lastSentAt, isNull);
    const t5 = DiningTable(id: 5, label: 'T5', seats: 2);
    final tile = overlayOpenTickets(const [t5], {5: ticket}).single;
    expect(attentionFor(tile, ticket.seatedAt!.add(const Duration(minutes: 30))), TableAttention.quiet,
        reason: 'whenever its last round went');
  });

  test('F-11 the diner asked for the bill: the cloud till floor does not show it', () async {
    seat();
    api.floorReply = CloudReply(status: 200, body: {'tables': [{'id': 5, 'state': 'bill_asked', 'version': 3, 'visit_id': 90}]}, etag: '"b"');
    final ticket = (await store.refresh(catalog)).onTables[5]!;
    const t5 = DiningTable(id: 5, label: 'T5', seats: 2);
    expect(overlayOpenTickets(const [t5], {5: ticket}).single.state, TableState.open);
  });
}
