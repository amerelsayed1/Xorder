import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/authorization.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart' show ParkedTicketChanged;
import 'package:xorder_pos_cloud/data/cloud/platform_parked_store.dart' show TableVoidFailed;
import 'package:xorder_pos_cloud/data/cloud/platform_settling_orders.dart';

class _Inner implements OrdersRepository {
  final submitted = <Ticket>[];
  final voided = <Ticket>[];
  int? lastParkedVersion = -1;
  @override
  Future<SubmitOrderResult> submit(Ticket t, {PosStaff? servedBy, int? parkedVersion}) async {
    submitted.add(t);
    lastParkedVersion = parkedVersion;
    return SubmitOrderResult(clientTransactionId: t.id, queued: true);
  }

  @override
  Future<int> pendingSyncCount() async => 0;
  @override
  Future<String?> platformInvoiceNumber(String id) async => null;
  @override
  Future<SubmitOrderResult> voidOrder(Ticket t, {required PosStaff by, int? reasonId, String? note, Approval? approval, PosStaff? servedBy, int? parkedVersion}) async {
    voided.add(t);
    return SubmitOrderResult(clientTransactionId: t.id, queued: true, invoiceNumber: 'V-1');
  }
}

void main() {
  final coffee = Product(id: 1, categoryId: 1, nameEn: 'Coffee', price: const Money(1000));
  const staff = PosStaff(id: 7, name: 'Amer');

  Ticket ticket({int? table = 5, int tendered = 99999}) => Ticket(
        id: 'sale-1', orderType: OrderType.dineIn, tableId: table,
        lines: [TicketLine(product: coffee, quantity: 2, stage: LineStage.sent)],
        tenders: [Tender(typeId: 2, label: 'Cash', amount: Money(tendered), countsAsCash: true)],
      );

  late _Inner inner;
  late List<Map<String, Object?>> settled;
  late CloudReply reply;
  late List<String> events;
  late PlatformSettlingOrders repo;
  late List<Map<String, Object?>> voids;
  late Future<int?> Function() voidAnswer;
  late Object? sendAllFails;

  setUp(() {
    inner = _Inner();
    settled = [];
    events = [];
    voids = [];
    voidAnswer = () async => 1;
    sendAllFails = null;
    reply = CloudReply(status: 201, body: {'data': {'id': 1}});
    repo = PlatformSettlingOrders(
      inner: inner,
      settle: (id, body) async {
        events.add('settle');
        settled.add(body);
        return reply;
      },
      sendAll: (t, v) async {
        events.add('sendAll');
        if (sendAllFails case final fails?) throw fails;
        return 4;
      },
      platformTenderId: (id) async => id == 2 ? 22 : null,
      localTender: (id, amount) async => switch (id) {
        22 => Tender(typeId: 2, label: 'Cash', amount: amount, countsAsCash: true),
        33 => Tender(typeId: 3, label: 'Card', amount: amount),
        _ => null,
      },
      onSettled: (id) => events.add('settled:$id'),
      voidTable: (id, {required reason, required actingUserId, required clientOpId, int? expectedVersion}) async {
        events.add('void:$id');
        voids.add({'reason': reason, 'acting_user_id': actingUserId, 'client_op_id': clientOpId});
        return voidAnswer();
      },
    );
  });

  test('a table is paid on the platform first, then recorded on the till', () async {
    final t = ticket();
    await repo.submit(t, servedBy: staff, parkedVersion: 3);

    expect(events, ['sendAll', 'settle', 'settled:5']);
    expect(settled.single['check_version'], 4);
    expect(settled.single['client_transaction_id'], 'sale-1');
    expect(settled.single['acting_user_id'], 7);
    expect(inner.submitted.single.id, 'sale-1');
    expect(inner.lastParkedVersion, isNull);
  });

  test('only what was applied is sent: change is not a payment', () async {
    final t = ticket();
    await repo.submit(t, servedBy: staff);

    final payments = (settled.single['payments'] as List).cast<Map>();
    expect(payments.single['tender_type_id'], 22);
    expect(payments.single['amount_minor'], t.totals.total.minor);
  });

  test('another device got there first: nothing is recorded', () async {
    reply = CloudReply(status: 409, body: {'code': 'ALREADY_SETTLED'});

    await expectLater(repo.submit(ticket(), servedBy: staff), throwsA(isA<CheckChangedElsewhere>()));
    expect(inner.submitted, isEmpty);
  });

  // XORD-119: a diner's WhatsApp order from this table waits for staff to
  // accept it on the dashboard, and the platform will not close the visit
  // without it. Its own refusal, so the cashier is told why the table stays.
  test('an order still waiting on the dashboard refuses the settle, says how '
      'many, and records nothing', () async {
    reply = CloudReply(status: 422, body: {
      'code': 'REFUSED',
      'message': 'REFUSED',
      'reason': 'pending_orders',
      'pending_orders': 2,
    });

    await expectLater(
      repo.submit(ticket(), servedBy: staff),
      throwsA(isA<TableHasPendingOrders>()
          .having((e) => e.tableId, 'tableId', 5)
          .having((e) => e.count, 'count', 2)),
    );
    expect(inner.submitted, isEmpty);
    expect(events, isNot(contains('settled:5')));
  });

  test('a pending count that is missing or unreadable still names the reason',
      () async {
    reply = CloudReply(status: 422, body: {
      'code': 'REFUSED',
      'reason': 'pending_orders',
      'pending_orders': 'many',
    });

    await expectLater(
      repo.submit(ticket(), servedBy: staff),
      throwsA(isA<TableHasPendingOrders>().having((e) => e.count, 'count', isNull)),
    );
  });

  test('any other refusal keeps the generic failure', () async {
    reply = CloudReply(status: 422, body: {'code': 'REFUSED', 'reason': 'unsent_lines'});

    await expectLater(repo.submit(ticket(), servedBy: staff), throwsStateError);
    expect(inner.submitted, isEmpty);
  });

  // XORD-107, the half this build does NOT fix: a 0.00 bill on a platform
  // table has no payment to send, and the platform's settle requires one
  // (`TableCheckController.php:79`, `payments` `min:1`). So it is refused,
  // as the generic failure, and nothing is recorded. Pinned so the day the
  // platform accepts it, this test is the one to change.
  test('a table that comes to nothing sends no payments and is refused by '
      'the platform as it stands', () async {
    final comped = ticket().copyWith(
      tenders: const [],
      lines: [TicketLine(product: coffee.copyWith(price: Money.zero), quantity: 1, stage: LineStage.sent)],
    );
    expect(comped.totals.total.isZero, isTrue);
    reply = CloudReply(status: 422, body: {
      'code': 'VALIDATION_FAILED',
      'errors': {'payments': ['The payments field is required.']},
    });

    await expectLater(repo.submit(comped, servedBy: staff), throwsStateError);
    expect(settled.single['payments'], isEmpty);
    expect(inner.submitted, isEmpty);
  });

  group('a payment whose first answer was lost (XORD-157)', () {
    CloudReply paidBy(List<(int?, int)> payments) => CloudReply(
          status: 200,
          body: {
            'data': {
              'payments': [
                for (final (type, minor) in payments)
                  {'id': 1, 'tender_type_id': type, 'amount_minor': minor},
              ],
            },
          },
        );

    final due = ticket().totals.total.minor;

    test('retried with cash after the card landed: recorded as the card, and '
        'said so', () async {
      reply = paidBy([(33, due)]);
      final result = await repo.submit(ticket(), servedBy: staff, parkedVersion: 4);

      expect(inner.submitted.single.tenders.single.label, 'Card');
      expect(inner.submitted.single.tenders.single.amount, Money(due));
      expect(inner.submitted.single.tenders.single.countsAsCash, isFalse,
          reason: 'the drawer never had this money');
      expect(result.settledAs!.single.typeId, 3);
      expect(events.last, 'settled:5');
    });

    test('retried the same way is an ordinary sale, change and all', () async {
      reply = paidBy([(22, due)]);
      final result = await repo.submit(ticket(), servedBy: staff, parkedVersion: 4);

      expect(result.settledAs, isNull);
      expect(inner.submitted.single.tenders.single.amount, const Money(99999));
    });

    test('the table already looks closed here: asks for this sale only, with '
        'a version nothing can be settled at', () async {
      sendAllFails = const ParkedTicketChanged(5);
      reply = paidBy([(22, due)]);
      await repo.submit(ticket(), servedBy: staff, parkedVersion: 4);

      expect(settled.single['check_version'], PlatformSettlingOrders.askOnlyVersion);
      expect(settled.single['client_transaction_id'], 'sale-1');
      expect(inner.submitted, hasLength(1), reason: 'the paid sale is not lost');
    });

    test('closed by somebody else: nothing recorded, and named as that', () async {
      sendAllFails = const ParkedTicketChanged(5);
      reply = const CloudReply(status: 409, body: {'code': 'ALREADY_SETTLED'});
      await expectLater(repo.submit(ticket(), servedBy: staff, parkedVersion: 4),
          throwsA(isA<CheckChangedElsewhere>()));
      expect(inner.submitted, isEmpty);
    });

    test('no answer to the question is not "somebody else did it"', () async {
      sendAllFails = const ParkedTicketChanged(5);
      for (final silent in [
        const CloudReply.offline(),
        const CloudReply.malformed(200),
        const CloudReply(status: 500),
      ]) {
        reply = silent;
        await expectLater(repo.submit(ticket(), servedBy: staff, parkedVersion: 4),
            throwsA(isA<StateError>()));
      }
      expect(inner.submitted, isEmpty);
    });

    test('paid, then edited to another total: nothing recorded, nothing more '
        'to collect', () async {
      reply = paidBy([(33, 1500)]);
      await expectLater(
        repo.submit(ticket(), servedBy: staff, parkedVersion: 4),
        throwsA(isA<TableAlreadyPaid>()
            .having((e) => e.paid.single.amount, 'paid', const Money(1500))),
      );
      expect(inner.submitted, isEmpty);
    });

    test('paid by a method this till does not have is not guessed at', () async {
      reply = paidBy([(99, due)]);
      await expectLater(repo.submit(ticket(), servedBy: staff, parkedVersion: 4),
          throwsA(isA<StateError>()));
      expect(inner.submitted, isEmpty);
    });
  });

  test('offline is a failure the cashier can retry, and records nothing', () async {
    reply = const CloudReply.offline();

    await expectLater(repo.submit(ticket(), servedBy: staff), throwsStateError);
    expect(inner.submitted, isEmpty);
  });

  test('a payment method the platform does not know stops the sale', () async {
    final t = ticket().copyWith(tenders: [Tender(typeId: 9, label: 'Voucher', amount: const Money(99999))]);

    await expectLater(repo.submit(t, servedBy: staff), throwsStateError);
    expect(settled, isEmpty);
    expect(inner.submitted, isEmpty);
  });

  test('a ticket with no table (counter, takeaway) is the till\'s own sale', () async {
    await repo.submit(ticket(table: null), servedBy: staff, parkedVersion: 2);

    expect(settled, isEmpty);
    expect(inner.submitted, hasLength(1));
    expect(inner.lastParkedVersion, 2);
  });

  // ------------------------------------------------ void (plan 22 §9 B2)

  Ticket twoRounds() => Ticket(
        id: 'visit-1', orderType: OrderType.dineIn, tableId: 5, roundsSent: 2,
        lines: [
          TicketLine(product: coffee, quantity: 2, stage: LineStage.sent, roundNumber: 1),
          TicketLine(product: coffee, quantity: 1, stage: LineStage.sent, roundNumber: 2),
        ],
      );

  test('a table is voided on the platform first, then the waste is recorded '
      'for what the kitchen had', () async {
    final result = await repo.voidOrder(twoRounds(), by: staff, note: 'guest left');

    expect(events, ['void:5']);
    expect(voids.single, {'reason': 'guest left', 'acting_user_id': 7, 'client_op_id': 'visit-1'});
    // The platform had one round: round 2 was only queued here, so no waste.
    final waste = inner.voided.single;
    expect(waste.lines.single.roundNumber, 1);
    expect(waste.totals.total.minor, lessThan(twoRounds().totals.total.minor));
    expect(result.invoiceNumber, 'V-1');
  });

  test('a table changed or closed elsewhere records nothing', () async {
    voidAnswer = () async => throw const ParkedTicketChanged(5);

    await expectLater(repo.voidOrder(twoRounds(), by: staff), throwsA(isA<CheckChangedElsewhere>()));
    expect(inner.voided, isEmpty);
  });

  test('offline the void fails and records nothing', () async {
    voidAnswer = () async => throw const TableVoidFailed('offline', offline: true);

    await expectLater(repo.voidOrder(twoRounds(), by: staff), throwsA(isA<TableVoidFailed>()));
    expect(inner.voided, isEmpty);
  });

  test('a table that never reached the platform has no waste to record', () async {
    voidAnswer = () async => null;

    final result = await repo.voidOrder(twoRounds(), by: staff);
    expect(inner.voided, isEmpty);
    expect(result.invoiceNumber, isNull);
  });

  test('a void with no table stays the till\'s own', () async {
    await repo.voidOrder(ticket(table: null), by: staff);
    expect(events, isEmpty);
    expect(inner.voided, hasLength(1));
  });

  test('a void a supervisor approved acts as the supervisor on the platform', () async {
    const manager = PosStaff(id: 9, name: 'Mona', capabilities: {PosCapability.orderVoid});
    final approval = (Authorization.approve(
      approver: manager,
      capability: PosCapability.orderVoid,
      subject: 'visit-1',
    ) as Allowed).approval!;

    await repo.voidOrder(twoRounds(), by: staff, approval: approval);

    expect(voids.single['acting_user_id'], 9);
  });

  group('a free table bill (XORD-107)', () {
    const free = FreeBill(
      approvedByStaffId: 9,
      approvedByName: 'Mona',
      reasonId: 100,
      reasonCode: 'staff_meal',
      reasonNameEn: 'Staff meal',
      recipient: StaffRecipient(staffId: 12, name: 'Karim'),
      value: Money(2280),
    );
    Ticket given() => ticket(tendered: 0).copyWith(
      tenders: const [],
      freeBill: free,
    );
    late List<(String, int, String)> held;

    setUp(() {
      held = [];
      repo = PlatformSettlingOrders(
        inner: inner,
        settle: (id, body) async {
          events.add('settle');
          settled.add(body);
          return reply;
        },
        sendAll: (t, v) async => 4,
        platformTenderId: (id) async => id == 2 ? 22 : null,
      localTender: (id, amount) async => switch (id) {
        22 => Tender(typeId: 2, label: 'Cash', amount: amount, countsAsCash: true),
        33 => Tender(typeId: 3, label: 'Card', amount: amount),
        _ => null,
      },
        onSettled: (id) => events.add('settled:$id'),
        voidTable: (id, {required reason, required actingUserId, required clientOpId, int? expectedVersion}) async => 1,
        holdFreeBill: (t, version, why) async => held.add((t.id, version, why)),
      );
    });

    test('settles with no payments and the free bill, as the platform '
        'validates it', () async {
      await repo.submit(given(), servedBy: staff);

      final body = settled.single;
      expect(body['payments'], isEmpty);
      expect(body['free_bill'], {
        'approved_by_user_id': 9,
        'reason_code': 'staff_meal',
        'reason': 'Staff meal',
        'recipient': {'kind': 'staff', 'staff_user_id': 12, 'name': 'Karim'},
      });
      expect(inner.submitted.single.freeBill, same(free));
      expect(free.settleRefusedAtVersion, isNull);
      expect(held, isEmpty);
    });

    test('a customer recipient carries name and phone, and no staff id', () {
      final wire = PlatformSettlingOrders.freeBillWire(
        const FreeBill(
          approvedByStaffId: 9,
          approvedByName: 'Mona',
          reasonId: 101,
          reasonCode: 'complaint',
          note: 'cold soup',
          recipient: CustomerRecipient(name: 'Salma', phone: '01001234567'),
          value: Money(2280),
        ),
      );
      expect(wire['reason'], 'cold soup', reason: 'the note, when typed');
      expect(wire['recipient'], {
        'kind': 'customer',
        'name': 'Salma',
        'phone': '01001234567',
      });
    });

    for (final (why, field) in [
      ('an older platform still wants a payment', 'payments'),
      ('the platform total is not 0 (table checks carry no discounts)',
          'free_bill'),
    ]) {
      test('refused because $why: closed here, held for the drain, never '
          'lost', () async {
        reply = CloudReply(status: 422, body: {
          'code': 'VALIDATION_FAILED',
          'message': 'The given data was invalid.',
          'details': {
            'errors': {
              field: ['refused'],
            },
          },
        });

        await repo.submit(given(), servedBy: staff);

        expect(inner.submitted.single.id, 'sale-1');
        expect(
          inner.submitted.single.freeBill!.settleRefusedAtVersion,
          4,
          reason: 'written with the sale, not only by the hold after it',
        );
        expect(held.single.$1, 'sale-1');
        expect(held.single.$2, 4, reason: 'the version it was refused at');
        expect(events.last, 'settled:5');
      });
    }

    test('any other refusal of a free bill restores the ticket, as for money',
        () async {
      reply = CloudReply(status: 403, body: {'code': 'POS_CAPABILITY_MISSING'});

      await expectLater(
        repo.submit(given(), servedBy: staff),
        throwsA(isA<StateError>()),
      );
      expect(inner.submitted, isEmpty);
      expect(held, isEmpty);
    });

    test('a paid table refused on payments is not mistaken for a free bill',
        () async {
      reply = CloudReply(status: 422, body: {
        'code': 'VALIDATION_FAILED',
        'details': {
          'errors': {
            'payments': ['refused'],
          },
        },
      });

      await expectLater(
        repo.submit(ticket(), servedBy: staff),
        throwsA(isA<StateError>()),
      );
      expect(inner.submitted, isEmpty);
      expect(held, isEmpty);
    });
  });
}
