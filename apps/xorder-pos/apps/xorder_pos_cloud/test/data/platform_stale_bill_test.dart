import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_settling_orders.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// One table's check as the platform keeps it: every edit names the version it
/// was made against and is refused `CHECK_CHANGED` when that is not the
/// current one, and a settle takes exactly the sent lines it holds.
class _Platform implements TableChecksApi {
  int version = 1;
  int rounds = 1;
  int _key = 1;
  bool open = true;
  bool settleOffline = false;
  bool changeBeforeSettle = false;
  bool offline = false;
  int visit = 9;
  final paid = <int>[];
  final lines = <Map<String, Object?>>[];

  static Map<String, Object?> line(String key, int qty, {required bool sent}) => {
    'key': key,
    'product_id': 1,
    'name': {'en': 'Coffee'},
    'modifier_ids': <int>[],
    'qty': qty,
    'unit_price_minor': 1000,
    'stage': sent ? 'sent' : 'draft',
    if (sent) 'round': 1,
  };

  int get quantity => lines.fold(0, (n, l) => n + (l['qty']! as int));

  /// Another device adds [qty] coffees.
  void waiterAdds(int qty, {required bool sent}) {
    lines.add(line('w${_key++}', qty, sent: sent));
    if (sent) rounds++;
    version++;
  }

  Map<String, Object?> get body => {
    'table_id': 5,
    'table_label': 'T5',
    'visit_id': visit,
    'version': version,
    'rounds_sent': rounds,
    'guests': 2,
    'lines': [for (final l in lines) {...l}],
  };

  CloudReply get _changed =>
      CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': body});

  @override
  Future<CloudReply> floor({String? etag}) async => offline ? const CloudReply.offline() : CloudReply(
    status: 200,
    body: {
      'tables': [
        if (open) {'id': 5, 'state': 'open', 'version': version, 'visit_id': visit},
      ],
    },
  );

  @override
  Future<CloudReply> check(int tableId) async => CloudReply(status: 200, body: body);

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async {
    if (offline) return const CloudReply.offline();
    if (request['base_version'] != version) return _changed;
    for (final op in (request['ops']! as List).cast<Map>()) {
      switch (op['op']) {
        case 'add':
          lines.add(line('t${_key++}', op['qty']! as int, sent: false));
        case 'remove':
          lines.removeWhere((l) => l['key'] == op['line']);
        case 'qty':
          final at = lines.firstWhere((l) => l['key'] == op['line']);
          at['qty'] = (at['qty']! as int) + (op['delta']! as int);
        case 'send':
          rounds++;
          for (final l in lines) {
            l['stage'] = 'sent';
          }
      }
    }
    version++;
    return CloudReply(status: 200, body: body);
  }

  final voids = <Map<String, Object?>>[];

  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) async {
    if (request['base_version'] != version) return _changed;
    voids.add(request);
    open = false;
    return const CloudReply(status: 200, body: {'result': 'applied'});
  }

  Future<CloudReply> settle(int tableId, Map<String, Object?> request) async {
    if (settleOffline) return const CloudReply.offline();
    if (changeBeforeSettle) waiterAdds(1, sent: true);
    if (request['check_version'] != version) return _changed;
    open = false;
    paid.add(quantity);
    return const CloudReply(status: 201, body: {'data': {'id': 1}});
  }
}

/// XORD-180 on a cloud till: a waiter changes a table while the cashier has
/// its bill open. The floor's refresh used to renew the version the till would
/// name without renewing the bill, so paying took the waiter's items off.
void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  final catalog = Catalog(
    categories: const [], products: [coffee], modifierGroups: const [], syncedAt: DateTime(2026),
  );
  const staff = PosStaff(id: 7, name: 'Rana', role: PosRole(
    id: 1, code: SystemRoles.supervisorCode, nameEn: 'Supervisor', capabilities: SystemRoles.supervisor,
  ));

  late _Platform platform;
  late PlatformParkedStore store;
  late FakeOrdersRepository inner;
  late PlatformSettlingOrders orders;
  late ProviderContainer container;

  setUp(() async {
    platform = _Platform()..lines.add(_Platform.line('s1', 1, sent: true));
    store = PlatformParkedStore(
      api: platform, local: _NoLocal(), taxConfig: () => const TaxConfig(),
      actingUserId: () => 7, currency: 'EGP', exponent: 2,
    );
    inner = FakeOrdersRepository();
    orders = PlatformSettlingOrders(
      inner: inner,
      settle: platform.settle,
      sendAll: (t, v) => store.sendAll(t, expectedVersion: v),
      platformTenderId: (id) async => 22,
      localTender: (id, amount) async => Tender(typeId: 2, label: 'Cash', amount: amount),
      onSettled: store.forget,
      voidTable: store.voidTable,
    );
    container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        catalogProvider.overrideWith((ref) async => catalog),
        parkedStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    await container.read(openTicketsProvider.notifier).refresh();
    container.read(ticketProvider.notifier)
        .adopt(container.read(openTicketsProvider.notifier).at(5)!);
  });

  OpenTicketsController floor() => container.read(openTicketsProvider.notifier);

  Ticket paid(Ticket t) => t.copyWith(
    tenders: [Tender(typeId: 2, label: 'Cash', amount: t.totals.total, countsAsCash: true)],
  );

  Future<void> pay(Ticket t) => orders.submit(
    paid(t), servedBy: staff, parkedVersion: floor().versionOf(t),
  );

  for (final sent in [false, true]) {
    test('${sent ? 'food the waiter sent' : 'an item the waiter had not sent'} '
        'is not left off the payment, and the refusal says why', () async {
      final onScreen = container.read(ticketProvider);
      platform.waiterAdds(2, sent: sent);
      await floor().refresh();

      await expectLater(pay(onScreen), throwsA(isA<CheckChangedElsewhere>()));
      expect(platform.paid, isEmpty);
      expect(platform.quantity, 3, reason: 'nothing taken off the table');
      expect(inner.submitted, isEmpty);

      container.read(ticketProvider.notifier).adopt(floor().at(5)!);
      await pay(container.read(ticketProvider));
      expect(platform.paid, [3]);
    });
  }

  test('putting it down keeps the waiter\'s item', () async {
    platform.waiterAdds(2, sent: false);
    await floor().refresh();
    final edited = container.read(ticketProvider).copyWith(guestCount: 3);

    expect(await floor().park(edited), ParkOutcome.changedElsewhere);
    expect(platform.quantity, 3);
  });

  test('voiding it does not void a round the cashier never saw', () async {
    final onScreen = container.read(ticketProvider);
    platform.waiterAdds(2, sent: true);
    await floor().refresh();

    await expectLater(
      orders.voidOrder(onScreen, by: staff, note: 'left', parkedVersion: floor().versionOf(onScreen)),
      throwsA(isA<CheckChangedElsewhere>()),
    );
    expect(platform.voids, isEmpty);
  });

  test('a payment whose settle did not get through can be tried again', () async {
    // The unsent item goes on the platform first, which moves the version;
    // that is this till's own change, not somebody else's.
    container.read(ticketProvider.notifier).addProduct(coffee, quantity: 2);
    final bill = container.read(ticketProvider);
    platform.settleOffline = true;
    await expectLater(pay(bill), throwsStateError);
    expect(platform.quantity, 3);

    platform.settleOffline = false;
    await pay(bill);
    expect(platform.paid, [3]);
  });

  test('nor is it refused once the floor has been read again', () async {
    container.read(ticketProvider.notifier).addProduct(coffee, quantity: 2);
    final bill = container.read(ticketProvider);
    platform.settleOffline = true;
    await expectLater(pay(bill), throwsStateError);
    floor().paymentUnsure(bill); // as the payment screen does
    platform.settleOffline = false;
    await floor().refresh();

    await orders.submit(paid(bill), servedBy: staff, parkedVersion: floor().versionToPay(bill));
    expect(platform.paid, [3]);
  });

  test('a refusal says whether this sale\'s items are on the table', () async {
    container.read(ticketProvider.notifier).addProduct(coffee);
    platform.changeBeforeSettle = true;
    await expectLater(
      pay(container.read(ticketProvider)),
      throwsA(isA<CheckChangedElsewhere>().having((e) => e.itemsSaved, 'saved', isTrue)),
    );
  });

  test('the next guests at the table can pay, though their versions start '
      'again', () async {
    container.read(ticketProvider.notifier)
      ..addProduct(coffee)
      ..sendRound();
    expect(await floor().park(container.read(ticketProvider)), ParkOutcome.parked);
    final first = container.read(ticketProvider);
    await pay(first);
    await floor().settle(first);
    expect(platform.paid, [2]);

    platform
      ..open = true
      ..visit = 10
      ..version = 1
      ..lines.clear();
    platform.lines.add(_Platform.line('n1', 1, sent: true));
    await floor().refresh();
    container.read(ticketProvider.notifier).adopt(floor().at(5)!);
    await pay(container.read(ticketProvider));
    expect(platform.paid, [2, 1]);
  });

  test('losing the connection right after a save does not take the item back '
      'off the open bill', () async {
    container.read(ticketProvider.notifier)
      ..addProduct(coffee)
      ..sendRound();
    final bill = container.read(ticketProvider);
    expect(await floor().park(bill), ParkOutcome.parked);
    platform.offline = true;
    await floor().refresh();

    expect(floor().at(5)!.lines.fold(0, (n, l) => n + l.quantity), 2);
    expect(floor().changeTo(bill), isNull);
    expect(floor().isGone(bill), isFalse);

    container.read(ticketProvider.notifier)
      ..addProduct(coffee)
      ..sendRound();
    expect(await floor().park(container.read(ticketProvider)), ParkOutcome.parked);
    platform.offline = false;
    await floor().refresh();
    expect(platform.quantity, 3, reason: 'the queued round reaches the kitchen');
  });

  test('a line voided here is not undone by following a waiter\'s change', () async {
    final live = container.read(ticketProvider);
    final voided = live.copyWith(lines: [
      for (final l in live.lines)
        l.copyWith(voided: LineVoid(at: DateTime(2026), byStaffId: 7)),
    ]);
    container.read(ticketProvider.notifier).applyEdit(voided);
    platform.waiterAdds(1, sent: true);
    await floor().refresh();
    expect(floor().changeTo(voided)!.hasOwnEdits, isTrue);
  });

  test('and not if a waiter changed the table in between', () async {
    container.read(ticketProvider.notifier).addProduct(coffee, quantity: 2);
    final bill = container.read(ticketProvider);
    platform.settleOffline = true;
    await expectLater(pay(bill), throwsStateError);
    platform
      ..settleOffline = false
      ..waiterAdds(1, sent: true);
    await floor().refresh();

    await expectLater(pay(bill), throwsA(isA<CheckChangedElsewhere>()));
    expect(platform.paid, isEmpty);
    expect(platform.quantity, 4);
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
