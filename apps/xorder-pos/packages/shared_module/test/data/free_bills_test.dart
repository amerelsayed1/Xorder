@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/security/pin_hash.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/data/postgres/pos_database.dart';
import 'package:shared_module/data/postgres/postgres_order_history_repository.dart';
import 'package:shared_module/data/postgres/postgres_orders_repository.dart';
import 'package:shared_module/data/postgres/postgres_shift_repository.dart';
import 'package:shared_module/data/sql/sql.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/reason_code.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/authorization.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:uuid/uuid.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';

/// XORD-107 in the database: the free bill is written with its sale, read back
/// by history, counted by the shift — and the rule that a free bill took
/// nothing holds when the repository is gone round in raw SQL.
void main() {
  if (PgFixture.host == null) {
    test('free bills (skipped — set POS_PG_HOST to run)', () {}, skip: true);
    return;
  }

  late PgFixture pg;
  late SqlDatabase db;
  late int businessId;
  late int branchId;
  late String terminalId;
  late PosStaff cashier;
  late PosStaff supervisor;
  late Map<String, ReasonCode> reasons;

  setUp(() async {
    pg = await PgFixture.open('free_bills');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);
    await pg.truncate();
    await db.query(pg.config, 'DELETE FROM pos_businesses');

    businessId = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('free', 'Free') "
      'RETURNING id',
    )).first[0]! as int;
    branchId = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) "
      "VALUES (@r, 'FRE', 'Free') RETURNING id",
      parameters: {'r': businessId},
    )).first[0]! as int;
    terminalId = (await db.query(
      pg.config,
      'INSERT INTO pos_terminals (id, business_id, branch_id, name) '
      "VALUES (gen_random_uuid(), @r, @b, 'Counter') RETURNING id::text",
      parameters: {'r': businessId, 'b': branchId},
    )).first[0]! as String;

    Future<int> user(String name, String username) async {
      final salt = PinHash.newSalt();
      return (await db.query(
        pg.config,
        'INSERT INTO pos_users (business_id, branch_id, name, username, '
        'pin_salt, pin_hash) VALUES (@r, @b, @n, @u, @s, @h) RETURNING id',
        parameters: {
          'r': businessId,
          'b': branchId,
          'n': name,
          'u': username,
          's': salt,
          'h': await PinHash.hash('1111', salt),
        },
      )).first[0]! as int;
    }

    cashier = PosStaff(
      id: await user('Rana A.', 'rana'),
      name: 'Rana A.',
      role: const PosRole(
        id: 1,
        code: SystemRoles.cashierCode,
        nameEn: 'Cashier',
        capabilities: SystemRoles.cashier,
      ),
    );
    supervisor = PosStaff(
      id: await user('Hany S.', 'hany'),
      name: 'Hany S.',
      capabilities: const {PosCapability.discountApply},
    );

    // The business's own list, as setup seeds it.
    await LocalBootstrap(db).seedReasonCodes(pg.config, businessId);
    final rows = await db.query(
      pg.config,
      'SELECT id, code, name_en, name_ar FROM pos_reason_codes '
      "WHERE business_id = @r AND scope = 'free_bill'",
      parameters: {'r': businessId},
    );
    reasons = {
      for (final row in rows)
        row[1]! as String: ReasonCode(
          id: row[0]! as int,
          scope: ReasonScope.freeBill,
          code: row[1]! as String,
          nameEn: row[2]! as String,
          nameAr: row[3] as String?,
        ),
    };
  });

  tearDown(() => pg.close());

  PostgresOrdersRepository orders() => PostgresOrdersRepository(
    database: db,
    config: pg.config,
    context: PosWriteContext(
      businessId: businessId,
      branchId: branchId,
      terminalId: terminalId,
      branchCode: 'FRE',
    ),
  );

  PostgresShiftRepository shifts() => PostgresShiftRepository(
    database: db,
    config: pg.config,
    businessId: businessId,
    branchId: branchId,
    terminalId: terminalId,
  );

  /// One sandwich at 100.00, comped whole.
  Ticket comped() {
    var t = TicketEngine.addLine(
      Ticket(id: const Uuid().v4(), orderType: OrderType.takeaway),
      const Product(
        id: 1,
        categoryId: 1,
        nameEn: 'Sandwich',
        price: Money(10000),
      ),
    ).ticket!;
    return TicketEngine.applyCustomDiscount(
      t,
      name: 'Comp',
      kind: DiscountKind.percentage,
      appliedBy: cashier.id,
      valueBp: 10000,
      lineKey: t.lines.single.key,
    ).ticket!;
  }

  Ticket closeFree(Ticket t, FreeBillRequest request) {
    final approval =
        (Authorization.approve(
                  approver: supervisor,
                  capability: PosCapability.discountApply,
                  subject: t.id,
                )
                as Allowed)
            .approval;
    final result = TicketEngine.closeWithNothingDue(
      t,
      freeBill: request,
      approval: approval,
    );
    expect(result.isOk, isTrue, reason: '${result.refusal}');
    return result.ticket!;
  }

  group('through the repository', () {
    test('the seeded list has the four reasons, staff meal by its code', () {
      expect(
        reasons.keys.toSet(),
        {'staff_meal', 'complaint', 'owner_guest', 'promotion'},
      );
    });

    test('a free bill is written with its sale and reads back from history',
        () async {
      final ticket = closeFree(
        comped(),
        FreeBillRequest(
          reason: reasons['complaint'],
          note: 'cold soup',
          recipient: const CustomerRecipient(name: 'Salma', phone: '0100 123'),
        ),
      );
      final result = await orders().submit(ticket, servedBy: cashier);

      final detail = await PostgresOrderHistoryRepository(
        database: db,
        config: pg.config,
        businessId: businessId,
        branchId: branchId,
      ).detail(result.serverId!);
      final free = detail!.freeBill!;
      expect(free.approvedByStaffId, supervisor.id);
      expect(free.approvedByName, 'Hany S.');
      expect(free.reasonCode, 'complaint');
      expect(free.reasonId, reasons['complaint']!.id);
      expect(free.reasonNameEn, 'Complaint compensation');
      expect(free.reasonNameAr, 'تعويض عن شكوى');
      expect(free.note, 'cold soup');
      final who = free.recipient as CustomerRecipient;
      expect(who.name, 'Salma');
      expect(who.phone, '0100123');
      expect(free.value, ticket.freeBill!.value);
      // 100.00 and the 14% VAT it would have carried: what the customer
      // would have paid, not the menu price.
      expect(free.value.minor, 11400);
      expect(detail.payments, isEmpty);
      expect(detail.order.total.isZero, isTrue);
    });

    test('a staff meal names the member of staff', () async {
      final ticket = closeFree(
        comped(),
        FreeBillRequest(
          reason: reasons['staff_meal'],
          recipient: StaffRecipient(staffId: cashier.id, name: cashier.name),
        ),
      );
      final result = await orders().submit(ticket, servedBy: cashier);
      final rows = await db.query(
        pg.config,
        'SELECT recipient_kind, recipient_user_id, recipient_phone '
        'FROM pos_order_free_bills WHERE order_id = @o',
        parameters: {'o': result.serverId},
      );
      expect(rows.single[0], 'staff');
      expect(rows.single[1], cashier.id);
      expect(rows.single[2], isNull);
    });

    test("the shift's Z report counts free bills and what they were worth",
        () async {
      final shift = await shifts().open(by: cashier, openingFloat: Money.zero);
      for (var i = 0; i < 2; i++) {
        await orders().submit(
          closeFree(
            comped(),
            FreeBillRequest(
              reason: reasons['promotion'],
              recipient: const CustomerRecipient(name: 'A', phone: '0100'),
            ),
          ),
          servedBy: cashier,
        );
      }
      // And one sale that was paid, which is not a free bill.
      var paid = TicketEngine.addLine(
        Ticket(id: const Uuid().v4(), orderType: OrderType.takeaway),
        const Product(id: 1, categoryId: 1, nameEn: 'S', price: Money(5000)),
      ).ticket!;
      paid = TicketEngine.addTender(
        paid,
        typeId: 1,
        label: 'Cash',
        countsAsCash: true,
      ).ticket!;
      await orders().submit(paid, servedBy: cashier);

      final summary = await shifts().summarise(shift);
      expect(summary.saleCount, 3);
      expect(summary.freeBillCount, 2);
      expect(summary.freeBillValue.minor, 22800);
    });
  });

  group('gone round in raw SQL', () {
    late int paidOrderId;
    late int zeroOrderId;

    Future<int> order(int totalMinor) async => (await db.query(
      pg.config,
      'INSERT INTO pos_orders (client_transaction_id, business_id, branch_id, '
      '  terminal_id, invoice_number, order_type, currency, exponent, '
      '  subtotal_minor, discount_minor, service_minor, vat_minor, '
      '  total_minor, occurred_at) '
      'VALUES (@txn, @r, @b, @t, @inv, @type, @cur, 2, @sub, @disc, 0, 0, '
      '  @total, now()) RETURNING id',
      parameters: {
        'txn': const Uuid().v4(),
        'r': businessId,
        'b': branchId,
        't': terminalId,
        'inv': 'FRE-${const Uuid().v4()}',
        'type': 'takeaway',
        'cur': 'EGP',
        'sub': 10000,
        'disc': 10000 - totalMinor,
        'total': totalMinor,
      },
    )).first[0]! as int;

    Future<void> freeBill(
      int orderId, {
      int? reasonId,
      String kind = 'customer',
      String? phone = '0100',
    }) => db.query(
      pg.config,
      'INSERT INTO pos_order_free_bills (order_id, business_id, approved_by, '
      '  approved_by_name, reason_id, reason_code, recipient_kind, '
      '  recipient_name, recipient_phone, value_minor) '
      "VALUES (@o, @r, @by, 'Hany S.', @reason, 'complaint', @kind, "
      "  'Salma', @phone, 10000)",
      parameters: {
        'o': orderId,
        'r': businessId,
        'by': supervisor.id,
        'reason': reasonId ?? reasons['complaint']!.id,
        'kind': kind,
        'phone': phone,
      },
    );

    Future<void> payment(int orderId) => db.query(
      pg.config,
      'INSERT INTO pos_order_payments (order_id, tender_type_id, label, '
      "  amount_minor, counts_as_cash, occurred_at) "
      "VALUES (@o, 1, 'Cash', 100, true, now())",
      parameters: {'o': orderId},
    );

    setUp(() async {
      paidOrderId = await order(10000);
      zeroOrderId = await order(0);
    });

    test('a free bill on a sale that came to something is refused', () async {
      await expectLater(freeBill(paidOrderId), throwsA(isA<PosDbException>()));
    });

    test('a free bill on a sale with a payment is refused', () async {
      await payment(paidOrderId);
      final other = await order(0);
      // Zero total but a payment row: forced in, then refused as a free bill.
      await payment(other);
      await expectLater(freeBill(other), throwsA(isA<PosDbException>()));
    });

    test('a payment onto a sale closed as free is refused', () async {
      await freeBill(zeroOrderId);
      await expectLater(payment(zeroOrderId), throwsA(isA<PosDbException>()));
    });

    test("a reason from another list is refused", () async {
      final voidReason = (await db.query(
        pg.config,
        'SELECT id FROM pos_reason_codes '
        "WHERE business_id = @r AND scope = 'void' LIMIT 1",
        parameters: {'r': businessId},
      )).first[0]! as int;
      await expectLater(
        freeBill(zeroOrderId, reasonId: voidReason),
        throwsA(isA<PosDbException>()),
      );
    });

    test('a customer with no phone, or a staff meal with nobody, is refused',
        () async {
      await expectLater(
        freeBill(zeroOrderId, phone: '  '),
        throwsA(isA<PosDbException>()),
      );
      await expectLater(
        freeBill(zeroOrderId, kind: 'staff'),
        throwsA(isA<PosDbException>()),
      );
    });

    test('the well-formed row goes in', () async {
      await freeBill(zeroOrderId);
      final rows = await db.query(
        pg.config,
        'SELECT count(*) FROM pos_order_free_bills WHERE order_id = @o',
        parameters: {'o': zeroOrderId},
      );
      expect(rows.single[0], 1);
    });
  });
}
