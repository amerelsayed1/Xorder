// Some groups share the PostgreSQL test database: run with the serial
// integration stage, never alongside another database suite.
@Tags(['integration'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/sql/row_reads.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:xorder_pos_cloud/data/cloud/outbox_drain.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-107 on the wire: the `free_bill` object a 0.00 sale carries to the
/// platform, and what the drain does when the platform does not take it.
///
/// UNVERIFIED against a real platform: the shapes here are the platform
/// half's validation rules as read in `StorePosOrderRequest::freeBillRules`
/// and `TableCheckController::settle` on 2026-12-14.
void main() {
  group('OutboxDrain.freeBillJson', () {
    test('a customer: name and phone, no staff id', () {
      expect(
        OutboxDrain.freeBillJson(
          approvedByUserId: 9,
          reasonCode: 'complaint',
          reason: 'cold soup',
          recipientKind: 'customer',
          name: 'Salma',
          phone: '01001234567',
        ),
        {
          'approved_by_user_id': 9,
          'reason_code': 'complaint',
          'reason': 'cold soup',
          'recipient': {
            'kind': 'customer',
            'name': 'Salma',
            'phone': '01001234567',
          },
        },
      );
    });

    test('a staff meal: the staff id, and no empty keys sent as null', () {
      final json = OutboxDrain.freeBillJson(
        approvedByUserId: 9,
        reasonCode: 'staff_meal',
        reason: '  ',
        recipientKind: 'staff',
        staffUserId: 12,
      );
      expect(json.containsKey('reason'), isFalse);
      expect(json['recipient'], {'kind': 'staff', 'staff_user_id': 12});
    });

    test('text is clipped to what the platform accepts', () {
      final json = OutboxDrain.freeBillJson(
        approvedByUserId: 9,
        reasonCode: 'complaint',
        reason: 'x' * 300,
        recipientKind: 'customer',
        name: 'n' * 200,
        phone: '1' * 40,
      );
      expect((json['reason']! as String).length, 255);
      final recipient = json['recipient']! as Map;
      expect((recipient['name'] as String).length, 150);
      expect((recipient['phone'] as String).length, 32);
    });
  });

  group('OutboxDrain.buildOrderRequest', () {
    Map<String, Object?> request({Map<String, Object?>? freeBill}) =>
        OutboxDrain.buildOrderRequest(
          clientTransactionId: 'c',
          branchId: 1,
          orderType: 'takeaway',
          currency: 'EGP',
          exponent: 2,
          occurredAt: DateTime.utc(2026, 12, 14),
          subtotalMinor: 10000,
          discountMinor: 10000,
          serviceMinor: 0,
          vatMinor: 0,
          totalMinor: 0,
          lines: const [],
          payments: const [],
          freeBill: freeBill,
        );

    test('carries free_bill when there is one', () {
      expect(request(freeBill: {'reason_code': 'x'})['free_bill'], {
        'reason_code': 'x',
      });
    });

    test('leaves the key out entirely on every other sale, so the payload '
        'and its idempotency hash are what they always were', () {
      expect(request().containsKey('free_bill'), isFalse);
    });
  });

  group('OutboxDrain.refusesFreeBillSettle', () {
    CloudReply refused(Map<String, Object?> errors, {int status = 422}) =>
        CloudReply(
          status: status,
          body: {
            'code': 'VALIDATION_FAILED',
            'details': {'errors': errors},
          },
        );

    test('an older platform wanting a payment', () {
      expect(
        OutboxDrain.refusesFreeBillSettle(refused({'payments': ['min']})),
        isTrue,
      );
    });

    test('a platform total that is not 0', () {
      expect(
        OutboxDrain.refusesFreeBillSettle(refused({'free_bill': ['total']})),
        isTrue,
      );
      expect(
        OutboxDrain.refusesFreeBillSettle(
          refused({'free_bill.recipient.phone': ['required']}),
        ),
        isTrue,
      );
    });

    test('not anything else', () {
      expect(
        OutboxDrain.refusesFreeBillSettle(refused({'check_version': ['x']})),
        isFalse,
      );
      expect(
        OutboxDrain.refusesFreeBillSettle(
          refused({'payments': ['x']}, status: 409),
        ),
        isFalse,
      );
      expect(
        OutboxDrain.refusesFreeBillSettle(
          const CloudReply(status: 403, body: {'code': 'POS_CAPABILITY_MISSING'}),
        ),
        isFalse,
      );
    });
  });

  group('the drain', () {
    if (PgFixture.host == null) {
      test('skipped — set POS_PG_HOST to run', () {}, skip: true);
      return;
    }

    late PgFixture pg;
    late SqlDatabase db;
    late DeploymentConfig cloud;
    late int businessId;
    late int approverId;
    late int cashierId;
    late int reasonId;
    var invoice = 0;

    const branchId = 3;
    const terminalId = '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f10';

    setUp(() async {
      pg = await PgFixture.open('free_bill_drain');
      db = pg.database;
      await PosMigrator(db).migrate(pg.config);
      await pg.truncate();
      await db.query(pg.config, 'DELETE FROM pos_businesses');
      cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
      businessId = (await db.query(
        pg.config,
        "INSERT INTO pos_businesses (slug, name) VALUES ('free', 'Free') "
        'RETURNING id',
      )).first[0]! as int;
      approverId = (await db.query(
        pg.config,
        'INSERT INTO pos_users (business_id, name, username, pin_salt, '
        "pin_hash) VALUES (@r, 'Mona', 'mona', 's', 'h') RETURNING id",
        parameters: {'r': businessId},
      )).first[0]! as int;
      cashierId = (await db.query(
        pg.config,
        'INSERT INTO pos_users (business_id, name, username, pin_salt, '
        "pin_hash) VALUES (@r, 'Rana', 'rana', 's', 'h') RETURNING id",
        parameters: {'r': businessId},
      )).first[0]! as int;
      reasonId = (await db.query(
        pg.config,
        'INSERT INTO pos_reason_codes (business_id, scope, code, name_en) '
        "VALUES (@r, 'free_bill', 'complaint', 'Complaint compensation') "
        'RETURNING id',
        parameters: {'r': businessId},
      )).first[0]! as int;
    });

    tearDown(() => pg.close());

    /// A 0.00 sale closed as a free bill and queued. [tableId] makes it a
    /// table's; [held] puts it on the retried hold at check version 4, as
    /// the table-settling repository leaves it.
    Future<({int outboxId, String client})> queueFreeBill({
      int? tableId,
      bool held = false,
      int? refusedAt,
    }) async {
      invoice++;
      final orderId = (await db.query(
        pg.config,
        '''
        INSERT INTO pos_orders (client_transaction_id, business_id, branch_id,
          terminal_id, invoice_number, order_type, table_id, currency,
          exponent, subtotal_minor, discount_minor, service_minor, vat_minor,
          total_minor, occurred_at, served_by)
        VALUES (gen_random_uuid(), @r, @b, @t, @invoice, @type, @table, 'EGP',
          2, 10000, 10000, 0, 0, 0, now(), @by)
        RETURNING id
        ''',
        parameters: {
          'r': businessId,
          'b': branchId,
          't': terminalId,
          'invoice': 'MAADI-${invoice.toString().padLeft(6, '0')}',
          'type': tableId == null ? 'takeaway' : 'dine_in',
          'table': tableId,
          'by': cashierId,
        },
      )).first[0]! as int;
      await db.query(
        pg.config,
        'INSERT INTO pos_order_free_bills (order_id, business_id, approved_by, '
        '  approved_by_name, reason_id, reason_code, recipient_kind, '
        '  recipient_name, recipient_phone, value_minor, '
        '  platform_check_version) '
        "VALUES (@o, @r, @by, 'Mona', @reason, 'complaint', 'customer', "
        "  'Salma', '01001234567', 11400, @refusedAt)",
        parameters: {
          'o': orderId,
          'r': businessId,
          'by': approverId,
          'reason': reasonId,
          'refusedAt': refusedAt,
        },
      );
      final row = (await db.query(
        pg.config,
        'INSERT INTO pos_outbox (order_id, client_transaction_id, business_id, '
        '  branch_id) SELECT id, client_transaction_id, business_id, branch_id '
        'FROM pos_orders WHERE id = @o '
        'RETURNING id, client_transaction_id::text',
        parameters: {'o': orderId},
      )).first;
      final client = row[1]! as String;
      if (held) {
        await OutboxDrain.holdFreeBillSettle(
          db,
          pg.config,
          clientTransactionId: client,
          businessId: businessId,
          checkVersion: 4,
          why: '422 VALIDATION_FAILED',
        );
      }
      return (outboxId: row[0]! as int, client: client);
    }

    Future<List<Object?>> outboxRow(int id) async => (await db.query(
      pg.config,
      'SELECT delivered_at, quarantined_at, quarantine_code, last_error, '
      '       attempts, totals_mismatch '
      'FROM pos_outbox WHERE id = @id',
      parameters: {'id': id},
    )).first;

    Future<DrainReport> drain(
      _Routed platform, {
      Future<int?> Function(int tableId, int checkVersion)? landDiscounts,
    }) => OutboxDrain(
      database: db,
      config: cloud,
      api: PosCloudApi(
        baseUrl: 'http://127.0.0.1:9',
        client: Dio(BaseOptions(validateStatus: (_) => true))
          ..httpClientAdapter = platform,
      ),
      landTableDiscounts: landDiscounts,
    ).run();

    String accepted(String status) => jsonEncode({
      'data': {
        'id': 8814,
        'invoice_number': 'MAADI-2026-001042',
        'settlement_status': status,
      },
    });

    const refusedOnFreeBill =
        '{"code":"VALIDATION_FAILED","message":"invalid",'
        '"details":{"errors":{"free_bill":["total is not 0"]}}}';

    test('a counter free bill carries free_bill on its first delivery',
        () async {
      final sale = await queueFreeBill();
      final platform = _Routed({
        '/api/pos/orders': [(201, accepted('PAID'))],
      });

      final report = await drain(platform);

      expect(report.delivered, 1);
      final sent = platform.sent.single;
      expect(sent.$1, '/api/pos/orders');
      expect(sent.$2['client_transaction_id'], sale.client);
      expect(sent.$2['payments'], isEmpty);
      expect(sent.$2['free_bill'], {
        'approved_by_user_id': approverId,
        'reason_code': 'complaint',
        'reason': 'Complaint compensation',
        'recipient': {
          'kind': 'customer',
          'name': 'Salma',
          'phone': '01001234567',
        },
      });
      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNotNull, reason: 'delivered');
      expect(row[3], isNull);
      expect(readBool(row[5]), isFalse);
    });

    test('a platform that booked it unpaid has the order but not the free '
        'bill: delivered, flagged, not resent', () async {
      final sale = await queueFreeBill();
      final platform = _Routed({
        '/api/pos/orders': [(201, accepted('UNPAID'))],
      });

      await drain(platform);

      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNotNull, reason: 'the order is on the platform');
      expect(row[3] as String, startsWith(OutboxDrain.freeBillNotRecognised));
      expect(readBool(row[5]), isTrue, reason: 'for the reconciliation view');

      // A second pass sends nothing: a resend under the same key with a
      // different body is IDEMPOTENCY_PAYLOAD_MISMATCH, and one with the same
      // body is a replay of the unpaid order.
      final again = _Routed({});
      await drain(again);
      expect(again.sent, isEmpty);
    });

    test('a held free table bill retries the SETTLE, never the order, and '
        'stays held while refused', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      final platform = _Routed({
        '/api/pos/tables/5/settle': [(422, refusedOnFreeBill)],
      });

      final report = await drain(platform);

      expect(report.quarantined, 1);
      expect(platform.sent, hasLength(1));
      final (path, body) = platform.sent.single;
      expect(path, '/api/pos/tables/5/settle');
      expect(body['check_version'], 4);
      expect(body['client_transaction_id'], sale.client);
      expect(
        body['acting_user_id'],
        cashierId,
        reason: 'the cashier who closed it, as the till itself settles; the '
            'approver goes in free_bill',
      );
      expect((body['free_bill']! as Map)['approved_by_user_id'], approverId);
      expect(body['payments'], isEmpty);
      expect((body['free_bill']! as Map)['reason_code'], 'complaint');

      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNull, reason: 'not delivered');
      expect(row[1], isNotNull, reason: 'still held');
      expect(row[2], OutboxDrain.freeBillSettleHeld, reason: 'and retried');
      expect(row[4], 1);
    });

    test('"too many requests" on the settle blames nobody', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      final report = await drain(
        _Routed({
          '/api/pos/tables/5/settle': [(429, '{"message":"slow down"}')],
        }),
      );
      expect(report.throttled, isTrue);
      final row = await outboxRow(sale.outboxId);
      expect((row[2], row[4]), (OutboxDrain.freeBillSettleHeld, 0));
    });

    test('once the platform settles it, the order follows as a replay and '
        'the hold is cleared', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      final platform = _Routed({
        '/api/pos/tables/5/settle': [(201, accepted('PAID'))],
        '/api/pos/orders': [(200, accepted('PAID'))],
      });

      final report = await drain(platform);

      expect(report.delivered, 1);
      expect([for (final s in platform.sent) s.$1], [
        '/api/pos/tables/5/settle',
        '/api/pos/orders',
      ]);
      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNotNull);
      expect(row[1], isNull);
      expect(row[2], isNull);
    });

    test('a table changed on the platform since is held for a person, and '
        'not asked again', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      await drain(
        _Routed({
          '/api/pos/tables/5/settle': [(409, '{"code":"CHECK_CHANGED"}')],
        }),
      );

      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNull);
      expect(row[2], OutboxDrain.freeBillCheckChanged);

      final again = _Routed({});
      await drain(again);
      expect(again.sent, isEmpty);
    });

    test('a till that died between recording the sale and holding it still '
        'settles first, and never sends the order alone', () async {
      // The refused version is on the free bill row (written with the sale);
      // the outbox row never got its quarantine.
      final sale = await queueFreeBill(tableId: 5, refusedAt: 4);
      final platform = _Routed({
        '/api/pos/tables/5/settle': [(422, refusedOnFreeBill)],
      });

      await drain(platform);

      expect([for (final s in platform.sent) s.$1], [
        '/api/pos/tables/5/settle',
      ]);
      expect(platform.sent.single.$2['check_version'], 4);
      final row = await outboxRow(sale.outboxId);
      expect(row[0], isNull);
      expect(row[2], OutboxDrain.freeBillSettleHeld);
    });

    test('a settled table bill whose order then failed is not settled twice',
        () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      await drain(
        _Routed({
          '/api/pos/tables/5/settle': [(201, accepted('PAID'))],
          '/api/pos/orders': [(503, '{"code":"UNAVAILABLE"}')],
        }),
      );
      final next = _Routed({
        '/api/pos/orders': [(200, accepted('PAID'))],
      });
      await drain(next);

      expect([for (final s in next.sent) s.$1], ['/api/pos/orders']);
      expect((await outboxRow(sale.outboxId))[0], isNotNull);
    });

    test('a table comped by discount lands its held discounts first, at the '
        'refused version, and settles at the version they made', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      final asked = <(int, int)>[];
      final platform = _Routed({
        '/api/pos/tables/5/settle': [(201, accepted('PAID'))],
        '/api/pos/orders': [(200, accepted('PAID'))],
      });

      final report = await drain(
        platform,
        landDiscounts: (table, version) async {
          asked.add((table, version));
          return 6;
        },
      );

      expect(asked, [(5, 4)]);
      expect(platform.sent.first.$1, '/api/pos/tables/5/settle');
      expect(platform.sent.first.$2['check_version'], 6);
      expect(report.delivered, 1);
      expect((await outboxRow(sale.outboxId))[0], isNotNull);
    });

    test('discounts landed but the settle still refused: the next pass '
        'settles at the version they made, not the one they moved past',
        () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      await drain(
        _Routed({
          '/api/pos/tables/5/settle': [(422, refusedOnFreeBill)],
        }),
        landDiscounts: (table, version) async => 6,
      );
      final version = (await db.query(
        pg.config,
        'SELECT platform_check_version FROM pos_order_free_bills f '
        'JOIN pos_outbox ob ON ob.order_id = f.order_id WHERE ob.id = @id',
        parameters: {'id': sale.outboxId},
      )).first[0];
      expect(version, 6);
      expect((await outboxRow(sale.outboxId))[2], OutboxDrain.freeBillSettleHeld);

      final next = _Routed({
        '/api/pos/tables/5/settle': [(201, accepted('PAID'))],
        '/api/pos/orders': [(200, accepted('PAID'))],
      });
      // Nothing left to land this time.
      await drain(next, landDiscounts: (table, version) async => null);

      expect(next.sent.first.$2['check_version'], 6);
    });

    test('offline, nothing moves and the hold stays', () async {
      final sale = await queueFreeBill(tableId: 5, held: true);
      final report = await drain(_Routed({}, offline: true));

      expect(report.wentOffline, isTrue);
      final row = await outboxRow(sale.outboxId);
      expect(row[2], OutboxDrain.freeBillSettleHeld);
      expect(row[4], 0);
    });
  });
}

/// A platform answering by path, each path with its own queue of replies.
/// [offline] fails every request the way an unreachable host does.
class _Routed implements HttpClientAdapter {
  _Routed(Map<String, List<(int, String)>> replies, {this.offline = false})
    : _replies = {
        for (final e in replies.entries) e.key: [...e.value],
      };

  final Map<String, List<(int, String)>> _replies;
  final bool offline;

  /// Every request, in order: its path and its body.
  final sent = <(String, Map<String, Object?>)>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final path = options.uri.path;
    sent.add((path, Map<String, Object?>.from(options.data as Map)));
    final queue = _replies[path];
    if (queue == null || queue.isEmpty) {
      throw StateError('unscripted request to $path');
    }
    final (status, body) = queue.removeAt(0);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
