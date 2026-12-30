import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/money/rounding.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_ops_queue.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_settling_orders.dart';

/// The till half of the table-check discounts amendment (POS-BE-034,
/// 2026-12-14): what the till sends, in what order, what it rebuilds, and
/// what it keeps when the platform cannot take it.
///
/// [_Platform] is a stand-in written from the amendment's text (pricing,
/// `nothing_sent`, version compare-and-swap, `duplicate`), not from the
/// platform's code. UNVERIFIED against a real platform.
class _Platform implements TableChecksApi {
  _Platform();

  /// The one table these tests use, as the platform holds it.
  Map<String, Object?>? table;
  final requests = <Map<String, Object?>>[];
  final seenOps = <String>{};
  var offline = false;

  /// An older platform: discount ops are unknown, the batch is refused
  /// `400 BAD_REQUEST` and nothing in it applied.
  var knowsDiscounts = true;

  /// A platform that answers every discount op 403 (the actor lacks
  /// `pos.discount`).
  var refuseCapability = false;

  /// Discount ops acted as this person are answered as an older platform
  /// answers them (`400`), the rest applied.
  int? unsupportedActor;

  /// Every `ops` request is answered `503`: the platform is there, not well.
  var opsDown = false;
  var _next = 100;

  void seat({List<Map<String, Object?>>? lines, int version = 3, int rounds = 1}) {
    table = {
      'table_id': 5,
      'table_label': 'T5',
      'visit_id': 40,
      'version': version,
      'guests': 2,
      'rounds_sent': rounds,
      'lines': lines ??
          [
            {
              'key': 's1',
              'product_id': 1,
              'name': {'en': 'Coffee'},
              'qty': 2,
              'unit_price_minor': 1000,
              'stage': 'sent',
              'round': 1,
            },
          ],
    };
  }

  Map<String, Object?> get _check {
    final t = table!;
    // Priced as the amendment says: line rules first, the bill's on what
    // they leave, every amount capped at what it comes off.
    var gross = 0, off = 0;
    for (final l in (t['lines'] as List).cast<Map<String, Object?>>()) {
      final base = (l['qty'] as int) * (l['unit_price_minor'] as int);
      gross += base;
      final d = l['discount'] as Map<String, Object?>?;
      if (d != null) {
        final amount = _price(d, base);
        d['applied_minor'] = amount;
        off += amount;
      }
      l['total_minor'] = base - ((d?['applied_minor'] as int?) ?? 0);
    }
    final bill = t['order_discount'] as Map<String, Object?>?;
    if (bill != null) {
      final amount = _price(bill, gross - off);
      bill['applied_minor'] = amount;
      off += amount;
    }
    final out = {
      ...t,
      'lines': [
        for (final l in (t['lines'] as List).cast<Map<String, Object?>>())
          {...l, if (l['discount'] != null) 'discount': {...l['discount']! as Map}},
      ],
      'subtotal_minor': gross,
      'discount_minor': off,
      'total_minor': gross - off,
    };
    if (bill == null) out.remove('order_discount');
    for (final l in out['lines']! as List) {
      if ((l as Map)['discount'] == null) l.remove('discount');
    }
    return out;
  }

  static int _price(Map<String, Object?> rule, int base) {
    final bp = rule['percent_bp'] as int?;
    var amount = bp != null
        ? roundHalfUp(base * bp, 10000)
        : rule['amount_minor']! as int;
    final max = rule['max_minor'] as int?;
    if (bp != null && max != null && amount > max) amount = max;
    return amount > base ? base : amount;
  }

  @override
  Future<CloudReply> floor({String? etag}) async {
    if (offline) return const CloudReply.offline();
    final t = table;
    return CloudReply(
      status: 200,
      body: {
        'tables': [
          if (t != null)
            {'id': 5, 'state': 'open', 'version': t['version'], 'visit_id': 40}
          else
            {'id': 5, 'state': 'free'},
        ],
      },
    );
  }

  @override
  Future<CloudReply> check(int tableId) async {
    if (offline) return const CloudReply.offline();
    return CloudReply(status: 200, body: _check);
  }

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) async {
    if (offline) return const CloudReply.offline();
    requests.add(request);
    if (opsDown) return const CloudReply(status: 503, body: {'code': 'UNAVAILABLE'});
    final ops = (request['ops']! as List).cast<Map<String, Object?>>();
    final fresh = [
      for (final op in ops)
        if (!seenOps.contains(op['client_op_id'])) op,
    ];
    if (fresh.isEmpty) return CloudReply(status: 200, body: _check);
    if (fresh.any((o) => '${o['op']}'.endsWith('_discount'))) {
      if (!knowsDiscounts) {
        return const CloudReply(status: 400, body: {'code': 'BAD_REQUEST'});
      }
      if (request['acting_user_id'] == unsupportedActor) {
        return const CloudReply(status: 400, body: {'code': 'BAD_REQUEST'});
      }
      if (refuseCapability) {
        return const CloudReply(
          status: 403,
          body: {'code': 'POS_CAPABILITY_MISSING', 'details': {'capability': 'pos.discount'}},
        );
      }
    }
    table ??= {
      'table_id': 5,
      'table_label': 'T5',
      'visit_id': 40,
      'version': 0,
      'guests': null,
      'rounds_sent': 0,
      'lines': <Map<String, Object?>>[],
    };
    final t = table!;
    if (request['base_version'] != t['version']) {
      return CloudReply(status: 409, body: {'code': 'CHECK_CHANGED', 'check': _check});
    }
    // All or none: applied to a copy.
    final lines = [
      for (final l in (t['lines'] as List).cast<Map<String, Object?>>()) {...l},
    ];
    var rounds = t['rounds_sent'] as int;
    Map<String, Object?>? bill = t['order_discount'] as Map<String, Object?>?;
    for (final op in fresh) {
      switch (op['op']) {
        case 'add':
          lines.add({
            'key': 'd${_next++}',
            'product_id': op['product_id'],
            'modifier_ids': op['modifier_ids'] ?? const <int>[],
            'note': op['note'],
            'name': {'en': 'Coffee'},
            'qty': op['qty'],
            'unit_price_minor': 1000,
            'stage': 'draft',
          });
        case 'send':
          rounds++;
          for (var i = 0; i < lines.length; i++) {
            if (lines[i]['stage'] != 'draft') continue;
            lines[i] = {...lines[i], 'key': 's${_next++}', 'stage': 'sent', 'round': rounds};
          }
        case 'guests':
          break;
        case 'line_discount':
          final at = lines.indexWhere((l) => l['key'] == op['line']);
          if (at < 0) return const CloudReply(status: 404, body: {'code': 'NOT_FOUND'});
          final rule = op['discount'] as Map?;
          lines[at] = {...lines[at], 'discount': rule == null ? null : _echo(rule, request)};
        case 'order_discount':
          final rule = op['discount'] as Map?;
          if (rule != null && rounds == 0) {
            return const CloudReply(
              status: 422,
              body: {'code': 'REFUSED', 'reason': 'nothing_sent'},
            );
          }
          bill = rule == null ? null : _echo(rule, request);
      }
    }
    t['lines'] = lines;
    t['rounds_sent'] = rounds;
    t['order_discount'] = bill;
    t['version'] = (t['version'] as int) + 1;
    seenOps.addAll(fresh.map((o) => o['client_op_id']! as String));
    return CloudReply(status: 200, body: _check);
  }

  Map<String, Object?> _echo(Map rule, Map<String, Object?> request) => {
    'percent_bp': rule['percent_bp'],
    'amount_minor': rule['amount_minor'],
    'max_minor': rule['max_minor'],
    'reason': rule['reason'],
    'name': rule['name'],
    'discount_id': rule['discount_id'],
    'reason_id': rule['reason_id'],
    'approved_by_user_id': rule['approved_by_user_id'],
    'by_user_id': request['acting_user_id'],
  };

  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) async =>
      const CloudReply(status: 200, body: {'result': 'applied'});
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

class _Inner implements OrdersRepository {
  final submitted = <Ticket>[];
  @override
  Future<SubmitOrderResult> submit(Ticket t, {PosStaff? servedBy, int? parkedVersion}) async {
    submitted.add(t);
    return SubmitOrderResult(clientTransactionId: t.id, queued: true);
  }

  @override
  Future<int> pendingSyncCount() async => 0;
  @override
  Future<String?> platformInvoiceNumber(String id) async => null;
  @override
  Future<SubmitOrderResult> voidOrder(Ticket t, {required PosStaff by, int? reasonId, String? note, Approval? approval, PosStaff? servedBy, int? parkedVersion}) async =>
      SubmitOrderResult(clientTransactionId: t.id, queued: true);
}

void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  final catalog = Catalog(categories: const [], products: [coffee], modifierGroups: const [], syncedAt: DateTime(2026));
  // VAT only, so a total is easy to state; service is not what this tests.
  const tax = TaxConfig(serviceBp: 0, vatBp: 1400);
  final now = DateTime(2026, 12, 15, 13);
  const regulars = Discount(
    id: 7,
    code: 'REG',
    nameEn: 'Regulars 10%',
    kind: DiscountKind.percentage,
    scope: DiscountScope.item,
    valueBp: 1000,
    maxDiscount: Money(150),
  );

  late _Platform platform;
  late MemoryPendingOps queue;
  late DateTime clock;
  late PlatformParkedStore store;

  PlatformParkedStore open() => PlatformParkedStore(
    api: platform, local: _Local(), taxConfig: () => tax,
    actingUserId: () => 7, currency: 'EGP', exponent: 2,
    queue: queue, clock: () => clock,
  );

  setUp(() {
    platform = _Platform();
    queue = MemoryPendingOps();
    clock = now;
    store = open();
  });

  Future<Ticket> table() async => (await store.refresh(catalog)).onTables[5]!;

  List<Map<String, Object?>> opsOf(Map<String, Object?> request) =>
      (request['ops']! as List).cast<Map<String, Object?>>();

  Ticket ok(TicketResult r) {
    expect(r.refusal, isNull);
    return r.ticket!;
  }

  group('what the till sends', () {
    test('a line percentage goes as its rate and ceiling, by the applier, '
        'against the version the floor showed', () async {
      platform.seat();
      final t = await table();
      final discounted = ok(TicketEngine.applyLineDiscount(
        t, t.lines.single.key, regulars, now: now, appliedBy: 7,
      ));

      final version = await store.save(discounted, expectedVersion: 3);

      final request = platform.requests.single;
      expect(request['base_version'], 3);
      expect(request['acting_user_id'], 7);
      expect(request['visit_id'], 40);
      expect(opsOf(request).single, {
        'client_op_id': isA<String>(),
        'op': 'line_discount',
        'line': 's1',
        'discount': {
          'percent_bp': 1000,
          'max_minor': 150,
          'name': 'Regulars 10%',
          'discount_id': 7,
        },
      });
      expect(version, 4, reason: 'what a settle that follows must name');
    });

    test('a fixed amount off a line, then cleared with null', () async {
      platform.seat();
      final t = await table();
      final fixed = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Cold', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(500), lineKey: t.lines.single.key,
        note: 'Cold food',
      ));
      await store.save(fixed, expectedVersion: 3);
      expect(opsOf(platform.requests.last).single['discount'], {
        'amount_minor': 500,
        'reason': 'Cold food',
        'name': 'Cold',
      });

      final cleared = TicketEngine.removeDiscount(fixed, lineKey: t.lines.single.key);
      await store.save(cleared, expectedVersion: 4);

      final op = opsOf(platform.requests.last).single;
      expect(op['op'], 'line_discount');
      expect(op['line'], 's1');
      expect(op.containsKey('discount'), isTrue, reason: 'the key is required');
      expect(op['discount'], isNull);
      expect(platform.table!['lines'], isNot(contains(containsPair('discount', isNotNull))));
    });

    test('a bill discount: set, then cleared', () async {
      platform.seat();
      final t = await table();
      final off = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));
      await store.save(off, expectedVersion: 3);
      expect(opsOf(platform.requests.last).single, {
        'client_op_id': isA<String>(),
        'op': 'order_discount',
        'discount': {'amount_minor': 300, 'name': 'Sorry'},
      });

      await store.save(TicketEngine.removeDiscount(off), expectedVersion: 4);
      final op = opsOf(platform.requests.last).single;
      expect(op['op'], 'order_discount');
      expect(op['discount'], isNull);
      expect(op.containsKey('line'), isFalse);
    });

    test('a discount a supervisor approved is sent as the supervisor, and '
        'names them as approver', () async {
      platform.seat();
      final t = await table();
      final approved = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Half', kind: DiscountKind.percentage, valueBp: 5000,
        appliedBy: 7, lineKey: t.lines.single.key,
        approvedByName: 'Mona', approvedByStaffId: 9,
      ));
      await store.save(approved, expectedVersion: 3);

      final request = platform.requests.single;
      expect(request['acting_user_id'], 9);
      expect((opsOf(request).single['discount']! as Map)['approved_by_user_id'], 9);

      // Read back, the cashier is still the one who applied it: the
      // platform's `by_user_id` is the op's actor, the supervisor.
      final back = await table();
      final d = back.discountOnLine(back.lines.single.key)!;
      expect(d.appliedByStaffId, 7);
      expect(d.approvedByStaffId, 9);
    });

    test('a discount-only save made on a check that changed since is '
        '"changed elsewhere", as a round is: never rebased past what the '
        'cashier saw', () async {
      platform.seat();
      final t = await table();
      platform.table!['version'] = 4; // a waiter's round meanwhile
      final off = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));

      await expectLater(
        store.save(off, expectedVersion: 3),
        throwsA(isA<ParkedTicketChanged>()),
      );
      expect(platform.requests, hasLength(1));
      expect(platform.requests.single['base_version'], 3);
      expect(store.current.pendingOps, 1, reason: 'kept, not lost');

      // The floor reads the newer check, and the discount lands on it.
      await store.refresh(catalog);
      expect(platform._check['discount_minor'], 300);
      expect(store.current.pendingOps, 0);
    });

    test('a ticket with no discounts sends exactly what it always did', () async {
      platform.seat();
      final t = await table();
      expect(await store.save(t, expectedVersion: 3), 3);
      expect(platform.requests, isEmpty);

      final more = t.copyWith(lines: [...t.lines, TicketLine(product: coffee, quantity: 1)]);
      await store.save(more, expectedVersion: 3);
      expect(platform.requests, hasLength(1));
      expect([for (final o in opsOf(platform.requests.single)) o['op']], ['add']);
    });

    test('rounds go first and the discounts after, on the keys the platform '
        'gave the new lines: never [add, order_discount, send]', () async {
      final fresh = Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5',
        taxConfig: tax,
        lines: [TicketLine(product: coffee, quantity: 2)],
      );
      var t = ok(TicketEngine.applyCustomDiscount(
        fresh, name: 'Tenth', kind: DiscountKind.percentage, valueBp: 1000,
        appliedBy: 7, lineKey: fresh.lines.single.key,
      ));
      t = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));

      final version = await store.sendAll(t, expectedVersion: null);

      expect(platform.requests, hasLength(2));
      expect([for (final o in opsOf(platform.requests[0])) o['op']], ['add', 'send']);
      final second = opsOf(platform.requests[1]);
      expect([for (final o in second) o['op']], ['line_discount', 'order_discount']);
      final sentKey = (platform.table!['lines'] as List).cast<Map>().single['key'];
      expect(second.first['line'], sentKey, reason: 'the sent line, by its new key');
      expect(platform.requests[1]['base_version'], 1);
      expect(version, 2);
      // 2 × 10.00 − 10% − 3.00 = 15.00, on both sides.
      expect(platform._check['total_minor'], 1500);
      expect(t.totals.discount.minor, 500);
    });

    test('a bill discount on a check with nothing sent waits for a round, '
        'and goes once one is', () async {
      final fresh = Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5',
        taxConfig: tax, lines: [TicketLine(product: coffee, quantity: 2)],
      );
      final t = ok(TicketEngine.applyCustomDiscount(
        fresh, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));

      final parked = await store.save(t, expectedVersion: null);
      expect(platform.requests, hasLength(1), reason: 'the add only');
      expect(store.current.pendingOps, 1, reason: 'held, and shown as waiting');

      await store.sendAll(t, expectedVersion: parked);
      expect([for (final o in opsOf(platform.requests.last)) o['op']], ['order_discount']);
      expect(store.current.pendingOps, 0);
    });
  });

  group('what the till reads back', () {
    Map<String, Object?> discounted({int qty = 2, String stage = 'sent'}) => {
      'key': stage == 'sent' ? 's1' : 'd1',
      'product_id': 1,
      'name': {'en': 'Coffee'},
      'qty': qty,
      'unit_price_minor': 1000,
      'stage': stage,
      if (stage == 'sent') 'round': 1,
      'discount': {
        'percent_bp': 1000, 'amount_minor': null, 'max_minor': null,
        'reason': 'Regular', 'name': 'Regulars 10%', 'discount_id': 7,
        'reason_id': null, 'approved_by_user_id': null, 'by_user_id': 9,
      },
    };

    test('a check with discounts rebuilds them at the platform figures: the '
        'till charges what settle will take', () async {
      platform.seat(lines: [discounted()]);
      platform.table!['order_discount'] = {
        'percent_bp': null, 'amount_minor': 300, 'max_minor': null,
        'reason': null, 'name': null, 'discount_id': null, 'reason_id': null,
        'approved_by_user_id': null, 'by_user_id': 9,
      };
      final payload = platform._check;

      final t = await table();

      final line = t.discountOnLine(t.lines.single.key)!;
      expect(line.kind, DiscountKind.percentage);
      expect(line.valueBp, 1000);
      expect(line.amount.minor, 200);
      expect(line.nameSnapshot, 'Regulars 10%');
      expect(line.discountId, 7);
      expect(line.appliedByStaffId, 9);
      final bill = t.orderDiscounts.single;
      expect(bill.kind, DiscountKind.fixed);
      expect(bill.amount.minor, 300);
      expect(t.totals.subtotal.minor, payload['subtotal_minor']);
      expect(t.totals.discount.minor, payload['discount_minor']);
      // Net 15.00 + 14% VAT; the platform adds tax on the discounted base too.
      expect(t.totals.total.minor, 1710);

      // Saved back untouched, it sends nothing.
      await store.save(t, expectedVersion: 3);
      expect(platform.requests, isEmpty);
    });

    test('two rounds of one dish, the platform discounting the second: the '
        'totals still match, and saving it back moves nothing', () async {
      final second = discounted(qty: 3)
        ..['key'] = 's2'
        ..['round'] = 2;
      platform.seat(lines: [discounted()..remove('discount'), second], rounds: 2);
      final payload = platform._check;

      final t = await table();

      expect(t.totals.discount.minor, payload['discount_minor']);
      expect(t.totals.subtotal.minor, payload['subtotal_minor']);
      await store.save(t, expectedVersion: 3);
      expect(platform.requests, isEmpty,
          reason: 'never a set on the first round and a clear on the second');
    });

    test('a discount this till gave is not asked about again when the check '
        'is read back', () async {
      platform.seat();
      final t = await table();
      final approved = ok(TicketEngine.applyLineDiscount(
        t, t.lines.single.key, regulars, now: now, appliedBy: 7,
        approvedByName: 'Mona', approvedByStaffId: 9,
      ));
      await store.save(approved, expectedVersion: 3);

      final back = await table();

      final d = back.discountOnLine(back.lines.single.key)!;
      expect(d.approvedByName, 'Mona', reason: 'kept here; the wire has no name');
      expect(d.agreedAmount!.minor, 150);
      // A cashier capped at 5% settles a manager's 10%: not asked again.
      expect(
        TicketEngine.discountAwaitingApproval(back, limit: const DiscountLimit(maxBp: 500)),
        isNull,
      );
    });

    test('a discount that grew past what was agreed on the platform (a waiter '
        'added to a discounted draft) asks again', () async {
      platform.seat(lines: [], rounds: 0);
      final fresh = Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5',
        taxConfig: tax, lines: [TicketLine(product: coffee, quantity: 2)],
      );
      final t = ok(TicketEngine.applyCustomDiscount(
        fresh, name: 'Tenth', kind: DiscountKind.percentage, valueBp: 1000,
        appliedBy: 7, lineKey: fresh.lines.single.key,
      ));
      await store.save(t, expectedVersion: 3);
      // The waiter's handheld steps the draft from 2 to 8: the platform
      // re-applies the rate, 2.00 becomes 8.00.
      final draft = (platform.table!['lines'] as List).cast<Map<String, Object?>>().single;
      draft['qty'] = 8;
      platform.table!['version'] = (platform.table!['version'] as int) + 1;

      final back = await table();

      expect(back.discountOnLine(back.lines.single.key)!.amount.minor, 800);
      expect(
        TicketEngine.discountAwaitingApproval(back, limit: const DiscountLimit(maxAmount: Money(500))),
        isNotNull,
      );
    });

    test('a discount first seen on a check (another till, or after a restart) '
        'is taken as agreed at what it comes to', () async {
      platform.seat(lines: [discounted()]);
      final t = await table();
      expect(t.discountOnLine(t.lines.single.key)!.agreedAmount!.minor, 200);
      expect(
        TicketEngine.discountAwaitingApproval(t, limit: const DiscountLimit(maxBp: 500)),
        isNull,
      );
    });
  });

  group('offline, and a platform that cannot take them', () {
    test('offline: the rounds and the discounts are kept, shown, survive a '
        'restart, and replay in order — rounds first', () async {
      platform.seat(lines: [], rounds: 0, version: 0);
      platform.table = null;
      platform.offline = true;
      final fresh = Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5',
        taxConfig: tax, lines: [TicketLine(product: coffee, quantity: 2)],
      );
      var t = ok(TicketEngine.applyCustomDiscount(
        fresh, name: 'Tenth', kind: DiscountKind.percentage, valueBp: 1000,
        appliedBy: 7, lineKey: fresh.lines.single.key,
      ));
      t = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));
      await store.sendAll(t, expectedVersion: null);
      expect(store.current.pendingOps, 4, reason: 'add, send and two discounts');

      // The till restarts, still offline: the floor shows the discounted bill.
      store = open();
      final shown = (await store.refresh(catalog)).onTables[5]!;
      expect(shown.totals.discount.minor, 500);

      platform.offline = false;
      await store.refresh(catalog);

      expect([
        for (final r in platform.requests) [for (final o in opsOf(r)) o['op']],
      ], [
        ['add', 'send'],
        ['line_discount', 'order_discount'],
      ]);
      expect(platform._check['total_minor'], 1500);
      expect(store.current.pendingOps, 0);
    });

    test('a table whose rounds are still queued reads free on the platform: '
        'its discounts are kept with them', () async {
      platform.offline = true;
      final fresh = Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: 5, tableLabel: 'T5',
        taxConfig: tax, lines: [TicketLine(product: coffee, quantity: 2)],
      );
      final t = ok(TicketEngine.applyCustomDiscount(
        fresh, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));
      await store.sendAll(t, expectedVersion: null);
      expect(store.current.pendingOps, 3);

      // Back, but the platform answers the replay 503: the table is still
      // free there.
      platform.offline = false;
      platform.opsDown = true;
      await store.refresh(catalog);
      expect(store.current.pendingOps, 3);

      platform.opsDown = false;
      await store.refresh(catalog);
      expect(platform._check['discount_minor'], 300);
      expect(store.current.pendingOps, 0);
    });

    test('an older platform refuses the ops: the discount is kept and shown, '
        'the table\'s rounds still go, and it is tried again after a rest',
        () async {
      platform.seat();
      platform.knowsDiscounts = false;
      final t = await table();
      final off = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));

      final version = await store.save(off, expectedVersion: 3);
      expect(version, 3, reason: 'nothing applied; no exception for the cashier');
      expect(store.current.pendingOps, 1);
      expect((await table()).orderDiscounts.single.amount.minor, 300,
          reason: 'still the price the cashier gave');

      // Another round on the same table goes straight through.
      final shown = await table();
      final more = shown.copyWith(
        lines: [...shown.lines, TicketLine(product: coffee, quantity: 1)],
      );
      await store.save(more, expectedVersion: 3);
      expect(
        platform.requests.where((r) => opsOf(r).any((o) => o['op'] == 'add')),
        hasLength(1),
      );

      // Resting: the floor's refresh does not ask again…
      final asked = platform.requests.length;
      await store.refresh(catalog);
      expect(platform.requests.length, asked);

      // …until the platform is upgraded and the rest is over.
      platform.knowsDiscounts = true;
      clock = now.add(PlatformParkedStore.discountRetryAfter);
      await store.refresh(catalog);
      expect(opsOf(platform.requests.last).single['op'], 'order_discount');
      expect(store.current.pendingOps, 0);
    });

    test('a person the platform will not let discount: dropped and counted, '
        'so the till shows the platform\'s price again', () async {
      platform.seat();
      platform.refuseCapability = true;
      final t = await table();
      final off = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Sorry', kind: DiscountKind.fixed, appliedBy: 7,
        valueMinor: const Money(300),
      ));

      await store.save(off, expectedVersion: 3);

      expect(store.current.pendingOps, 0);
      expect(store.current.conflicts, 1);
      expect(store.current.conflictTables, ['T5']);
      expect((await table()).orderDiscounts, isEmpty);
    });
  });

  group('a comped table (free bill, XORD-107)', () {
    const free = FreeBill(
      approvedByStaffId: 9,
      approvedByName: 'Mona',
      reasonId: 100,
      reasonCode: 'staff_meal',
      reasonNameEn: 'Staff meal',
      recipient: StaffRecipient(staffId: 12, name: 'Karim'),
      value: Money(2280),
    );
    const staff = PosStaff(id: 7, name: 'Amer');

    late List<Map<String, Object?>> settles;
    late List<int> held;
    late _Inner inner;

    PlatformSettlingOrders orders() => PlatformSettlingOrders(
      inner: inner,
      settle: (id, body) async {
        settles.add(body);
        final total = platform._check['total_minor'];
        if (body['check_version'] != platform.table!['version']) {
          return const CloudReply(status: 409, body: {'code': 'CHECK_CHANGED'});
        }
        if (total != 0) {
          return const CloudReply(
            status: 422,
            body: {'code': 'VALIDATION_FAILED', 'details': {'errors': {'free_bill': ['total']}}},
          );
        }
        return const CloudReply(status: 201, body: {'data': {'id': 1}});
      },
      sendAll: (t, v) => store.sendAll(t, expectedVersion: v),
      platformTenderId: (id) async => null,
      localTender: (id, amount) async => null,
      onSettled: store.forget,
      voidTable: store.voidTable,
      holdFreeBill: (t, version, why) async {
        held.add(version);
        await store.keepDiscountsForSettle(t.tableId!);
      },
    );

    setUp(() {
      settles = [];
      held = [];
      inner = _Inner();
    });

    Future<Ticket> comped() async {
      platform.seat();
      final t = await table();
      final all = ok(TicketEngine.applyCustomDiscount(
        t, name: 'On the house', kind: DiscountKind.percentage, valueBp: 10000,
        appliedBy: 9, approvedByName: 'Mona', approvedByStaffId: 9,
      ));
      expect(all.totals.total.minor, 0);
      return all.copyWith(freeBill: free);
    }

    test('the discounts land before the settle, which names the version they '
        'made and settles as a free bill', () async {
      final t = await comped();

      await orders().submit(t, servedBy: staff, parkedVersion: 3);

      expect(opsOf(platform.requests.single).single['op'], 'order_discount');
      expect(settles.single['check_version'], 4);
      expect(settles.single['payments'], isEmpty);
      expect(held, isEmpty, reason: 'settled at once, nothing held');
    });

    test('an older platform: the bill closes here and is held; its discounts '
        'stay for the drain, which lands them at the refused version and '
        'settles at the one they made', () async {
      platform.knowsDiscounts = false;
      final t = await comped();

      await orders().submit(t, servedBy: staff, parkedVersion: 3);

      expect(held, [3]);
      expect(inner.submitted, hasLength(1), reason: 'closed on this till');
      // The table was forgotten and let go here; the discounts were not.
      await store.remove(tableId: 5, transactionId: t.id);
      expect(store.current.pendingOps, 1);
      // And the floor's refresh leaves them for the drain.
      platform.knowsDiscounts = true;
      clock = now.add(const Duration(hours: 1));
      final before = platform.requests.length;
      await store.refresh(catalog);
      expect(platform.requests.length, before);

      // The drain, after the platform is upgraded.
      final settleAt = await store.landDiscountsForSettle(5, 3);

      expect(platform.requests.last['base_version'], 3);
      expect(settleAt, 4);
      expect(platform._check['total_minor'], 0);
      expect(store.current.pendingOps, 0);
      expect(await store.landDiscountsForSettle(5, 4), isNull,
          reason: 'nothing left to land');
    });

    test('some of a held free bill\'s discounts land and some do not: the '
        'drain is given the version they moved the check to', () async {
      platform.seat();
      platform.knowsDiscounts = false;
      final t = await table();
      var both = ok(TicketEngine.applyCustomDiscount(
        t, name: 'Half', kind: DiscountKind.percentage, valueBp: 5000,
        appliedBy: 7, lineKey: t.lines.single.key,
      ));
      both = ok(TicketEngine.applyCustomDiscount(
        both, name: 'Rest', kind: DiscountKind.percentage, valueBp: 10000,
        appliedBy: 7, approvedByName: 'Mona', approvedByStaffId: 9,
      ));
      await orders().submit(both.copyWith(freeBill: free), servedBy: staff, parkedVersion: 3);
      expect(held, [3]);

      // Upgraded, but the supervisor's op is still refused.
      platform.knowsDiscounts = true;
      platform.unsupportedActor = 9;
      final settleAt = await store.landDiscountsForSettle(5, 3);

      expect(platform.table!['version'], 4, reason: 'the cashier\'s landed');
      expect(settleAt, 4);
      expect(store.current.pendingOps, 1, reason: 'the supervisor\'s is held');
    });

    test('a table changed since the settle was refused is not discounted for '
        'the drain', () async {
      platform.knowsDiscounts = false;
      final t = await comped();
      await orders().submit(t, servedBy: staff, parkedVersion: 3);
      platform.knowsDiscounts = true;
      platform.table!['version'] = 7; // a waiter's round, say

      final before = platform.requests.length;
      expect(await store.landDiscountsForSettle(5, 3), isNull);
      expect(platform.requests.length, before);
    });
  });
}
