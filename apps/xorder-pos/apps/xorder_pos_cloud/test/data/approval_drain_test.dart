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
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;
import 'package:xorder_pos_cloud/data/cloud/outbox_drain.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// POS-BE-039 on the wire: the supervisor who approved a discount, a price
/// change or a cash movement is named to the platform, which refuses the record
/// when only the cashier is.
void main() {
  group('OutboxDrain.approverJson', () {
    test('names somebody other than the cashier', () {
      expect(OutboxDrain.approverJson(9, 4), {'approved_by_user_id': 9});
      expect(OutboxDrain.approverJson(9, null), {'approved_by_user_id': 9});
    });

    test('says nothing when it was the cashier, or nobody is known', () {
      expect(OutboxDrain.approverJson(4, 4), isEmpty);
      expect(OutboxDrain.approverJson(null, 4), isEmpty);
      expect(OutboxDrain.approverJson(0, 4), isEmpty);
    });
  });

  group('the drain', () {
    if (PgFixture.host == null) {
      test(
        'skipped — set POS_PG_HOST or POS_TEST_ENGINE=sqlite to run',
        () {},
        skip: true,
      );
      return;
    }

    late PgFixture pg;
    late SqlDatabase db;
    late DeploymentConfig cloud;
    late int businessId;
    late int cashier;
    late int mona;
    late int omar;
    late int orderId;
    late int lineId;

    const branchId = 3;
    const terminalId = '0c9adf1e-9e3f-4a2e-b8a5-6a1f6f0f2f10';

    Future<int> insert(String sql, Map<String, Object?> parameters) async =>
        (await db.query(
              pg.config,
              '$sql RETURNING id',
              parameters: parameters,
            )).first[0]!
            as int;

    Future<int> user(String name) => insert(
      'INSERT INTO pos_users (business_id, name, username, pin_salt, pin_hash) '
      "VALUES (@r, @n, @n, 's', 'h')",
      {'r': businessId, 'n': name},
    );

    /// One queued counter sale of one line, rung up by the cashier.
    setUp(() async {
      pg = await PgFixture.open('approval_drain');
      db = pg.database;
      await PosMigrator(db).migrate(pg.config);
      await pg.truncate();
      await db.query(pg.config, 'DELETE FROM pos_businesses');
      cloud = pg.config.copyWith(mode: DeploymentMode.cloud);
      businessId = await insert(
        "INSERT INTO pos_businesses (slug, name) VALUES ('appr', 'Appr')",
        const {},
      );
      cashier = await user('rana');
      mona = await user('mona');
      omar = await user('omar');
      orderId = await insert(
        '''
        INSERT INTO pos_orders (client_transaction_id, business_id, branch_id,
          terminal_id, invoice_number, order_type, currency, exponent,
          subtotal_minor, discount_minor, service_minor, vat_minor,
          total_minor, occurred_at, served_by)
        VALUES (gen_random_uuid(), @r, @b, @t, 'MAADI-000001', 'takeaway',
          'EGP', 2, 10000, 0, 0, 0, 10000, now(), @by)
        ''',
        {'r': businessId, 'b': branchId, 't': terminalId, 'by': cashier},
      );
      lineId = await insert(
        '''
        INSERT INTO pos_order_lines (order_id, line_key, name_snapshot,
          quantity, unit_price_minor, line_total_minor, stage)
        VALUES (@o, 'k1', 'Koshary', 1, 10000, 10000, 'sent')
        ''',
        {'o': orderId},
      );
      await db.query(
        pg.config,
        'INSERT INTO pos_outbox (order_id, client_transaction_id, business_id, '
        '  branch_id) SELECT id, client_transaction_id, business_id, branch_id '
        'FROM pos_orders WHERE id = @o',
        parameters: {'o': orderId},
      );
    });

    tearDown(() => pg.close());

    Future<void> discount({int? line, required int by, int? approved}) =>
        insert(
          '''
          INSERT INTO pos_order_discounts (order_id, order_line_id,
            name_snapshot, kind, value_minor, amount_minor, applied_by,
            approved_by_id)
          VALUES (@o, @l, 'Off', 'fixed', 500, 500, @by, @ok)
          ''',
          {'o': orderId, 'l': line, 'by': by, 'ok': approved},
        );

    Future<void> priceChange({required int by, int? approved}) => insert(
      '''
      INSERT INTO pos_order_line_events (order_id, order_line_id, line_key,
        event, unit_price_before_minor, unit_price_after_minor, user_id,
        approved_by_id, occurred_at)
      VALUES (@o, @l, 'k1', 'price_overridden', 10000, 9000, @by, @ok, now())
      ''',
      {'o': orderId, 'l': lineId, 'by': by, 'ok': approved},
    );

    Future<_Platform> drain({int status = 201}) async {
      final platform = _Platform(status);
      await OutboxDrain(
        database: db,
        config: cloud,
        api: PosCloudApi(
          baseUrl: 'http://127.0.0.1:9',
          client: Dio(BaseOptions(validateStatus: (_) => true))
            ..httpClientAdapter = platform,
        ),
      ).run();
      return platform;
    }

    Map<String, Object?> line(Map<String, Object?> sale) =>
        (sale['lines']! as List).single as Map<String, Object?>;

    test(
      'each discount and price change names the supervisor who approved it',
      () async {
        await discount(line: lineId, by: cashier, approved: mona);
        await discount(by: cashier, approved: omar);
        await priceChange(by: cashier, approved: omar);

        final sale = (await drain()).body('/api/pos/orders');

        expect(sale['acting_user_id'], cashier, reason: 'still their sale');
        expect(line(sale)['discount'], {
          'amount_minor': 500,
          'reason': null,
          'approved_by_user_id': mona,
        });
        expect(sale['order_discount'], {
          'amount_minor': 500,
          'reason': null,
          'approved_by_user_id': omar,
        });
        expect(line(sale)['price_override'], {
          'unit_price_minor': 9000,
          'reason': null,
          'approved_by_user_id': omar,
        });
      },
    );

    test('what the cashier did alone names nobody', () async {
      await discount(line: lineId, by: cashier);
      await discount(by: cashier);
      await priceChange(by: cashier);

      final sale = (await drain()).body('/api/pos/orders');

      expect(jsonEncode(sale), isNot(contains('approved_by_user_id')));
    });

    test('a manager who made the change on a ticket the cashier closed is '
        'named for it', () async {
      await discount(line: lineId, by: mona);
      await discount(by: mona);
      await priceChange(by: mona);

      final sale = (await drain()).body('/api/pos/orders');

      for (final change in [
        line(sale)['discount'],
        line(sale)['price_override'],
        sale['order_discount'],
      ]) {
        expect((change! as Map)['approved_by_user_id'], mona);
      }
    });

    test('several discounts sent as one amount name the latest approval, not '
        "the cashier's own later one", () async {
      await discount(by: cashier, approved: mona);
      await discount(by: cashier, approved: omar);
      await discount(by: cashier);

      final sale = (await drain()).body('/api/pos/orders');

      expect(sale['order_discount'], {
        'amount_minor': 1500,
        'reason': null,
        'approved_by_user_id': omar,
      });
    });

    test('a sale refused for the permission stays queued and goes on a later '
        'pass, still naming the supervisor', () async {
      await discount(by: cashier, approved: mona);

      await drain(status: 403);
      final sale = (await drain()).body('/api/pos/orders');

      expect((sale['order_discount']! as Map)['approved_by_user_id'], mona);
      expect((await drain()).sent, isEmpty, reason: 'delivered once');
    });

    test(
      'a cash movement names its approver, and only when it had one',
      () async {
        await db.query(
          pg.config,
          'INSERT INTO pos_branches (id, business_id, code, name) '
          "VALUES (@b, @r, 'MAADI', 'Maadi')",
          parameters: {'b': branchId, 'r': businessId},
        );
        await db.query(
          pg.config,
          'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
          "VALUES (@t, @r, @b, 'Till')",
          parameters: {'t': terminalId, 'r': businessId, 'b': branchId},
        );
        final shift = await insert(
          'INSERT INTO pos_shifts (business_id, branch_id, terminal_id, '
          '  opened_by, client_transaction_id) '
          'VALUES (@r, @b, @t, @by, gen_random_uuid())',
          {'r': businessId, 'b': branchId, 't': terminalId, 'by': cashier},
        );
        for (final (amount, approved) in [(100, mona), (200, null)]) {
          final id = await insert(
            '''
          INSERT INTO pos_cash_movements (business_id, branch_id, terminal_id,
            shift_id, kind, amount_minor, user_id, approved_by_id,
            client_transaction_id)
          VALUES (@r, @b, @t, @s, 'pay_out', @a, @by, @ok, gen_random_uuid())
          ''',
            {
              'r': businessId,
              'b': branchId,
              't': terminalId,
              's': shift,
              'a': amount,
              'by': cashier,
              'ok': approved,
            },
          );
          await db.query(
            pg.config,
            'INSERT INTO pos_sync_outbox (business_id, branch_id, event_type, '
            '  source_id, client_transaction_id) '
            "SELECT business_id, branch_id, 'cash_movement', id, "
            '  client_transaction_id FROM pos_cash_movements WHERE id = @id',
            parameters: {'id': id},
          );
        }

        final moves = [
          for (final (path, body) in (await drain()).sent)
            if (path == '/api/pos/cash-movements') body,
        ];

        expect(moves, hasLength(2));
        final approved = moves.firstWhere((m) => m['amount_minor'] == 100);
        final alone = moves.firstWhere((m) => m['amount_minor'] == 200);
        expect(approved['acting_user_id'], cashier);
        expect(approved['authorized_by_user_id'], mona);
        expect(alone.containsKey('authorized_by_user_id'), isFalse);
      },
    );
  });
}

/// A platform that gives every request the same answer and remembers it.
class _Platform implements HttpClientAdapter {
  _Platform(this.status);

  final int status;
  final sent = <(String, Map<String, Object?>)>[];

  Map<String, Object?> body(String path) =>
      sent.singleWhere((request) => request.$1 == path).$2;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add((
      options.uri.path,
      jsonDecode(jsonEncode(options.data)) as Map<String, Object?>,
    ));
    return ResponseBody.fromString(
      status == 403
          ? '{"code":"POS_CAPABILITY_MISSING","message":"no"}'
          : '{"data":{"id":8814,"invoice_number":"MAADI-2026-001042"}}',
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
