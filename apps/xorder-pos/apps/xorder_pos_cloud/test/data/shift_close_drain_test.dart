@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/security/pin_hash.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:xorder_pos_cloud/data/cloud/outbox_drain.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/postgres_shift_repository.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/shift.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';
import 'package:shared_module/data/sql/sql.dart' show Sql, SqlDatabase;

/// What a shift's close looks like on the wire.
///
/// The platform computes expected cash itself, from the payments it attributed
/// to the shift, and answers 422 `VALIDATION_FAILED` to a close whose count
/// differs unless `variance_reason` comes with it. The drain quarantines that
/// 422 for good, so a close sent without a reason that the platform disagreed
/// with stayed open on the dashboard forever (audit, 17 Oct 2026). These tests
/// drive the real drain over a real database and read what the platform would
/// have been sent.
void main() {
  if (PgFixture.host == null) {
    test('shift close drain (skipped — set POS_PG_HOST to run)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late DeploymentConfig cloud;
  late int businessId;
  late int branchId;
  late String terminalId;
  late PosStaff sara;

  setUp(() async {
    pg = await PgFixture.open('shift_close_drain');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');
    cloud = pg.config.copyWith(mode: DeploymentMode.cloud);

    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('close-drain', 'Close Drain') RETURNING id",
    )).first[0] as int;
    branchId = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) VALUES (@r, 'CLD', 'Close') RETURNING id",
      parameters: {'r': businessId},
    )).first[0] as int;
    terminalId = (await db.query(
      pg.config,
      'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
      "VALUES (gen_random_uuid(), @r, @b, 'Counter 1') RETURNING id::text",
      parameters: {'r': businessId, 'b': branchId},
    )).first[0] as String;

    final salt = PinHash.newSalt();
    final row = await db.query(
      pg.config,
      'INSERT INTO pos_users (business_id, branch_id, name, username, pin_salt, pin_hash) '
      "VALUES (@r, @b, 'Sara M.', 'sara', @s, @h) RETURNING id",
      parameters: {
        'r': businessId,
        'b': branchId,
        's': salt,
        'h': await PinHash.hash('1111', salt),
      },
    );
    sara = PosStaff(
      id: row.first[0] as int,
      name: 'Sara M.',
      role: const PosRole(
        id: 1,
        code: SystemRoles.cashierCode,
        nameEn: 'Cashier',
        capabilities: SystemRoles.cashier,
      ),
    );
  });

  tearDown(() => pg.close());

  PostgresShiftRepository shifts() => PostgresShiftRepository(
        database: db,
        config: cloud,
        businessId: businessId,
        branchId: branchId,
        terminalId: terminalId,
      );

  /// Run the drain once and hand back the one close the platform was sent.
  Future<(DrainReport, Map<String, Object?>)> drainOneClose() async {
    final api = _RecordingApi();
    final report = await OutboxDrain(database: db, config: cloud, api: api).run();
    expect(api.closes, hasLength(1), reason: 'one shift, one close');
    return (report, api.closes.single);
  }

  test('a close the till finds short carries the till\'s own figures', () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    await shifts().close(shift: shift, by: sara, countedCash: Money(49500));

    final (report, close) = await drainOneClose();

    expect(close['counted_cash_minor'], 49500);
    expect(close['variance_reason'], isA<String>());
    expect(close['variance_reason'], contains('counted 49500'));
    expect(close['variance_reason'], contains('expected 50000'));
    expect(report.quarantined, 0);
  });

  test('a close that balances on the till still carries a reason', () async {
    // The case the audit found: the till saw no variance, the platform did —
    // two sales it had stamped with no shift. A reason sent only when the till
    // saw a variance would not have helped.
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    await shifts().close(shift: shift, by: sara, countedCash: Money(50000));

    final (_, close) = await drainOneClose();

    expect(close['variance_reason'], isA<String>());
    expect((close['variance_reason'] as String).trim(), isNotEmpty);
  });

  test('the cashier\'s note, when there is one, is what the platform reads',
      () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    await shifts().close(
      shift: shift,
      by: sara,
      countedCash: Money(49500),
      note: 'Short 5 EGP — change given twice',
    );

    final (_, close) = await drainOneClose();

    expect(close['variance_reason'], 'Short 5 EGP — change given twice');
  });

  /// One sale on [shiftId], queued for the platform. Returns (order id, outbox id).
  Future<(int, int)> queueSale(int shiftId, int n) async {
    final orderId = (await db.query(
      pg.config,
      '''
      INSERT INTO pos_orders (client_transaction_id, business_id, branch_id,
        terminal_id, invoice_number, order_type, currency, exponent,
        subtotal_minor, service_minor, vat_minor, total_minor, occurred_at,
        shift_id)
      VALUES (gen_random_uuid(), @r, @b, @t::uuid, @invoice, 'takeaway', 'EGP', 2,
        10000, 0, 1400, 11400, now(), @shift)
      RETURNING id
      ''',
      parameters: {
        'r': businessId,
        'b': branchId,
        't': terminalId,
        'invoice': 'CLX-${n.toString().padLeft(6, '0')}',
        'shift': shiftId,
      },
    )).first[0]! as int;
    final outboxId = (await db.query(
      pg.config,
      'INSERT INTO pos_outbox (order_id, client_transaction_id, business_id, '
      '  branch_id) SELECT id, client_transaction_id, business_id, branch_id '
      'FROM pos_orders WHERE id = @o RETURNING id',
      parameters: {'o': orderId},
    )).first[0]! as int;
    return (orderId, outboxId);
  }

  test('XORD-066: a sale the platform keeps refusing does not hold the close for ever',
      () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    await queueSale(shift.id, 1);
    await shifts().close(shift: shift, by: sara, countedCash: Money(50000));

    // The platform answers "not now" (a code the till defers on) every time.
    final api = _RecordingApi(orderReply: const CloudReply(status: 503, body: {'error': {'code': 'BUSY'}}));
    final drain = OutboxDrain(database: db, config: cloud, api: api);

    for (var pass = 1; pass < OutboxDrain.closeWaitsForAttempts; pass++) {
      await drain.run();
      expect(api.closes, isEmpty, reason: 'pass $pass: the sale is only late so far');
    }
    await drain.run(); // the refusal that makes it stuck
    expect(api.closes, hasLength(1),
        reason: 'a stuck sale must not leave the shift open on the platform for good');
  });

  test('XORD-066: a refund waiting behind a held sale does not hold the close', () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    final (orderId, outboxId) = await queueSale(shift.id, 1);
    await db.query(
      pg.config,
      "UPDATE pos_outbox SET quarantined_at = now(), quarantine_code = 'VALIDATION_FAILED' WHERE id = @id",
      parameters: {'id': outboxId},
    );
    await db.query(
      pg.config,
      'INSERT INTO pos_tender_types (id, business_id, platform_id, code, name_en, kind, counts_as_cash) '
      "VALUES (100, @r, 2, 'platform-2', 'Cash', 'cash', true)",
      parameters: {'r': businessId},
    );
    // One transaction: the database checks, at commit, that a refund's tenders
    // foot to its total.
    await db.runTx(pg.config, (tx) async {
      final refundId = (await tx.execute(
        Sql.named(
          'INSERT INTO pos_refunds (client_refund_id, business_id, branch_id, '
          '  terminal_id, order_id, shift_id, kind, subtotal_minor, service_minor, vat_minor, '
          '  total_minor, refunded_by) '
          "VALUES (gen_random_uuid(), @r, @b, @t::uuid, @o, @s, 'partial', 5000, 0, 0, 5000, @by) "
          'RETURNING id',
        ),
        parameters: {
          'r': businessId, 'b': branchId, 't': terminalId, 'o': orderId,
          's': shift.id, 'by': sara.id,
        },
      )).first[0]! as int;
      await tx.execute(
        Sql.named(
          'INSERT INTO pos_refund_payments (refund_id, tender_type_id, label, amount_minor) '
          "SELECT @refund, max(id), 'Cash', 5000 FROM pos_tender_types",
        ),
        parameters: {'refund': refundId},
      );
      await tx.execute(
        Sql.named(
          'INSERT INTO pos_sync_outbox (business_id, branch_id, event_type, source_id, '
          "  client_transaction_id) SELECT business_id, branch_id, 'refund', id, client_refund_id "
          'FROM pos_refunds WHERE id = @id',
        ),
        parameters: {'id': refundId},
      );
    });
    await shifts().close(shift: shift, by: sara, countedCash: Money(50000));

    final api = _RecordingApi();
    await OutboxDrain(database: db, config: cloud, api: api).run();

    expect(api.orders, isEmpty, reason: 'the sale is held for a person');
    expect(api.closes, hasLength(1));
  });

  test('XORD-066: a close waits until every sale of its shift has reached the platform',
      () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    // More sales than one pass sends (OutboxDrain.passLimit), all on this shift,
    // all queued while the till was offline.
    const sales = OutboxDrain.passLimit + 1;
    for (var i = 1; i <= sales; i++) {
      final orderId = (await db.query(
        pg.config,
        '''
        INSERT INTO pos_orders (client_transaction_id, business_id, branch_id,
          terminal_id, invoice_number, order_type, currency, exponent,
          subtotal_minor, service_minor, vat_minor, total_minor, occurred_at,
          shift_id)
        VALUES (gen_random_uuid(), @r, @b, @t::uuid, @invoice, 'takeaway', 'EGP', 2,
          10000, 0, 1400, 11400, now(), @shift)
        RETURNING id
        ''',
        parameters: {
          'r': businessId,
          'b': branchId,
          't': terminalId,
          'invoice': 'CLD-${i.toString().padLeft(6, '0')}',
          'shift': shift.id,
        },
      )).first[0]! as int;
      await db.query(
        pg.config,
        'INSERT INTO pos_outbox (order_id, client_transaction_id, business_id, '
        '  branch_id) SELECT id, client_transaction_id, business_id, branch_id '
        'FROM pos_orders WHERE id = @o',
        parameters: {'o': orderId},
      );
    }
    await shifts().close(shift: shift, by: sara, countedCash: Money(50000));

    final api = _RecordingApi();
    final drain = OutboxDrain(database: db, config: cloud, api: api);

    final first = await drain.run();
    expect(api.orders, hasLength(OutboxDrain.passLimit));
    expect(api.closes, isEmpty,
        reason: 'one sale of the shift is still on the till; closing now would '
            'leave it off the platform\'s shift');
    expect(first.deferred, greaterThanOrEqualTo(1));
    expect(first.quarantined, 0);

    await drain.run();
    expect(api.orders, hasLength(sales));
    expect(api.closes, hasLength(1));
    expect(api.log.last, 'close',
        reason: 'the close is the last thing the platform hears about the shift');
  });

  test('a shift closed offline goes up sales first on the pass that finds the '
      'platform back (pos-reconnect-sync)', () async {
    final shift = await shifts().open(by: sara, openingFloat: Money(50000));
    await queueSale(shift.id, 1);
    await queueSale(shift.id, 2);
    await shifts().close(shift: shift, by: sara, countedCash: Money(50000));

    // The passes the sales asked for while nobody was there.
    final away = _RecordingApi(orderReply: const CloudReply.offline());
    for (var i = 0; i < OutboxDrain.closeWaitsForAttempts + 1; i++) {
      await OutboxDrain(database: db, config: cloud, api: away).run();
    }
    expect(away.closes, isEmpty);

    final back = _RecordingApi();
    await OutboxDrain(database: db, config: cloud, api: back)
        .run(restRefused: true);
    expect(back.log, ['order', 'order', 'close']);
  });
}

class _RecordingApi extends PosCloudApi {
  _RecordingApi({this.orderReply}) : super(baseUrl: 'http://127.0.0.1:9');

  /// What the platform answers to a sale; null accepts it.
  final CloudReply? orderReply;

  final closes = <Map<String, Object?>>[];
  final orders = <Map<String, Object?>>[];
  final log = <String>[];
  var _ids = 0;

  @override
  Future<CloudReply> submitOrder(Map<String, Object?> request) async {
    orders.add(request);
    log.add('order');
    if (orderReply != null) return orderReply!;
    return CloudReply(status: 201, body: {'data': {'id': ++_ids, 'invoice_number': null}});
  }

  @override
  Future<CloudReply> openShift(Map<String, Object?> request) async =>
      const CloudReply(status: 201, body: {'data': {'id': 1}});

  @override
  Future<CloudReply> closeShift(
    String shiftClientId,
    Map<String, Object?> request,
  ) async {
    closes.add(request);
    log.add('close');
    return const CloudReply(status: 200, body: {'data': {'id': 1}});
  }
}
