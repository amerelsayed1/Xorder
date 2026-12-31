import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/table_mover.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart';
import 'package:xorder_pos_test_support/fakes.dart';

class _Check {
  _Check(this.visit);
  final int visit;
  int version = 3;
  int guests = 2;
  final lines = <Map<String, Object?>>[];
}

/// The platform's tables, with POS-BE-040's rules: one visit per table, moved
/// whole, refused on a taken table or an older version, and answered the same
/// way again for the same `client_op_id`.
class _Platform implements TableChecksApi, TableMoveApi {
  final tables = <int, _Check>{};
  final moves = <Map<String, Object?>>[];
  final _done = <Object?>{};
  bool offline = false;
  int loseAnswers = 0;
  Completer<void>? holdFloor;
  Completer<void>? holdMove;

  /// An `add` of this many is one the platform will not take.
  int? refuseQty;
  CloudReply? refuse;
  int _key = 0;

  Map<String, Object?> body(int id) {
    final c = tables[id];
    return {
      'table_id': id, 'table_label': 'T$id', 'visit_id': c?.visit, 'version': c?.version ?? 0,
      'rounds_sent': 1, 'guests': ?c?.guests,
      'lines': [for (final l in c?.lines ?? const <Map<String, Object?>>[]) {...l}],
    };
  }

  void add(int table, int qty, {required bool sent}) => tables[table]!.lines.add({
    'key': 'k${_key++}', 'product_id': 1, 'name': {'en': 'Coffee'}, 'modifier_ids': <int>[], 'qty': qty,
    'unit_price_minor': 1000, 'stage': sent ? 'sent' : 'draft', if (sent) 'round': 1,
  });

  CloudReply _conflict(String code, int table) =>
      CloudReply(status: 409, body: {'code': code, 'check': body(table)});

  @override
  Future<CloudReply> floor({String? etag}) async {
    final reply = _floor();
    await holdFloor?.future;
    return reply;
  }

  CloudReply _floor() => offline
      ? const CloudReply.offline()
      : CloudReply(status: 200, body: {
          'tables': [
            for (final MapEntry(:key, :value) in tables.entries)
              {'id': key, 'state': 'open', 'version': value.version, 'visit_id': value.visit, 'seated_at': '2026-12-29T18:00:00Z'},
          ],
        });

  @override
  Future<CloudReply> check(int id) async =>
      offline ? const CloudReply.offline() : CloudReply(status: 200, body: body(id));

  @override
  Future<CloudReply> ops(int id, Map<String, Object?> request) async {
    if (offline) return const CloudReply.offline();
    final c = tables[id] ??= _Check(50 + id)..version = 0;
    if (request['base_version'] != c.version) return _conflict('CHECK_CHANGED', id);
    if ((request['ops']! as List).cast<Map>().any((o) => o['op'] == 'add' && o['qty'] == refuseQty)) {
      return const CloudReply(status: 422, body: {'code': 'REFUSED', 'reason': 'unavailable'});
    }
    for (final op in (request['ops']! as List).cast<Map>()) {
      if (op['op'] == 'add') add(id, op['qty']! as int, sent: false);
      if (op['op'] == 'guests') c.guests = op['guests']! as int;
      if (op['op'] == 'remove') c.lines.removeWhere((l) => l['key'] == op['line']);
      if (op['op'] == 'send') {
        for (final l in c.lines) {
          l
            ..['stage'] = 'sent'
            ..['round'] = 1;
        }
      }
    }
    c.version++;
    return CloudReply(status: 200, body: body(id));
  }

  @override
  Future<CloudReply> voidTable(int id, Map<String, Object?> request) async => throw UnimplementedError();

  @override
  Future<CloudReply> moveTable(int id, Map<String, Object?> request) async {
    if (offline) return const CloudReply.offline();
    moves.add(request);
    await holdMove?.future;
    if (refuse != null) return refuse!;
    final to = request['to_table_id']! as int;
    if (_done.contains(request['client_op_id'])) {
      if (loseAnswers > 0) {
        loseAnswers--;
        return const CloudReply(status: 504, body: {});
      }
      return CloudReply(status: 200, body: {...body(to), 'result': 'duplicate'});
    }
    final c = tables[id];
    if (c == null) return _conflict('ALREADY_CLOSED', id);
    if (c.visit != request['visit_id']) return _conflict('VISIT_CLOSED', id);
    if (c.version != request['base_version']) return _conflict('CHECK_CHANGED', id);
    if (tables.containsKey(to)) return _conflict('TABLE_TAKEN', id);
    tables[to] = tables.remove(id)!..version += 1;
    _done.add(request['client_op_id']);
    if (loseAnswers > 0) {
      loseAnswers--;
      return const CloudReply.offline(maybeDelivered: true);
    }
    return CloudReply(status: 200, body: {...body(to), 'result': 'applied'});
  }
}

/// The platform before POS-BE-040.
class _OldPlatform implements TableChecksApi {
  _OldPlatform(this.inner);
  final _Platform inner;
  @override
  Future<CloudReply> floor({String? etag}) => inner.floor(etag: etag);
  @override
  Future<CloudReply> check(int id) => inner.check(id);
  @override
  Future<CloudReply> ops(int id, Map<String, Object?> request) => inner.ops(id, request);
  @override
  Future<CloudReply> voidTable(int id, Map<String, Object?> request) => inner.voidTable(id, request);
}

/// XORD-160: "Change table" on a cloud till moved an order already sent on the
/// till only, and the next read of the floor put it back.
void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  final catalog = Catalog(
    categories: const [], products: [coffee], modifierGroups: const [], syncedAt: DateTime(2026),
  );
  const t6 = DiningTable(id: 6, label: 'T6', seats: 8);
  const t7 = DiningTable(id: 7, label: 'T7', seats: 4);

  late _Platform platform;
  late ProviderContainer till;

  OpenTicketsController floor() => till.read(openTicketsProvider.notifier);
  int units(Ticket t) => t.lines.fold(0, (n, l) => n + l.quantity);
  Ticket bill() => till.read(ticketProvider);
  Future<TableMove> moveTo(DiningTable t) => till.read(ticketProvider.notifier).moveTo(t);

  Future<void> start({TableChecksApi Function(_Platform)? api}) async {
    platform = _Platform()..tables[5] = _Check(90);
    platform.add(5, 1, sent: true);
    till = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        catalogProvider.overrideWith((ref) async => catalog),
        parkedStoreProvider.overrideWithValue(PlatformParkedStore(
          api: api?.call(platform) ?? platform, local: _NoLocal(), taxConfig: () => const TaxConfig(),
          actingUserId: () => 7, currency: 'EGP', exponent: 2,
        )),
      ],
    );
    addTearDown(till.dispose);
    await floor().refresh();
    till.read(ticketProvider.notifier).adopt(floor().at(5)!);
  }

  test('the order moves, and is still at the new table after the floor is read again', () async {
    await start();
    final before = bill();

    expect(await moveTo(t6), TableMove.moved);
    for (var read = 0; read < 2; read++) {
      expect((bill().tableId, bill().tableLabel, bill().guestCount), (6, 'T6', 2));
      expect(bill().id, before.id, reason: 'still the same sale');
      expect(floor().at(5), isNull);
      expect(floor().at(6)!.id, before.id);
      expect(floor().isGone(bill()), isFalse);
      expect(floor().changeTo(bill()), isNull);
      await floor().refresh();
    }
    expect(floor().at(6)!.seatedAt, DateTime.utc(2026, 12, 29, 18));
    expect(platform.moves.single, containsPair('acting_user_id', 7));
  });

  test('an item not saved yet stays on the bill, and is saved at the new table', () async {
    await start();
    till.read(ticketProvider.notifier).addProduct(coffee, quantity: 2);

    expect(await moveTo(t6), TableMove.moved);
    await floor().refresh();
    expect(units(bill()), 3);

    expect(await floor().park(bill()), ParkOutcome.parked);
    expect(platform.tables.keys, [6]);
    expect(platform.tables[6]!.lines.map((l) => l['qty']), [1, 2]);
    expect(platform.tables[6]!.guests, 2, reason: 'the party did not grow to the table\'s seats');
  });

  test('it can be moved again, and back', () async {
    await start();
    expect(await moveTo(t6), TableMove.moved);
    expect(await moveTo(t7), TableMove.moved);
    expect(await moveTo(const DiningTable(id: 5, label: 'T5', seats: 2)), TableMove.moved);
    await floor().refresh();
    expect(platform.tables.keys, [5]);
    expect(floor().at(5)!.id, bill().id);
  });

  test('new guests at the old table get a bill of their own', () async {
    await start();
    await moveTo(t6);
    platform.tables[5] = _Check(91);
    platform.add(5, 4, sent: true);
    await floor().refresh();

    expect(floor().at(5)!.id, isNot(bill().id));
    expect(units(floor().at(5)!), 4);
    expect(units(floor().at(6)!), 1);
  });

  test('a table taken since the floor was read is refused, and nothing moves', () async {
    await start();
    platform.tables[6] = _Check(77);
    platform.add(6, 1, sent: true);

    expect(await moveTo(t6), TableMove.taken);
    expect(bill().tableId, 5);
    await floor().refresh();
    expect(floor().at(5)!.id, bill().id);
    expect(floor().changeTo(bill()), isNull, reason: 'the bill is as it was');
  });

  test('a bill changed on another device is refused before it moves', () async {
    await start();
    platform.add(5, 2, sent: true);
    platform.tables[5]!.version++;

    expect(await moveTo(t6), TableMove.changedElsewhere);
    await floor().refresh();
    expect(await moveTo(t6), TableMove.changedElsewhere);
    expect(platform.tables.keys, [5]);
    expect(bill().tableId, 5);
  });

  test('offline it stays where it is, and moves once the platform is back', () async {
    await start();
    platform.offline = true;
    expect(await moveTo(t6), TableMove.offline);
    await floor().refresh();
    expect((bill().tableId, floor().at(5)!.id), (5, bill().id));

    platform.offline = false;
    expect(await moveTo(t6), TableMove.moved);
    expect(platform.tables.keys, [6]);
  });

  test('a round still waiting to go is sent before the table moves', () async {
    await start();
    platform.offline = true;
    till.read(ticketProvider.notifier).addProduct(coffee, quantity: 2);
    till.read(ticketProvider.notifier).sendRound();
    expect(await floor().park(bill()), ParkOutcome.parked);
    expect(await moveTo(t6), TableMove.offline);

    platform.offline = false;
    expect(await moveTo(t6), TableMove.moved);
    await floor().refresh();
    expect(platform.tables[6]!.lines.map((l) => l['qty']), [1, 2]);
    expect(platform.tables.keys, [6]);
  });

  test('a lost answer is asked for again under the same id', () async {
    await start();
    platform.loseAnswers = 1;
    expect(await moveTo(t6), TableMove.moved);
    expect(platform.moves, hasLength(2));
    expect(platform.moves[0]['client_op_id'], platform.moves[1]['client_op_id']);
    expect(platform.tables.keys, [6]);
  });

  test('when the second answer is lost too, it does not claim the order stayed', () async {
    await start();
    platform.loseAnswers = 2;
    expect(await moveTo(t6), TableMove.unknown);

    // Asked again before the floor was read: the same move, not another.
    expect(await moveTo(t6), TableMove.moved);
    expect(platform.moves.map((m) => m['client_op_id']).toSet(), hasLength(1));
    await floor().refresh();
    expect(floor().at(6)!.id, bill().id);
  });

  test('a floor asked for before the move and answered after it changes nothing', () async {
    await start();
    platform.holdFloor = Completer();
    final reading = floor().refresh();
    await Future<void>.delayed(Duration.zero);
    expect(await moveTo(t6), TableMove.moved);
    platform.holdFloor!.complete();
    await reading;
    platform.holdFloor = null;
    expect(floor().at(6)!.id, bill().id);

    platform.offline = true;
    await floor().refresh();
    expect((floor().at(5), floor().at(6)!.id), (null, bill().id), reason: 'nor in an outage');
    platform.offline = false;
    await floor().refresh();
    expect(floor().at(6)!.id, bill().id);
    expect(floor().isGone(bill()), isFalse);
  });

  test('an item the platform refuses on the way is shown to the cashier before anything moves', () async {
    await start();
    platform.offline = true;
    till.read(ticketProvider.notifier)
      ..addProduct(coffee, quantity: 2)
      ..sendRound();
    expect(await floor().park(bill()), ParkOutcome.parked);

    platform
      ..offline = false
      ..refuseQty = 2;
    expect(await moveTo(t6), TableMove.changedElsewhere);
    expect(platform.moves, isEmpty);
    await floor().refresh();
    expect(units(floor().at(5)!), 1);
    expect(floor().changeTo(bill()), isNotNull, reason: 'the bill on screen is known to be out of date');
  });

  test('a second tap is the same move, and a bill opened meanwhile is left alone', () async {
    await start();
    platform.tables[8] = _Check(95);
    platform.add(8, 3, sent: true);
    await floor().refresh();
    platform.holdMove = Completer();
    final first = moveTo(t6);
    final second = moveTo(t6);
    await Future<void>.delayed(Duration.zero);
    till.read(ticketProvider.notifier).adopt(floor().at(8)!);
    platform.holdMove!.complete();

    expect([await first, await second], [TableMove.moved, TableMove.moved]);
    expect(platform.moves, hasLength(1));
    expect((bill().tableId, units(bill())), (8, 3));
    expect(units(floor().at(6)!), 1);
  });

  for (final (name, api, reply) in [
    ('a platform without the call', _OldPlatform.new as TableChecksApi Function(_Platform)?, null),
    ('a platform that answers 404', null, const CloudReply(status: 404, body: {})),
    ('a cashier who may not', null, const CloudReply(status: 403, body: {'code': 'POS_CAPABILITY_MISSING'})),
  ]) {
    test('$name: refused, and the order stays on its table', () async {
      await start(api: api);
      platform.refuse = reply;
      expect(await moveTo(t6), TableMove.refused);
      await floor().refresh();
      expect((bill().tableId, floor().at(5)!.id, floor().at(6)), (5, bill().id, null));
    });
  }

  test('an order with nothing sent moves as before, without the platform', () async {
    await start();
    till.read(ticketProvider.notifier)
      ..reset()
      ..attachTable(t7)
      ..addProduct(coffee);
    expect(floor().heldElsewhere(bill()), isFalse);
    expect(await moveTo(t6), TableMove.moved);
    expect(platform.moves, isEmpty);
    expect(await floor().park(bill()), ParkOutcome.parked);
    expect(platform.tables.keys, [5, 6]);
  });
  // XORD-197: saved on its table before it moved, the order kept that table's
  // visit and could not be saved at the new one.
  group('an order saved on its table, with nothing sent', () {
    Future<Ticket> saved() async {
      await start();
      till.read(ticketProvider.notifier)
        ..reset()
        ..attachTable(t7)
        ..addProduct(coffee);
      expect(await floor().park(bill()), ParkOutcome.parked);
      expect(platform.tables[7]!.lines, hasLength(1));
      expect(floor().heldElsewhere(bill()), isFalse);
      return bill();
    }

    test('moves, and is saved at the new table', () async {
      final before = await saved();

      expect(await moveTo(t6), TableMove.moved);
      expect(platform.moves, isEmpty, reason: 'nothing sent: the till moves it itself');
      expect(await floor().park(bill()), ParkOutcome.parked);

      expect(bill().id, before.id, reason: 'still the same sale');
      expect(platform.tables[6]!.lines.map((l) => l['qty']), [1]);
      expect(platform.tables[7]!.lines, isEmpty, reason: 'nothing left behind on the old table');
      expect(floor().at(6)!.id, before.id);
      expect(floor().at(7), isNull);
    });

    test('is saved at the new table after the floor is read again, and again after that', () async {
      await saved();

      expect(await moveTo(t6), TableMove.moved);
      await floor().refresh();
      expect((bill().tableId, units(bill())), (6, 1));
      expect(await floor().park(bill()), ParkOutcome.parked);

      await floor().refresh();
      expect(await floor().park(bill()), ParkOutcome.parked);
      expect(platform.tables[6]!.lines.map((l) => l['qty']), [1]);
      expect(floor().at(7), isNull);
    });

    // What paying does first (`PlatformSettlingOrders.submit`): refused here,
    // the payment window said the table did not match the bill.
    test('is sent whole at the new table, as paying it needs', () async {
      await saved();
      expect(await moveTo(t6), TableMove.moved);

      final store = till.read(parkedStoreProvider)! as PlatformParkedStore;
      final version = await store.sendAll(bill(), expectedVersion: floor().versionToPay(bill()));

      expect(version, platform.tables[6]!.version);
      expect(platform.tables[6]!.lines.map((l) => l['stage']), ['sent']);
      expect(platform.tables[7]!.lines, isEmpty);
    });

    test('moved onto a table other guests took meanwhile, it is refused there', () async {
      await saved();
      expect(await moveTo(t6), TableMove.moved);
      // Seated on the platform by another device before this till saved.
      platform.tables[6] = _Check(77);
      platform.add(6, 4, sent: true);

      expect(await floor().park(bill()), ParkOutcome.changedElsewhere);
      expect(platform.tables[6]!.lines.map((l) => l['qty']), [4], reason: 'their bill is untouched');
    });
  });
}

class _NoLocal implements ParkedStore {
  @override
  Future<ParkedFloor> load(Catalog c) async => const ParkedFloor();
  @override
  Future<ParkedFloor> refresh(Catalog c) async => const ParkedFloor();
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async => 1;
  @override
  Future<void> remove({int? tableId, required String transactionId, int? expectedVersion}) async {}
}
