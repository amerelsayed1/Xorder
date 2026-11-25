import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:xorder_pos_cloud/data/cloud/platform_settling_orders.dart';

class _Inner implements OrdersRepository {
  final submitted = <Ticket>[];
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
  Future<SubmitOrderResult> voidOrder(Ticket t, {required PosStaff by, int? reasonId, String? note, Approval? approval, PosStaff? servedBy, int? parkedVersion}) async =>
      SubmitOrderResult(clientTransactionId: t.id, queued: true);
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

  setUp(() {
    inner = _Inner();
    settled = [];
    events = [];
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
        return 4;
      },
      platformTenderId: (id) async => id == 2 ? 22 : null,
      onSettled: (id) => events.add('settled:$id'),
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
}
