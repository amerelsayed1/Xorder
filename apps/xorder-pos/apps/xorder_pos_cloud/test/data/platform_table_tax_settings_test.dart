// XORD-151: a platform table priced with the tax settings the till had on
// its first floor read (the device default, before the platform's had
// loaded), kept while the floor answered 304. Harness copied from
// platform_parked_store_test.dart.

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
  final water = Product(id: 33, categoryId: 1, nameEn: 'Water', price: const Money(1500));
  final grill = Product(id: 40, categoryId: 1, nameEn: 'Grill', price: const Money(135000));
  final catalog = Catalog(categories: const [], products: [water, grill], modifierGroups: const [], syncedAt: DateTime(2026));

  // What the platform charges: 12% service on dine-in, 14% VAT included.
  const platform = TaxConfig(source: TaxSource.server, taxMode: TaxMode.inclusive);

  late _Api api;
  late PlatformParkedStore store;
  late TaxConfig current;

  setUp(() {
    api = _Api();
    current = const TaxConfig(); // the device default, before the platform's load
    store = PlatformParkedStore(
      api: api, local: _Local(), taxConfig: () => current,
      actingUserId: () => 7, currency: 'EGP', exponent: 2,
    );
    api.floorReply = CloudReply(
      status: 200, body: {'tables': [{'id': 26, 'state': 'open', 'version': 2}]}, etag: '"a"',
    );
    api.checks[26] = {
      'table_id': 26, 'table_label': 'Table 10', 'version': 2, 'rounds_sent': 1, 'lines': [
        {'key': 's46', 'product_id': 33, 'name': {'en': 'Water'}, 'qty': 1, 'unit_price_minor': 1500, 'total_minor': 1500, 'stage': 'sent', 'round': 1},
        {'key': 's47', 'product_id': 40, 'name': {'en': 'Grill'}, 'qty': 1, 'unit_price_minor': 135000, 'total_minor': 135000, 'stage': 'sent', 'round': 1},
      ],
    };
  });

  test('settings that load after the first floor read reach a table on an unchanged (304) floor', () async {
    final first = (await store.refresh(catalog)).onTables[26]!;
    expect(first.totals.total.minor, 174283, reason: 'the default: VAT on top');

    current = platform;
    api.floorReply = const CloudReply(status: 304, body: {});
    final again = (await store.refresh(catalog)).onTables[26]!;

    expect(again.taxConfig, platform);
    expect(again.totals.total.minor, 152880, reason: "the platform's settle total for Table 10");
  });

  test('and offline, the last tables seen are priced with the current settings too', () async {
    await store.refresh(catalog);

    current = platform;
    api.floorReply = const CloudReply.offline();
    final offline = (await store.refresh(catalog)).onTables[26]!;

    expect(offline.totals.total.minor, 152880);
  });
}
