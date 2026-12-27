// POS-BE-038 (dine-in-order-review-flag): a diner round the platform flagged
// "needs a check" reaches the till's ticket, and the till clears it.
// Harness copied from platform_table_custom_line_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/round_check_clearer.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart';

class _Api implements TableChecksApi, RoundCheckApi {
  CloudReply floorReply = const CloudReply(status: 200, body: {'tables': []});
  final checks = <int, Map<String, Object?>>{};
  int checkReads = 0;

  @override
  Future<CloudReply> floor({String? etag}) async => floorReply;

  @override
  Future<CloudReply> check(int tableId) async {
    checkReads++;
    return CloudReply(status: 200, body: checks[tableId]!);
  }

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async =>
      throw UnimplementedError();

  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) async =>
      throw UnimplementedError();

  final cleared = <(int, int, Map<String, Object?>)>[];
  CloudReply Function(int tableId)? checkRoundReply;

  @override
  Future<CloudReply> checkRound(int tableId, int round, Map<String, Object?> request) async {
    cleared.add((tableId, round, request));
    return checkRoundReply!(tableId);
  }
}

/// The four POS-BE-034 calls only, as every older fake is.
class _OldApi implements TableChecksApi {
  @override
  Future<CloudReply> floor({String? etag}) async => const CloudReply(status: 200, body: {'tables': []});
  @override
  Future<CloudReply> check(int tableId) async => throw UnimplementedError();
  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async => throw UnimplementedError();
  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) async => throw UnimplementedError();
}

class _Local implements ParkedStore {
  @override
  Future<ParkedFloor> load(Catalog c) async => const ParkedFloor();
  @override
  Future<ParkedFloor> refresh(Catalog c) async => const ParkedFloor();
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async => 1;
  @override
  Future<void> remove({int? tableId, required String transactionId, int? expectedVersion}) async {}
}

void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  final catalog = Catalog(categories: const [], products: [coffee], modifierGroups: const [], syncedAt: DateTime(2026));

  late _Api api;
  late PlatformParkedStore store;
  int? actingUser = 7;

  PlatformParkedStore storeOver(TableChecksApi a) => PlatformParkedStore(
    api: a, local: _Local(), taxConfig: () => const TaxConfig(),
    actingUserId: () => actingUser, currency: 'EGP', exponent: 2,
  );

  setUp(() {
    actingUser = 7;
    api = _Api();
    store = storeOver(api);
  });

  const sent = {
    'key': 's1', 'product_id': 1, 'name': {'en': 'Coffee'}, 'qty': 1,
    'unit_price_minor': 1000, 'total_minor': 1000, 'stage': 'sent', 'round': 1,
  };

  Map<String, Object?> check({List<Map<String, Object?>>? toCheck}) => {
    'table_id': 5, 'table_label': '10', 'version': 3, 'visit_id': 9, 'rounds_sent': 1,
    'lines': [sent],
    'rounds_to_check': ?toCheck,
  };

  void seat({int? floorCount, List<Map<String, Object?>>? toCheck}) {
    api.floorReply = CloudReply(status: 200, etag: '"a"', body: {
      'tables': [
        {'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9, 'rounds_to_check': ?floorCount},
      ],
    });
    api.checks[5] = check(toCheck: toCheck);
  }

  test('a flagged round reaches the ticket with its reasons', () async {
    seat(floorCount: 1, toCheck: [
      {'round': 1, 'reasons': ['off_network', 'no_phone'], 'placed_at': '2026-12-28T10:00:00+02:00'},
    ]);

    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(ticket.roundsToCheck, hasLength(1));
    expect(ticket.roundsToCheck.single.round, 1);
    expect(ticket.roundsToCheck.single.reasons, ['off_network', 'no_phone']);
    expect(ticket.roundsToCheck.single.placedAt, DateTime.utc(2026, 12, 28, 8));
  });

  test('an older platform that sends no key means nothing to check', () async {
    seat();

    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(ticket.roundsToCheck, isEmpty);
  });

  test('malformed entries and unknown codes do not break the read', () async {
    seat(floorCount: 1, toCheck: [
      {'round': 'one'},
      {'round': 2, 'reasons': ['some_future_code', 3]},
    ]);

    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(ticket.roundsToCheck.single.round, 2);
    expect(ticket.roundsToCheck.single.reasons, ['some_future_code']);
  });

  test('a round cleared elsewhere is re-read although the version did not move', () async {
    seat(floorCount: 1, toCheck: [{'round': 1, 'reasons': ['no_phone']}]);
    await store.refresh(catalog);
    expect(api.checkReads, 1);

    // A waiter cleared it: same version, the floor's count drops to none.
    seat(toCheck: null);
    api.floorReply = CloudReply(status: 200, etag: '"b"', body: {
      'tables': [{'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9}],
    });
    final ticket = (await store.refresh(catalog)).onTables[5]!;

    expect(api.checkReads, 2);
    expect(ticket.roundsToCheck, isEmpty);
  });

  test('clearing names the signed-in cashier and returns what is left', () async {
    seat(floorCount: 1, toCheck: [{'round': 1, 'reasons': ['no_phone']}]);
    await store.refresh(catalog);
    api.checkRoundReply = (_) => CloudReply(status: 200, body: check());

    final left = await store.markChecked(5, 1);

    expect(left, isEmpty);
    expect(api.cleared.single.$1, 5);
    expect(api.cleared.single.$2, 1);
    expect(api.cleared.single.$3, {'acting_user_id': 7});

    // The reply is kept: an unchanged floor does not fetch the check again.
    api.floorReply = CloudReply(status: 200, etag: '"c"', body: {
      'tables': [{'id': 5, 'state': 'open', 'version': 3, 'visit_id': 9}],
    });
    await store.refresh(catalog);
    expect(api.checkReads, 1);
  });

  test('offline, a refusal, or nobody signed in: RoundCheckFailed, nothing kept', () async {
    api.checkRoundReply = (_) => const CloudReply.offline();
    await expectLater(store.markChecked(5, 1), throwsA(isA<RoundCheckFailed>().having((e) => e.offline, 'offline', isTrue)));

    api.checkRoundReply = (_) => const CloudReply(status: 404, body: {'code': 'NOT_FOUND'});
    await expectLater(store.markChecked(5, 1), throwsA(isA<RoundCheckFailed>().having((e) => e.offline, 'offline', isFalse)));

    actingUser = null;
    await expectLater(store.markChecked(5, 1), throwsA(isA<RoundCheckFailed>()));
    expect(api.cleared, hasLength(2), reason: 'no request without a cashier');
  });

  test('a store over an api without the call cannot clear, and says so', () async {
    await expectLater(storeOver(_OldApi()).markChecked(5, 1), throwsA(isA<RoundCheckFailed>()));
  });
}
