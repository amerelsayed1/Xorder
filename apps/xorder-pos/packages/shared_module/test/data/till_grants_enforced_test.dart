@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:postgres/postgres.dart';
import 'package:shared_module/data/postgres/local_bootstrap.dart';
import 'package:shared_module/data/postgres/migrations.dart';

import 'package:xorder_pos_test_support/pg_fixture.dart';
import 'package:shared_module/data/sql/sql.dart' show SqlDatabase;

/// The offline grant set, applied to a real role on a real server, and then
/// tried.
///
/// `till_grants_test.dart` asserts the statements. This asserts that
/// PostgreSQL agrees — which is the only claim that matters, because the
/// statements could be right and the schema could still hand the role
/// something through a default privilege or an inherited membership.
void main() {
  if (PgFixture.host == null) {
    test('till grants (skipped — set POS_PG_HOST to run)', () {}, skip: true);
    return;
  }

  // Per checkout, because roles are cluster-wide. With one fixed name, the
  // other worktree's grants in its own database kept DROP ROLE from ever
  // succeeding here, so the CREATE below failed on a role that "already
  // exists" — and this run's DROP OWNED, which reaches grants on every
  // database, took away the CONNECT the other run was using.
  final role = PgFixture.roleFor('till_grant_probe');
  const password = 'probe-only';

  late PgFixture pg;
  late SqlDatabase db;

  setUpAll(() async {
    pg = await PgFixture.open('till_grants');
    db = pg.database;
    await PosMigrator(db).migrate(pg.config);

    // A throwaway role, created and dropped here. It holds nothing but what
    // the offline grant list gives it, which is the point.
    await _dropRole(db, pg, role);
    await db.query(
      pg.config,
      'CREATE ROLE "$role" LOGIN PASSWORD \'$password\'',
    );
    // The upgrade, not the fresh install: the role is first given the CLOUD
    // set — which is what every offline branch server built before the split
    // actually holds — and then the offline list is applied over it. Passing
    // from that starting point is the claim that matters, because a REVOKE
    // that only works on a role which never had the grant proves nothing.
    for (final statement in LocalBootstrap.tillGrants(
      database: pg.config.databaseName,
      role: role,
      cloudSeeding: true,
    )) {
      await db.query(pg.config, statement);
    }
    for (final statement in LocalBootstrap.tillGrants(
      database: pg.config.databaseName,
      role: role,
      cloudSeeding: false,
    )) {
      await db.query(pg.config, statement);
    }
  });

  tearDownAll(() async {
    await _dropRole(db, pg, role);
    await db.close();
  });

  Future<Connection> connect() => Connection.open(
    Endpoint(
      host: pg.config.databaseHost,
      port: pg.config.databasePort,
      database: pg.config.databaseName,
      username: role,
      password: password,
    ),
    settings: const ConnectionSettings(sslMode: SslMode.disable),
  );

  Future<Object?> refusalFor(String sql) async {
    final connection = await connect();
    try {
      await connection.execute(sql);
      return null;
    } on ServerException catch (error) {
      return error.code;
    } finally {
      await connection.close();
    }
  }

  test('the till may read the menu', () async {
    final connection = await connect();
    addTearDown(connection.close);
    // No refusal is the assertion; the row count is irrelevant.
    await connection.execute('SELECT 1 FROM pos_products');
    await connection.execute('SELECT 1 FROM pos_users');
  });

  test('the till may not reprice the menu', () async {
    expect(
      await refusalFor('UPDATE pos_products SET price_minor = 1'),
      '42501',
      reason: 'insufficient_privilege — the money offline lives in this row',
    );
  });

  test('the till may not add or remove a product', () async {
    expect(
      await refusalFor(
        "INSERT INTO pos_products (business_id, category_id, name_en, "
        "price_minor) VALUES (1, 1, 'x', 1)",
      ),
      '42501',
    );
    expect(await refusalFor('DELETE FROM pos_products'), '42501');
  });

  test('the till may not promote somebody to the owner role', () async {
    // The escalation this whole change exists to close: with UPDATE here, a
    // recovered till password reaches Management without the administrator's.
    expect(await refusalFor('UPDATE pos_users SET role_id = 1'), '42501');
  });

  test('the till may not overwrite a PIN hash', () async {
    expect(
      await refusalFor("UPDATE pos_users SET pin_hash = 'x', pin_salt = 'y'"),
      '42501',
    );
  });

  test('the till may not rename the business or its branches', () async {
    expect(await refusalFor("UPDATE pos_businesses SET name = 'x'"), '42501');
    expect(await refusalFor("UPDATE pos_branches SET name = 'x'"), '42501');
  });

  test('the till may still take money', () async {
    // The other half of the claim: closing the hole must not close the till.
    expect(
      await refusalFor('SELECT 1 FROM pos_orders'),
      isNull,
      reason: 'reads its own sales',
    );
    expect(
      await refusalFor('SELECT 1 FROM pos_shifts'),
      isNull,
    );
    expect(
      await refusalFor('SELECT 1 FROM pos_invoice_sequences'),
      isNull,
    );
  });

  test('a sale is still writable, and still cannot be repriced', () async {
    expect(
      await refusalFor('UPDATE pos_orders SET total_minor = 0'),
      '42501',
      reason: 'the column-scoped grant excludes every money column',
    );
  });

  test('a sale takes the trading day\'s order number as the till, and the till '
      'cannot rewrite it (XORD-036)', () async {
    // The number is stamped by a trigger that runs AS THE TILL and bumps
    // `pos_order_day_counters`. A table with no grant for it works for the
    // superuser in every other suite and refuses at the counter.
    final business = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('number-probe', 'Number') "
      'ON CONFLICT (slug) DO UPDATE SET name = pos_businesses.name '
      'RETURNING id',
    )).first[0]! as int;
    final branch = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) "
      "VALUES (@r, 'NPR', 'Probe') "
      'ON CONFLICT (business_id, code) DO UPDATE SET name = pos_branches.name '
      'RETURNING id',
      parameters: {'r': business},
    )).first[0]! as int;
    Future<void> sweep() async {
      await db.query(pg.config, 'DELETE FROM pos_orders WHERE branch_id = @b',
          parameters: {'b': branch});
      await db.query(
        pg.config,
        'DELETE FROM pos_business_days WHERE branch_id = @b',
        parameters: {'b': branch},
      );
    }

    // Before and after: the suites that run next in the shared database delete
    // branches, and a business day still referenced by an order blocks that.
    await sweep();
    addTearDown(() async {
      await sweep();
      await db.query(pg.config, 'DELETE FROM pos_branches WHERE id = @b',
          parameters: {'b': branch});
      await db.query(pg.config, 'DELETE FROM pos_businesses WHERE id = @r',
          parameters: {'r': business});
    });
    await db.query(
      pg.config,
      'INSERT INTO pos_business_days (business_id, branch_id, business_date, '
      "  opened_at) VALUES (@r, @b, '2026-09-10', now() - interval '1 hour')",
      parameters: {'r': business, 'b': branch},
    );

    final connection = await connect();
    addTearDown(connection.close);
    Future<int> sell() async => (await connection.execute(
      Sql.named(
        'INSERT INTO pos_orders (client_transaction_id, business_id, '
        '  branch_id, terminal_id, invoice_number, order_type, currency, '
        '  exponent, subtotal_minor, service_minor, vat_minor, total_minor, '
        '  occurred_at) '
        "VALUES (gen_random_uuid(), @r, @b, gen_random_uuid(), "
        "  'INV-' || gen_random_uuid()::text, 'takeaway', 'EGP', 2, 100, 0, 0, "
        '  100, now()) RETURNING day_order_number',
      ),
      parameters: {'r': business, 'b': branch},
    )).first[0]! as int;

    expect(await sell(), 1);
    expect(await sell(), 2);

    expect(
      await refusalFor('UPDATE pos_orders SET day_order_number = 99'),
      '42501',
      reason: 'the number is stamped once; the till cannot renumber a sale',
    );
    expect(await refusalFor('DELETE FROM pos_order_day_counters'), '42501');
  });

  // ── Everything added since Wave A ────────────────────────────────────────
  //
  // The tests above were written when the schema stopped at orders and staff.
  // Six migrations have added tables since, and a grant list that only ever
  // grows is a grant list nobody re-reads — so each new table gets the same
  // two questions: can the till do its job, and can it do anything else.

  test('the till reads what the business configured, and sets nothing',
      () async {
    // A cashier reads the blind-close switch; they do not flip it.
    expect(await refusalFor('SELECT 1 FROM pos_settings'), isNull);
    expect(
      await refusalFor("UPDATE pos_settings SET value = 'true'"),
      '42501',
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_settings (business_id, scope, key, value) '
        "VALUES (1, 'branch', 'cash.blind_close', 'false')",
      ),
      '42501',
    );
  });

  test('the till records a backup and cannot rewrite the record', () async {
    // The automatic copy is taken when the trading day is closed, at a machine
    // on which nobody has opened the back office — so the INSERT has to be on
    // the TILL's list, not the administrator's. Without it the nightly backup
    // would work for the superuser in every test here and fail at a real
    // install, which is the failure mode this whole file exists for.
    expect(await refusalFor('SELECT 1 FROM pos_backups'), isNull);
    expect(
      await refusalFor(
        'INSERT INTO pos_backups (business_id, taken_by_name, trigger_kind, '
        "  outcome, file_path, failure) VALUES (1, 'Till', 'day_close', "
        "  'failed', '/tmp/x.dump', 'tools_missing')",
      ),
      isNull,
    );
    // The privilege check comes before the trigger, so this is the GRANT
    // talking and not migration 37's `RAISE EXCEPTION`. Both are asserted —
    // that one in `backup_restore_test.dart`, from an administrator connection.
    expect(
      await refusalFor("UPDATE pos_backups SET outcome = 'verified'"),
      '42501',
      reason: 'a row saying last night failed must not be editable by anybody '
          'who would rather it did not say that',
    );
    expect(await refusalFor('DELETE FROM pos_backups'), '42501');
  });

  test('the till records a drawer movement and cannot unrecord one', () async {
    // A pay-out already recorded is money that left. Correcting one is a
    // second movement, not an edit of the first.
    expect(await refusalFor('SELECT 1 FROM pos_cash_movements'), isNull);
    expect(
      await refusalFor('UPDATE pos_cash_movements SET amount_minor = 0'),
      '42501',
    );
    expect(await refusalFor('DELETE FROM pos_cash_movements'), '42501');
  });

  test('the till closes a business day and cannot move when it started',
      () async {
    expect(await refusalFor('SELECT 1 FROM pos_business_days'), isNull);
    expect(
      await refusalFor('UPDATE pos_business_days SET gross_minor = 0'),
      isNull,
      reason: 'in the column-scoped grant — a close writes the totals',
    );
    expect(
      await refusalFor('UPDATE pos_business_days SET opened_at = now()'),
      '42501',
    );
    expect(await refusalFor('DELETE FROM pos_business_days'), '42501');
  });

  test('the till can load the whole menu Wave M gave it', () async {
    // **This is what the probe role found.** None of these five had a grant,
    // so an offline till on its own credential could not read its catalogue at
    // all — `pos_product_prices` is joined by the catalogue query and the
    // three combo tables are read straight after it. Every suite ran as the
    // superuser, which is precisely the class of bug a superuser cannot see.
    expect(await refusalFor('SELECT 1 FROM pos_tax_groups'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_product_prices'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_combos'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_combo_groups'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_combo_options'), isNull);
  });

  test('the till reads which items a library group reaches, and sets none',
      () async {
    // Migration 45's table is joined by the catalogue read, so without the
    // SELECT an offline till could not load its menu at all. The probe
    // started from the CLOUD set, which writes it for the seeder, so the
    // refusals are the offline REVOKE doing its job.
    expect(
      await refusalFor('SELECT 1 FROM pos_modifier_group_categories'),
      isNull,
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_modifier_group_categories (group_id, category_id) '
        'VALUES (1, 1)',
      ),
      '42501',
    );
    expect(
      await refusalFor('DELETE FROM pos_modifier_group_categories'),
      '42501',
    );
    expect(
      await refusalFor('UPDATE pos_modifiers SET discounted_price_minor = 0'),
      '42501',
      reason: 'a size on sale is a price, and the till does not set prices',
    );
    expect(
      await refusalFor("UPDATE pos_modifier_groups SET apply_scope = 'all'"),
      '42501',
    );
  });

  test('the till may not change the tax rates it charges', () async {
    // Offline, this row IS the VAT rate on every receipt.
    expect(await refusalFor('UPDATE pos_tax_groups SET rate_bp = 0'), '42501');
    expect(
      await refusalFor('UPDATE pos_product_prices SET price_minor = 1'),
      '42501',
    );
    expect(await refusalFor('UPDATE pos_combos SET price_minor = 1'), '42501');
  });

  test('the till writes the tax breakdown with the sale, and cannot edit it',
      () async {
    // Also missing: a settlement writes `pos_order_taxes` and, for a combo,
    // `pos_order_line_items`. Without these grants every sale on an offline
    // till would have failed at the moment the money moved.
    expect(await refusalFor('SELECT 1 FROM pos_order_taxes'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_order_line_items'), isNull);
    expect(
      await refusalFor('UPDATE pos_order_taxes SET amount_minor = 0'),
      '42501',
      reason: 'the rates a customer was charged are part of what they paid',
    );
    expect(await refusalFor('DELETE FROM pos_order_taxes'), '42501');
    expect(await refusalFor('DELETE FROM pos_order_line_items'), '42501');
  });

  test('the till may not invent a payment method, or make one count as cash',
      () async {
    // The probe started from the CLOUD set, which since POS-BE-013 writes
    // `pos_tender_types` for the bootstrap seeder — so this is the offline
    // REVOKE doing its job. Offline, `counts_as_cash` is what every cash-up
    // expects to find in the drawer.
    expect(await refusalFor('SELECT 1 FROM pos_tender_types'), isNull);
    expect(
      await refusalFor('UPDATE pos_tender_types SET counts_as_cash = true'),
      '42501',
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_tender_types (business_id, code, name_en) '
        "VALUES (1, 'x', 'X')",
      ),
      '42501',
    );
  });

  test('the till may read the accounts and not author them, offline', () async {
    // XORD-015. The offline REVOKE after the cloud grants, as for the payment
    // methods: the accounts are the owner's, authored over the administrator
    // credential.
    expect(await refusalFor('SELECT 1 FROM pos_financial_accounts'), isNull);
    expect(await refusalFor('SELECT 1 FROM pos_tender_account_defaults'), isNull);
    expect(
      await refusalFor(
        'INSERT INTO pos_financial_accounts (business_id, name, kind) '
        "VALUES (1, 'x', 'cash')",
      ),
      '42501',
    );
    expect(
      await refusalFor("UPDATE pos_financial_accounts SET name = 'y'"),
      '42501',
    );
    expect(await refusalFor('DELETE FROM pos_tender_account_defaults'), '42501');
    expect(await refusalFor('SELECT 1 FROM pos_tender_account_links'), isNull);
    expect(await refusalFor('DELETE FROM pos_tender_account_links'), '42501');
    expect(
      await refusalFor("SELECT nextval('pos_tender_account_links_id_seq')"),
      '42501',
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_tender_account_links (business_id, tender_type_id, '
        'financial_account_id) VALUES (1, 1, 1)',
      ),
      '42501',
    );
  });

  test('the till may not change what the receipt says about the seller',
      () async {
    // The trade name and registration number on a legal document.
    expect(await refusalFor('SELECT 1 FROM pos_receipt_profiles'), isNull);
    expect(
      await refusalFor(
        "UPDATE pos_receipt_profiles SET registration_number = '000000000'",
      ),
      '42501',
    );
  });

  test('the till queues an e-receipt and cannot rewrite what it filed',
      () async {
    // The column-scoped grant on `pos_eta_receipts`: the status and the
    // verdict move, the document does not. A row that could be rewritten after
    // a rejection would be a row that proves nothing about what was submitted.
    expect(await refusalFor('SELECT 1 FROM pos_eta_receipts'), isNull);
    expect(
      await refusalFor("UPDATE pos_eta_receipts SET status = 'accepted'"),
      isNull,
      reason: 'the drain records a verdict',
    );
    expect(
      await refusalFor("UPDATE pos_eta_receipts SET document = '{}'::jsonb"),
      '42501',
    );
    expect(
      await refusalFor("UPDATE pos_eta_receipts SET canonical = 'x'"),
      '42501',
    );
    expect(
      await refusalFor("UPDATE pos_eta_receipts SET uuid = 'x'"),
      '42501',
      reason: 'the fingerprint is not the till to change',
    );
    expect(await refusalFor('DELETE FROM pos_eta_receipts'), '42501');
  });

  test('the till may not grant itself a permission', () async {
    // **The one that decides whether Wave C means anything.** A recovered till
    // credential that could write an ALLOW override, add a role, or lift a
    // ceiling would make every permission in the product advisory.
    expect(await refusalFor('SELECT 1 FROM pos_user_roles'), isNull);
    expect(
      await refusalFor(
        'INSERT INTO pos_user_roles (user_id, role_id) VALUES (1, 1)',
      ),
      '42501',
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_user_permission_overrides '
        "  (user_id, capability, effect) VALUES (1, 'backup.manage', 'ALLOW')",
      ),
      '42501',
    );
    expect(
      await refusalFor('DELETE FROM pos_user_permission_overrides'),
      '42501',
      reason: 'nor remove a DENY somebody put there',
    );
    expect(
      await refusalFor(
        'INSERT INTO pos_permission_limits (business_id, subject_type, '
        "  subject_id, limit_key, limit_bp) VALUES (1, 'staff', 1, 'x', 10000)",
      ),
      '42501',
    );
    expect(
      await refusalFor('UPDATE pos_permission_limits SET limit_bp = 10000'),
      '42501',
      reason: 'nor lift a ceiling somebody set',
    );
  });

  test('the till may not edit a role', () async {
    expect(await refusalFor('SELECT 1 FROM pos_roles'), isNull);
    expect(
      await refusalFor(
        "UPDATE pos_roles SET capabilities = ARRAY['backup.manage']",
      ),
      '42501',
    );
  });

  test('the refund counters belong to the trigger, not to the till', () async {
    // The case this file was written to answer and never did. Migration 12
    // maintains `refunded_minor` from a SECURITY DEFINER trigger and grants
    // the till no UPDATE on it. Whether that combination works under the
    // till's own privileges is exactly what a superuser run cannot say — and
    // this probe role can, because it holds nothing but the grant list.
    expect(
      await refusalFor('UPDATE pos_orders SET refunded_minor = 0'),
      '42501',
    );
    expect(
      await refusalFor('UPDATE pos_order_lines SET refunded_quantity = 0'),
      '42501',
    );
    // And the till can still record the refund that moves them.
    expect(await refusalFor('SELECT 1 FROM pos_refunds'), isNull);
  });

  test('the till queues a receipt it could not print, and cannot rewrite it',
      () async {
    // A new table with no grant works for the superuser in every suite here and
    // fails at a real install — which for this table means a printer that goes
    // off takes the receipt with it.
    final business = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('print-probe', 'Print') "
      'ON CONFLICT (slug) DO UPDATE SET name = pos_businesses.name '
      'RETURNING id',
    )).first[0]! as int;
    final branch = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) "
      "VALUES (@r, 'PRP', 'Probe') "
      'ON CONFLICT (business_id, code) DO UPDATE SET name = pos_branches.name '
      'RETURNING id',
      parameters: {'r': business},
    )).first[0]! as int;

    final connection = await connect();
    addTearDown(connection.close);
    final queued = await connection.execute(
      Sql.named(
        'INSERT INTO pos_print_jobs (business_id, branch_id, terminal_id, '
        "  printer_name, payload) "
        "VALUES (@r, @b, 'till-1', '10.0.0.9:9100', '\\x1b40'::bytea) "
        'RETURNING id',
      ),
      parameters: {'r': business, 'b': branch},
    );
    final id = queued.first[0]! as int;

    // Retrying it is the whole point, so the status columns are writable.
    await connection.execute(
      Sql.named(
        "UPDATE pos_print_jobs SET status = 'printed', attempts = attempts + 1 "
        'WHERE id = @id',
      ),
      parameters: {'id': id},
    );

    // The bytes are not. A job whose contents can be rewritten between the sale
    // and the paper is a receipt for a different sale.
    expect(
      await refusalFor("UPDATE pos_print_jobs SET payload = '\\x00'::bytea"),
      '42501',
    );
    expect(await refusalFor('DELETE FROM pos_print_jobs'), '42501');
  });

  test('the till can park a ticket that has no table, and let it go', () async {
    // Migration 32 gave `pos_parked_tickets` a `branch_id` that references
    // `pos_branches` — a table the till may read and must not write. A foreign
    // key check needs no privilege on the referenced table, but "needs no
    // privilege" is exactly the kind of claim a superuser run cannot make, and
    // getting it wrong means a takeaway ticket that parks in every test and
    // refuses at the counter.
    final business = (await db.query(
      pg.config,
      "INSERT INTO pos_businesses (slug, name) VALUES ('park-probe', 'Park') "
      'ON CONFLICT (slug) DO UPDATE SET name = pos_businesses.name '
      'RETURNING id',
    )).first[0]! as int;
    final branch = (await db.query(
      pg.config,
      "INSERT INTO pos_branches (business_id, code, name) "
      "VALUES (@r, 'PRB', 'Probe') "
      'ON CONFLICT (business_id, code) DO UPDATE SET name = pos_branches.name '
      'RETURNING id',
      parameters: {'r': business},
    )).first[0]! as int;

    final connection = await connect();
    addTearDown(connection.close);
    await connection.execute(
      Sql.named(
        'INSERT INTO pos_parked_tickets (business_id, branch_id, table_id, '
        "  client_transaction_id, payload) "
        "VALUES (@r, @b, NULL, gen_random_uuid(), '{}'::jsonb)",
      ),
      parameters: {'r': business, 'b': branch},
    );
    // Picking it up again is the DELETE the till is deliberately granted.
    await connection.execute(
      Sql.named(
        'DELETE FROM pos_parked_tickets WHERE business_id = @r',
      ),
      parameters: {'r': business},
    );
  });
}

/// A role with grants on it cannot be dropped until they are revoked, and
/// `DROP OWNED BY` throws when the role does not exist yet — which is the
/// normal case on the first run.
Future<void> _dropRole(SqlDatabase db, PgFixture pg, String role) async {
  for (final statement in [
    'DROP OWNED BY "$role"',
    'DROP ROLE IF EXISTS "$role"',
  ]) {
    try {
      await db.query(pg.config, statement);
    } on Object {
      // Nothing to revoke, or nothing to drop.
    }
  }
}
