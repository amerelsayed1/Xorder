import '../sql/sql.dart';
import '../sqlite/sqlite_migrator.dart';

import '../../core/config/deployment.dart';

/// One schema step. Ordered, hand-written, never generated.
///
/// The list is append-only: an applied migration is history and editing it
/// desynchronises every till that already ran it.
class PosMigration {
  const PosMigration(this.version, this.description, this.statements);

  final int version;
  final String description;
  final List<String> statements;
}

/// Advisory-lock key. Any constant, the same on every till.
///
/// Six terminals booting after an update will otherwise race the migration list
/// and two of them will try to create the same table. `pg_advisory_xact_lock`
/// serialises them and releases on commit, including on crash.
const _migrationLockKey = 727101;

/// The schema, in order.
///
/// Money is `bigint` minor units throughout — never `numeric`, never
/// `double precision`. The Dart type is `int` and the mapping is lossless, which
/// is the whole reason `Money` carries an exponent rather than assuming 100.
///
/// Timestamps are `timestamptz` without exception. A `timestamp` compared across
/// a Windows till and a macOS till is how an X report stops balancing.
const posMigrations = <PosMigration>[
  PosMigration(1, 'orders, lines, payments and the branch invoice sequence', [
    '''
    CREATE TABLE IF NOT EXISTS pos_invoice_sequences (
      restaurant_id  bigint      NOT NULL,
      branch_id      bigint      NOT NULL,
      period         text        NOT NULL,
      prefix         text        NOT NULL,
      next_value     bigint      NOT NULL DEFAULT 1,
      PRIMARY KEY (restaurant_id, branch_id, period)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_orders (
      id                     bigserial    PRIMARY KEY,
      client_transaction_id  uuid         NOT NULL,
      restaurant_id          bigint       NOT NULL,
      branch_id              bigint       NOT NULL,
      terminal_id            uuid         NOT NULL,
      invoice_number         text         NOT NULL,
      order_type             text         NOT NULL,
      table_id               bigint,
      table_label            text,
      guest_count            integer,
      currency               text         NOT NULL,
      exponent               smallint     NOT NULL,
      subtotal_minor         bigint       NOT NULL,
      service_minor          bigint       NOT NULL,
      vat_minor              bigint       NOT NULL,
      total_minor            bigint       NOT NULL,
      occurred_at            timestamptz  NOT NULL,
      received_at            timestamptz  NOT NULL DEFAULT now(),
      CONSTRAINT pos_orders_client_txn_unique
        UNIQUE (restaurant_id, client_transaction_id),
      CONSTRAINT pos_orders_invoice_unique
        UNIQUE (restaurant_id, branch_id, invoice_number),
      CONSTRAINT pos_orders_totals_sane
        CHECK (subtotal_minor >= 0 AND service_minor >= 0
               AND vat_minor >= 0 AND total_minor >= 0),
      CONSTRAINT pos_orders_guest_count_sane
        CHECK (guest_count IS NULL OR guest_count > 0)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_order_lines (
      id                bigserial   PRIMARY KEY,
      order_id          bigint      NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      line_key          text        NOT NULL,
      menu_item_id      bigint,
      name_snapshot     text        NOT NULL,
      modifier_ids      bigint[]    NOT NULL DEFAULT '{}',
      modifier_summary  text,
      quantity          integer     NOT NULL,
      unit_price_minor  bigint      NOT NULL,
      line_total_minor  bigint      NOT NULL,
      stage             text        NOT NULL,
      note              text,
      CONSTRAINT pos_order_lines_quantity_positive CHECK (quantity > 0),
      CONSTRAINT pos_order_lines_prices_sane
        CHECK (unit_price_minor >= 0 AND line_total_minor >= 0)
    )
    ''',
    'CREATE INDEX IF NOT EXISTS pos_order_lines_order_idx ON pos_order_lines (order_id)',
    // Payments are rows, not columns. Split tender is the normal case at a till:
    // "300 cash + 200 card" is two records, and columns on the order cannot
    // represent it. This is BE-A01, adopted.
    '''
    CREATE TABLE IF NOT EXISTS pos_order_payments (
      id             bigserial    PRIMARY KEY,
      order_id       bigint       NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      tender_type_id bigint       NOT NULL,
      label          text         NOT NULL,
      amount_minor   bigint       NOT NULL,
      reference      varchar(80),
      occurred_at    timestamptz  NOT NULL DEFAULT now(),
      CONSTRAINT pos_order_payments_amount_positive CHECK (amount_minor > 0)
    )
    ''',
    'CREATE INDEX IF NOT EXISTS pos_order_payments_order_idx ON pos_order_payments (order_id)',
  ]),
  // The restaurant's own data: who it is, where it trades, who works there and
  // what it sells. Until this existed the till read all of it from
  // `lib/data/fakes/`, which meant every installation opened showing a menu
  // belonging to a restaurant that does not exist.
  //
  // Money is `bigint` minor units here too, for the same reason as above: a
  // `numeric` price and an `int` price that disagree by a rounding step is a
  // receipt that does not foot.
  PosMigration(2, 'restaurants, branches, terminals, staff, menu and floor', [
    '''
    CREATE TABLE IF NOT EXISTS pos_restaurants (
      id         bigserial   PRIMARY KEY,
      slug       text        NOT NULL,
      name       text        NOT NULL,
      name_ar    text,
      tax_number text,
      is_active  boolean     NOT NULL DEFAULT true,
      created_at timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_restaurants_slug_unique UNIQUE (slug)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_branches (
      id                    bigserial   PRIMARY KEY,
      restaurant_id         bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      code                  text        NOT NULL,
      name                  text        NOT NULL,
      supported_order_types text[]      NOT NULL DEFAULT '{}',
      is_active             boolean     NOT NULL DEFAULT true,
      created_at            timestamptz NOT NULL DEFAULT now(),
      -- The invoice prefix. Two branches sharing one would collide in
      -- pos_invoice_sequences, which is keyed on (restaurant, branch, period).
      CONSTRAINT pos_branches_code_unique UNIQUE (restaurant_id, code)
    )
    ''',
    // The terminal row exists before the machine does — that inversion is what
    // makes an offline till trackable at all (POS-BE-023). A till that never
    // claims is visibly a till that never activated.
    '''
    CREATE TABLE IF NOT EXISTS pos_terminals (
      id            uuid        PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id     bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      name          text        NOT NULL,
      pairing_code  text,
      sync_policy   text        NOT NULL DEFAULT 'automatic',
      claimed_at    timestamptz,
      created_at    timestamptz NOT NULL DEFAULT now(),
      -- Nulls do not collide in a UNIQUE index, so a spent code (set to null on
      -- claim) frees the slot without any special casing.
      CONSTRAINT pos_terminals_pairing_code_unique UNIQUE (restaurant_id, pairing_code),
      CONSTRAINT pos_terminals_sync_policy_known CHECK (sync_policy IN ('automatic', 'manual'))
    )
    ''',
    // PIN salt and hash, never the PIN. PBKDF2 at the iteration count in
    // `lib/core/security/pin_hash.dart` — a four-digit secret needs the work
    // factor to be worth anything at all.
    '''
    CREATE TABLE IF NOT EXISTS pos_staff (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id     bigint      REFERENCES pos_branches(id) ON DELETE CASCADE,
      name          text        NOT NULL,
      username      text        NOT NULL,
      pin_salt      text        NOT NULL,
      pin_hash      text        NOT NULL,
      capabilities  text[]      NOT NULL DEFAULT '{}',
      is_active     boolean     NOT NULL DEFAULT true,
      created_at    timestamptz NOT NULL DEFAULT now(),
      -- Usernames are unique per restaurant, not globally: that is why the
      -- tenant has to be known before anyone can sign in.
      CONSTRAINT pos_staff_username_unique UNIQUE (restaurant_id, username)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_categories (
      id            bigserial PRIMARY KEY,
      restaurant_id bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      name_en       text      NOT NULL,
      name_ar       text,
      slug          text,
      sort_order    integer   NOT NULL DEFAULT 0,
      is_active     boolean   NOT NULL DEFAULT true
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_modifier_groups (
      id            bigserial PRIMARY KEY,
      restaurant_id bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      name_en       text      NOT NULL,
      name_ar       text,
      is_required   boolean   NOT NULL DEFAULT false,
      max_select    integer   NOT NULL DEFAULT 1,
      is_variant    boolean   NOT NULL DEFAULT false,
      sort_order    integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_modifier_groups_max_select_sane CHECK (max_select >= 1)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_modifiers (
      id                bigserial PRIMARY KEY,
      group_id          bigint    NOT NULL REFERENCES pos_modifier_groups(id) ON DELETE CASCADE,
      name_en           text      NOT NULL,
      name_ar           text,
      -- May be zero ("no onions") or negative, so no non-negative check here.
      price_delta_minor bigint    NOT NULL DEFAULT 0,
      is_available      boolean   NOT NULL DEFAULT true,
      sort_order        integer   NOT NULL DEFAULT 0
    )
    ''',
    'CREATE INDEX IF NOT EXISTS pos_modifiers_group_idx ON pos_modifiers (group_id)',
    '''
    CREATE TABLE IF NOT EXISTS pos_products (
      id                     bigserial PRIMARY KEY,
      restaurant_id          bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      category_id            bigint    NOT NULL REFERENCES pos_categories(id) ON DELETE RESTRICT,
      name_en                text      NOT NULL,
      name_ar                text,
      price_minor            bigint    NOT NULL,
      discounted_price_minor bigint,
      sku                    text,
      barcode                text,
      is_available           boolean   NOT NULL DEFAULT true,
      sort_order             integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_products_price_sane
        CHECK (price_minor >= 0
               AND (discounted_price_minor IS NULL OR discounted_price_minor >= 0)),
      CONSTRAINT pos_products_sku_unique UNIQUE (restaurant_id, sku)
    )
    ''',
    'CREATE INDEX IF NOT EXISTS pos_products_category_idx ON pos_products (category_id)',
    // A scanner needs an exact match to be fast and unambiguous.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_products_barcode_unique
      ON pos_products (restaurant_id, barcode) WHERE barcode IS NOT NULL
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_product_modifier_groups (
      product_id bigint  NOT NULL REFERENCES pos_products(id) ON DELETE CASCADE,
      group_id   bigint  NOT NULL REFERENCES pos_modifier_groups(id) ON DELETE CASCADE,
      sort_order integer NOT NULL DEFAULT 0,
      PRIMARY KEY (product_id, group_id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_dining_tables (
      id            bigserial PRIMARY KEY,
      restaurant_id bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id     bigint    NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      label         text      NOT NULL,
      seats         integer   NOT NULL,
      area_name     text,
      sort_order    integer   NOT NULL DEFAULT 0,
      is_active     boolean   NOT NULL DEFAULT true,
      CONSTRAINT pos_dining_tables_label_unique UNIQUE (branch_id, label),
      CONSTRAINT pos_dining_tables_seats_positive CHECK (seats > 0)
    )
    ''',
  ]),
  // Shifts, and the drawer count that closes one.
  //
  // Until this existed, *Close shift* navigated to the start screen and did
  // nothing else: no shift was ever opened, no cash was counted, and the button
  // discarded whatever was on the ticket without asking. A till that cannot say
  // how much cash should be in the drawer is a till nobody can hold responsible
  // for what is in it.
  PosMigration(3, 'shifts, the drawer count, and the shift a sale belongs to', [
    '''
    CREATE TABLE IF NOT EXISTS pos_shifts (
      id                  bigserial   PRIMARY KEY,
      restaurant_id       bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id           bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      terminal_id         uuid        NOT NULL REFERENCES pos_terminals(id) ON DELETE CASCADE,
      -- Who is answerable for the drawer. RESTRICT, not CASCADE: deleting a
      -- member of staff must not delete the record of the money they counted.
      opened_by           bigint      NOT NULL REFERENCES pos_staff(id) ON DELETE RESTRICT,
      closed_by           bigint      REFERENCES pos_staff(id) ON DELETE RESTRICT,
      opened_at           timestamptz NOT NULL DEFAULT now(),
      opening_float_minor bigint      NOT NULL DEFAULT 0,
      closed_at           timestamptz,
      counted_cash_minor  bigint,
      expected_cash_minor bigint,
      -- Stored rather than derived. It is the number a manager argues about, and
      -- recomputing it later from rows that may have changed would quietly
      -- rewrite history.
      variance_minor      bigint,
      closing_note        text,
      CONSTRAINT pos_shifts_float_sane CHECK (opening_float_minor >= 0),
      CONSTRAINT pos_shifts_counted_sane
        CHECK (counted_cash_minor IS NULL OR counted_cash_minor >= 0),
      -- A shift is open or it is closed. Half-closed — a closing time with no
      -- count, or a count with no closing time — is not a state anyone can act
      -- on, so the database refuses to hold one.
      CONSTRAINT pos_shifts_closed_is_complete CHECK (
        (closed_at IS NULL AND counted_cash_minor IS NULL
                           AND expected_cash_minor IS NULL
                           AND variance_minor IS NULL
                           AND closed_by IS NULL)
        OR
        (closed_at IS NOT NULL AND counted_cash_minor IS NOT NULL
                               AND expected_cash_minor IS NOT NULL
                               AND variance_minor IS NOT NULL
                               AND closed_by IS NOT NULL)
      )
    )
    ''',
    // The rule the whole feature rests on. Two open shifts on one till means two
    // people each believe they are answerable for the same drawer, and the
    // second cash-up silently contradicts the first.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_shifts_one_open_per_terminal
      ON pos_shifts (terminal_id) WHERE closed_at IS NULL
    ''',
    'CREATE INDEX IF NOT EXISTS pos_shifts_branch_opened_idx ON pos_shifts (branch_id, opened_at)',
    // Nullable, because every order written before this migration belongs to no
    // shift and inventing one for them would be a lie in the ledger.
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS shift_id bigint REFERENCES pos_shifts(id)',
    'CREATE INDEX IF NOT EXISTS pos_orders_shift_idx ON pos_orders (shift_id)',
  ]),

  // The outbound queue. Only cloud terminals write to it — an offline terminal
  // never sends sales anywhere, and a queue that nothing drains is a table that
  // grows until someone notices.
  //
  // **There is no payload column, on purpose.** What a synced order looks like
  // on the wire is POS-BE-007's decision and it is still `PROPOSED`; snapshotting
  // a format we invented would mean rewriting every queued row when the real one
  // lands. Orders here are write-once, so referencing `pos_orders` loses nothing
  // that a snapshot would have preserved, and the drain can serialise from the
  // order when there is finally a contract to serialise it into.
  PosMigration(4, 'the outbound sync queue', [
    '''
    CREATE TABLE IF NOT EXISTS pos_outbox (
      id                     bigserial   PRIMARY KEY,
      order_id               bigint      NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      -- Carried alongside the order id because it is the idempotency key the
      -- drain will send, and it must survive being read without a join.
      client_transaction_id  uuid        NOT NULL,
      restaurant_id          bigint      NOT NULL,
      branch_id              bigint      NOT NULL,
      enqueued_at            timestamptz NOT NULL DEFAULT now(),
      attempts               integer     NOT NULL DEFAULT 0,
      last_attempt_at        timestamptz,
      last_error             text,
      -- NULL means still owed to the platform. Set, never deleted: a till that
      -- forgets it already sent a sale is a till that sends it twice.
      delivered_at           timestamptz,
      CONSTRAINT pos_outbox_attempts_sane CHECK (attempts >= 0)
    )
    ''',
    // One entry per sale. A retried submit replays into the same order row, and
    // it must not leave two claims on the same money behind it.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_outbox_one_per_order
      ON pos_outbox (restaurant_id, client_transaction_id)
    ''',
    // The only query the till runs on this table often: how much is still owed.
    // Partial, so its size tracks the backlog rather than the sales history.
    '''
    CREATE INDEX IF NOT EXISTS pos_outbox_pending_idx
      ON pos_outbox (restaurant_id, branch_id, enqueued_at)
      WHERE delivered_at IS NULL
    ''',
  ]),
  // Roles, the permission model they carry, and the record of what anyone did
  // with them. Local administration has to work with the platform unreachable,
  // so all three live on the branch database beside the catalogue they protect.
  //
  // Capabilities were already a `text[]` on `pos_staff` — granted per person,
  // by hand, by whoever ran `--seed`. That does not survive a restaurant with
  // eleven cashiers: nobody can answer "what may a cashier do here?" without
  // reading eleven arrays, and the answer is usually that they differ. A role
  // is the thing a manager actually thinks in.
  //
  // The direct grants stay. They are the exception a small restaurant needs —
  // one cashier who is also trusted to reprint — and removing them would force
  // that person into a role that gives them far more.
  PosMigration(5, 'roles, audited administration and catalogue revisions', [
    '''
    CREATE TABLE IF NOT EXISTS pos_roles (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- Machine-readable and stable. A restaurant renaming "Supervisor" to
      -- "Shift Lead" must not change what the seed, the tests and the override
      -- flow refer to.
      code          text        NOT NULL,
      name_en       text        NOT NULL,
      name_ar       text,
      capabilities  text[]      NOT NULL DEFAULT '{}',
      -- Seeded by the installer. Editable, never deletable: deleting the last
      -- role holding `staff.manage` locks everyone out of the only screen that
      -- could put it back.
      is_system     boolean     NOT NULL DEFAULT false,
      created_at    timestamptz NOT NULL DEFAULT now(),
      updated_at    timestamptz NOT NULL DEFAULT now(),
      -- Per restaurant, not global. Two restaurants sharing a branch server
      -- must not share a definition of "manager".
      CONSTRAINT pos_roles_code_unique UNIQUE (restaurant_id, code)
    )
    ''',
    // ON DELETE RESTRICT, not SET NULL. Deleting a role somebody holds would
    // silently strip them back to their direct grants — a demotion nobody asked
    // for and nothing recorded. The repository names who is still on the role
    // instead, and reassignment is a deliberate act.
    '''
    ALTER TABLE pos_staff
      ADD COLUMN IF NOT EXISTS role_id bigint REFERENCES pos_roles(id) ON DELETE RESTRICT
    ''',

    // The capability names the first build shipped, rewritten to the ones the
    // specification settled on.
    //
    // **This is not cosmetic.** `--seed` wrote `pos.shift_open`, `pos.reprint`
    // and friends to every staff row on every branch server that has run this
    // build. Under the new names those strings match nothing, so without this
    // statement the upgrade would silently strip each of those people back to
    // `pos.operate` — a permission change nobody made and nothing recorded.
    // Mirrors `PosCapability.canonical`, which is what a till on an older
    // binary uses to read a row this has already rewritten.
    '''
    UPDATE pos_staff SET capabilities = (
      SELECT array_agg(DISTINCT CASE capability
        WHEN 'pos.discount'       THEN 'discount.apply'
        WHEN 'pos.shift_open'     THEN 'shift.open'
        WHEN 'pos.shift_close'    THEN 'shift.close'
        WHEN 'pos.cash_movement'  THEN 'cash.movement'
        WHEN 'pos.reprint'        THEN 'receipt.reprint'
        WHEN 'pos.void'           THEN 'order.void'
        WHEN 'pos.refund'         THEN 'order.refund'
        WHEN 'pos.price_override' THEN 'price.override'
        WHEN 'pos.reports'        THEN 'reports.view'
        ELSE capability
      END)
      FROM unnest(capabilities) AS capability
    )
    WHERE capabilities && ARRAY[
      'pos.discount', 'pos.shift_open', 'pos.shift_close', 'pos.cash_movement',
      'pos.reprint', 'pos.void', 'pos.refund', 'pos.price_override', 'pos.reports'
    ]
    ''',

    // Who did what, to which record, with the value before and after.
    //
    // **No foreign keys, deliberately.** An audit row has to outlive the thing
    // it describes: the whole point of recording that a product was deleted is
    // that the product is gone, and a cascade would take the evidence with the
    // subject. RESTRICT is no better — it makes the audit trail a reason you
    // cannot tidy up a branch, which is how people learn to want it gone.
    // Names are denormalised for the same reason: a member of staff who is
    // later renamed or disabled must still appear here under the name they had
    // at the time.
    '''
    CREATE TABLE IF NOT EXISTS pos_audit_events (
      id               bigserial   PRIMARY KEY,
      restaurant_id    bigint      NOT NULL,
      branch_id        bigint,
      terminal_id      uuid,
      shift_id         bigint,
      actor_staff_id   bigint,
      actor_name       text        NOT NULL,
      -- Set only when a supervisor lent a permission for this one action. Both
      -- people are on the row: an approved discount with no approver recorded
      -- is indistinguishable from one nobody approved.
      approved_by_id   bigint,
      approved_by_name text,
      action           text        NOT NULL,
      entity_type      text        NOT NULL,
      entity_id        text,
      -- jsonb, not text: "every price change on this product" is a query the
      -- audit report actually runs, and a string would make it a scan with a
      -- LIKE in it.
      before_value     jsonb,
      after_value      jsonb,
      reason           text,
      occurred_at      timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_audit_events_action_present CHECK (length(trim(action)) > 0),
      CONSTRAINT pos_audit_events_entity_present CHECK (length(trim(entity_type)) > 0),
      CONSTRAINT pos_audit_events_actor_present CHECK (length(trim(actor_name)) > 0)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_audit_events_tenant_time_idx
      ON pos_audit_events (restaurant_id, occurred_at DESC)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_audit_events_entity_idx
      ON pos_audit_events (restaurant_id, entity_type, entity_id, occurred_at DESC)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_audit_events_actor_idx
      ON pos_audit_events (restaurant_id, actor_staff_id, occurred_at DESC)
    ''',

    // Append-only, held by the database rather than by convention.
    //
    // The till connects as `pos_till`, which is granted INSERT and SELECT here
    // and nothing else, so in normal operation this never fires. It exists for
    // the case the grant does not cover: somebody with a psql prompt and the
    // admin password — which, on a branch server sitting in a restaurant, is a
    // fair description of the person most motivated to edit the row naming
    // them.
    //
    // TRUNCATE is covered too. It is not a DELETE, it fires no row triggers,
    // and it is precisely how a table gets emptied by someone who has just
    // discovered that DELETE is blocked.
    r'''
    CREATE OR REPLACE FUNCTION pos_audit_events_append_only() RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'pos_audit_events is append-only; % is not permitted', TG_OP
        USING ERRCODE = 'restrict_violation';
    END;
    $$ LANGUAGE plpgsql
    ''',
    'DROP TRIGGER IF EXISTS pos_audit_events_no_rewrite ON pos_audit_events',
    '''
    CREATE TRIGGER pos_audit_events_no_rewrite
      BEFORE UPDATE OR DELETE ON pos_audit_events
      FOR EACH ROW EXECUTE FUNCTION pos_audit_events_append_only()
    ''',
    'DROP TRIGGER IF EXISTS pos_audit_events_no_truncate ON pos_audit_events',
    '''
    CREATE TRIGGER pos_audit_events_no_truncate
      BEFORE TRUNCATE ON pos_audit_events
      FOR EACH STATEMENT EXECUTE FUNCTION pos_audit_events_append_only()
    ''',

    // Catalogue rows carry a revision so that two managers editing the same
    // product over the LAN cannot silently overwrite each other — the second
    // save is refused with the current row rather than applied on top. The
    // columns land here, with the permission that governs who may write them,
    // so that catalogue management is a screen away rather than a migration
    // away on every site.
    'ALTER TABLE pos_categories ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1',
    'ALTER TABLE pos_categories ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now()',
    'ALTER TABLE pos_products ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1',
    'ALTER TABLE pos_products ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now()',
    'ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1',
    'ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now()',
    'ALTER TABLE pos_modifiers ADD COLUMN IF NOT EXISTS revision integer NOT NULL DEFAULT 1',
    'ALTER TABLE pos_modifiers ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now()',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_categories_slug_unique
      ON pos_categories (restaurant_id, lower(slug)) WHERE slug IS NOT NULL
    ''',

    // Backfill the four system roles for restaurants already on this server.
    // New restaurants get theirs from `SystemRoles` in `bin/pos_migrate.dart` —
    // that constant is the living definition, and the literals below are frozen
    // history, which is why they are spelled out rather than interpolated.
    '''
    INSERT INTO pos_roles (restaurant_id, code, name_en, name_ar, capabilities, is_system)
    SELECT r.id, seed.code, seed.name_en, seed.name_ar, seed.capabilities, true
    FROM pos_restaurants r
    CROSS JOIN (VALUES
      ('owner', 'Owner', 'المالك', ARRAY[
        'pos.operate','catalog.view','catalog.manage','staff.manage',
        'terminal.manage','settings.manage','discount.apply','price.override',
        'order.void','order.refund','receipt.reprint','shift.open','shift.close',
        'cash.movement','reports.view','backup.manage']::text[]),
      ('manager', 'Manager', 'مدير', ARRAY[
        'pos.operate','catalog.view','catalog.manage','staff.manage',
        'settings.manage','discount.apply','price.override','order.void',
        'order.refund','receipt.reprint','shift.open','shift.close',
        'cash.movement','reports.view']::text[]),
      ('supervisor', 'Supervisor', 'مشرف', ARRAY[
        'pos.operate','catalog.view','discount.apply','price.override',
        'order.void','order.refund','receipt.reprint','shift.open','shift.close',
        'cash.movement','reports.view']::text[]),
      ('cashier', 'Cashier', 'كاشير', ARRAY[
        'pos.operate','catalog.view','receipt.reprint','shift.open',
        'shift.close']::text[])
    ) AS seed(code, name_en, name_ar, capabilities)
    ON CONFLICT (restaurant_id, code) DO NOTHING
    ''',

    // The oldest staff row is the account `--seed` created: the installer chose
    // its PIN and it is the only credential the restaurant has. It becomes the
    // owner, because otherwise this migration leaves a branch server on which
    // nobody holds `staff.manage` and therefore nobody can grant it — the
    // Management screen would be unreachable on every existing install.
    //
    // Everyone else starts as a cashier. They keep their direct grants on top,
    // so this only ever adds; and a cashier role is the floor, not a guess at
    // what somebody was trusted with.
    '''
    WITH ranked AS (
      SELECT id, restaurant_id,
             row_number() OVER (PARTITION BY restaurant_id ORDER BY created_at, id) AS position
      FROM pos_staff WHERE role_id IS NULL
    )
    UPDATE pos_staff s
    SET role_id = r.id
    FROM ranked x
    JOIN pos_roles r ON r.restaurant_id = x.restaurant_id
                    AND r.code = CASE WHEN x.position = 1 THEN 'owner' ELSE 'cashier' END
    WHERE s.id = x.id
    ''',
  ]),
  // What the platform said about each drained sale, and where this till stands
  // against the platform's configuration counter.
  //
  // The outbox gains the drain's bookkeeping: the server's id and invoice
  // number come back on delivery (POS-BE-006) and are kept beside the local
  // row, because the locally-printed reference was always provisional and the
  // authoritative number must be findable afterwards. `quarantined_at` marks a
  // record the platform *rejected for cause* (POS-BE-019) — held out of the
  // retry loop but never deleted, because a rejected sale is still money that
  // changed hands and a person has to decide what happens to it.
  PosMigration(6, 'cloud drain bookkeeping and the platform config version', [
    'ALTER TABLE pos_outbox ADD COLUMN IF NOT EXISTS server_order_id bigint',
    'ALTER TABLE pos_outbox ADD COLUMN IF NOT EXISTS server_invoice_number text',
    'ALTER TABLE pos_outbox ADD COLUMN IF NOT EXISTS totals_mismatch boolean NOT NULL DEFAULT false',
    'ALTER TABLE pos_outbox ADD COLUMN IF NOT EXISTS quarantined_at timestamptz',
    'ALTER TABLE pos_outbox ADD COLUMN IF NOT EXISTS quarantine_code text',
    // One row per restaurant: the last accepted `config_version` (the client's
    // sole precedence signal, POS-BE-025 — a lower incoming value is a rollback
    // and is refused) and when the catalog was last seeded from the platform.
    '''
    CREATE TABLE IF NOT EXISTS pos_cloud_state (
      restaurant_id        bigint      PRIMARY KEY,
      config_version       bigint      NOT NULL DEFAULT 0,
      bootstrap_synced_at  timestamptz,
      updated_at           timestamptz NOT NULL DEFAULT now()
    )
    ''',
  ]),
  // The open floor, durably. A parked table ticket is real trade in
  // progress — seats held, food possibly fired — and losing it to an app
  // restart mid-service was the sharpest data loss left in the till.
  //
  // One row per (restaurant, table); the whole ticket rides a jsonb payload
  // written by the data layer's codec. **This is the one legitimately
  // deletable POS row**: settlement removes it because the money has moved
  // into pos_orders, where the durable record lives. Everything else in this
  // schema keeps its no-DELETE discipline.
  PosMigration(7, 'parked table tickets — the open floor survives a restart', [
    '''
    CREATE TABLE IF NOT EXISTS pos_parked_tickets (
      restaurant_id          bigint      NOT NULL,
      table_id               bigint      NOT NULL,
      client_transaction_id  uuid        NOT NULL,
      payload                jsonb       NOT NULL,
      parked_at              timestamptz NOT NULL DEFAULT now(),
      PRIMARY KEY (restaurant_id, table_id)
    )
    ''',
  ]),
  // The platform's money rules, cached where the ticket can reach them.
  //
  // Until this existed the till priced tax from a device-config default —
  // 12% service, 14% VAT — while the platform priced from the tenant's own
  // rules. A tenant with no rules configured therefore had its customers
  // charged 27.68% more than the ledger recorded, caught only by the
  // `totals_mismatch` flag after the money had moved. POS-BE-013 makes the
  // SERVER the author of tax; this is where its answer lives.
  PosMigration(8, 'money configuration, authored by the platform', [
    '''
    CREATE TABLE IF NOT EXISTS pos_money_config (
      restaurant_id bigint      PRIMARY KEY,
      payload       jsonb       NOT NULL,
      synced_at     timestamptz NOT NULL DEFAULT now()
    )
    ''',
  ]),
  // An order that can be unmade, and the record of who unmade it.
  //
  // Until now `pos_orders` was written **only at settlement** and never touched
  // again. That is a fine shape for a till that can only sell: the row appears
  // when the money moves and is true forever. It is not a shape that can hold a
  // void, because a void is a thing that happens to an order that already
  // exists, and the till had nowhere to write it — `_void()` on the sale screen
  // cleared the widget's state and told nobody.
  //
  // Three things arrive together because none of them is useful alone: a
  // lifecycle the order can move through, the reasons a person picks from, and
  // a per-line event log that can tell *removed before it was cooked* from
  // *thrown away after it was*. The SRS is emphatic that those two are not the
  // same act, and a schema that records both as "line gone" cannot ever be
  // asked which happened.
  //
  // **The money columns stay immutable.** Nothing here lets a total be
  // rewritten: the new columns are status and provenance, and the till's grant
  // is column-scoped to exactly them — see `LocalBootstrap.tillGrants`.
  PosMigration(9, 'order lifecycle, void provenance and reason codes', [
    // Every row that exists today is a settled sale, so PAID is the only
    // honest default. Inventing DRAFT or CLOSED for history would be a
    // statement about orders nobody made.
    '''
    ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS status text NOT NULL DEFAULT 'PAID'
    ''',
    // Added separately from the column so a re-run is safe and so the
    // constraint can be named — an unnamed CHECK is one nobody can drop later
    // without looking it up.
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_orders ADD CONSTRAINT pos_orders_status_known CHECK (
        status IN ('DRAFT','OPEN','SENT_TO_KITCHEN','READY','PAID','CLOSED',
                   'VOIDED','CANCELLED','REFUNDED','PARTIALLY_REFUNDED'));
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    '''
    ALTER TABLE pos_orders
      ADD COLUMN IF NOT EXISTS status_changed_at timestamptz NOT NULL DEFAULT now()
    ''',
    // RESTRICT, not CASCADE: deleting a member of staff must never delete the
    // record of what they voided. Same rule `pos_shifts.closed_by` follows.
    '''
    ALTER TABLE pos_orders
      ADD COLUMN IF NOT EXISTS voided_by bigint REFERENCES pos_staff(id) ON DELETE RESTRICT
    ''',
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS voided_at timestamptz',
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS void_reason_id bigint',
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS void_note text',
    // No foreign key yet — `pos_business_days` arrives in migration 12. The
    // column lands now so that Wave A's writes can stamp it from the day it
    // exists rather than needing a backfill of orders nobody can re-date.
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS business_day_id bigint',
    // A void is either complete or it did not happen. A voided_at with no one
    // against it is a row that says the order was cancelled and refuses to say
    // by whom — which is precisely the row somebody would want to leave.
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_orders ADD CONSTRAINT pos_orders_void_is_attributed CHECK (
        (voided_at IS NULL AND voided_by IS NULL)
        OR (voided_at IS NOT NULL AND voided_by IS NOT NULL));
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_orders_status_idx
      ON pos_orders (restaurant_id, status, occurred_at DESC)
    ''',

    'ALTER TABLE pos_order_lines ADD COLUMN IF NOT EXISTS voided_at timestamptz',
    '''
    ALTER TABLE pos_order_lines
      ADD COLUMN IF NOT EXISTS voided_by bigint REFERENCES pos_staff(id) ON DELETE RESTRICT
    ''',
    'ALTER TABLE pos_order_lines ADD COLUMN IF NOT EXISTS void_reason_id bigint',
    // How much of this line has already been given back. A counter rather than
    // a sum over `pos_refund_lines` because it is the number the *next* refund
    // has to check, inside the same transaction, under the same row lock —
    // recomputing it from another table is how a line gets refunded twice.
    // Migration 11 adds the refund tables that maintain it.
    '''
    ALTER TABLE pos_order_lines
      ADD COLUMN IF NOT EXISTS refunded_quantity integer NOT NULL DEFAULT 0
    ''',
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_order_lines ADD CONSTRAINT pos_order_lines_refunded_within_sold
        CHECK (refunded_quantity >= 0 AND refunded_quantity <= quantity);
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',

    // Why somebody did it. One list, narrowed by scope, shared by every act
    // that has to answer for itself — see `SystemReasons`, which is the living
    // definition this migration freezes a copy of below.
    //
    // `requires_note` is on the row rather than the list on purpose: within one
    // picker, "Wrong item made" explains itself and "Other" does not, and a
    // list-level flag would force a note for all of them or for none.
    '''
    CREATE TABLE IF NOT EXISTS pos_reason_codes (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      scope         text        NOT NULL,
      code          text        NOT NULL,
      name_en       text        NOT NULL,
      name_ar       text,
      requires_note boolean     NOT NULL DEFAULT false,
      sort_order    integer     NOT NULL DEFAULT 0,
      is_active     boolean     NOT NULL DEFAULT true,
      created_at    timestamptz NOT NULL DEFAULT now(),
      updated_at    timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_reason_codes_scope_known CHECK (scope IN (
        'void','refund','discount','price_override',
        'pay_in','pay_out','waste','adjustment')),
      -- Per restaurant and per scope. Two restaurants on one branch server keep
      -- their own vocabularies, and the same code may legitimately mean
      -- something in a void list and something else in a waste list.
      CONSTRAINT pos_reason_codes_code_unique UNIQUE (restaurant_id, scope, code)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_reason_codes_pick_idx
      ON pos_reason_codes (restaurant_id, scope, sort_order) WHERE is_active
    ''',

    // What happened to a line, in order.
    //
    // The distinction this table exists for: removing a line before it is fired
    // is housekeeping, and voiding one after the kitchen has cooked it is
    // waste with a cost attached. Both leave the line off the bill. Only this
    // records which of the two occurred, who did it and who approved it.
    //
    // No foreign keys to staff, and names are not carried here because the
    // audit ledger already denormalises them — this table is the operational
    // record and `pos_audit_events` is the one that has to outlive its subject.
    '''
    CREATE TABLE IF NOT EXISTS pos_order_line_events (
      id                      bigserial   PRIMARY KEY,
      order_id                bigint      NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      order_line_id           bigint      REFERENCES pos_order_lines(id) ON DELETE CASCADE,
      -- Survives the line being removed before it was ever persisted, which is
      -- the whole point of recording a cancel.
      line_key                text        NOT NULL,
      event                   text        NOT NULL,
      quantity_before         integer,
      quantity_after          integer,
      unit_price_before_minor bigint,
      unit_price_after_minor  bigint,
      reason_id               bigint,
      note                    text,
      staff_id                bigint      NOT NULL,
      approved_by_id          bigint,
      occurred_at             timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_order_line_events_event_known CHECK (event IN (
        'added','quantity_changed','removed_before_send','voided_after_send',
        'price_overridden','discounted','refunded'))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_order_line_events_order_idx
      ON pos_order_line_events (order_id, occurred_at)
    ''',

    // The ten reasons, for restaurants that already exist on this server.
    //
    // Frozen literals rather than an interpolation of `SystemReasons`, for the
    // same reason migration 5's role seed is: an applied migration is history,
    // and history that changes when a Dart constant is edited is not history.
    // New restaurants are seeded from the constant by `LocalBootstrap`.
    '''
    INSERT INTO pos_reason_codes
      (restaurant_id, scope, code, name_en, name_ar, requires_note, sort_order)
    SELECT r.id, s.scope, seed.code, seed.name_en, seed.name_ar,
           seed.requires_note, seed.sort_order
    FROM pos_restaurants r
    CROSS JOIN (VALUES ('void'), ('refund'), ('discount'), ('price_override'))
      AS s(scope)
    CROSS JOIN (VALUES
      ('customer_complaint', 'Customer complaint',       'شكوى عميل',              false,  1),
      ('wrong_item',         'Wrong item made',          'صنف خطأ في التحضير',      false,  2),
      ('unavailable',        'Item unavailable (86''d)',  'الصنف غير متوفر',        false,  3),
      ('staff_meal',         'Staff meal',               'وجبة موظفين',            false,  4),
      ('manager_comp',       'Manager comp',             'ضيافة إدارة',            false,  5),
      ('price_differs',      'Price differs from menu',  'سعر مختلف عن القائمة',    false,  6),
      ('kitchen_delay',      'Kitchen took too long',    'تأخر التحضير',           false,  7),
      ('training',           'Training',                 'تدريب',                  false,  8),
      ('regular_gesture',    'Regular-customer gesture', 'مجاملة عميل دائم',        false,  9),
      ('other',              'Other — note required',    'أخرى — يلزم كتابة ملاحظة', true,  10)
    ) AS seed(code, name_en, name_ar, requires_note, sort_order)
    ON CONFLICT (restaurant_id, scope, code) DO NOTHING
    ''',
  ]),
  // Money off, and the record of who took it off.
  //
  // The till has had exactly one kind of discount until now: a
  // `discounted_price_minor` on the product, which is a *price*, not a
  // discount. It cannot be applied to an order, cannot be applied by a person,
  // carries no reason, no approver and no audit, and cannot be reported on —
  // "what did we give away last month, and who authorised it" has been an
  // unanswerable question.
  //
  // Two tables, and the split between them is the whole design. `pos_discounts`
  // is the restaurant's **configuration** — editable, versioned, and free to
  // change tomorrow. `pos_order_discounts` is a **snapshot** taken at the
  // moment of sale, holding the name, the kind and the value as they were. A
  // restaurant that renames "Staff meal" or takes 10% to 15% must not thereby
  // rewrite what a customer was charged in March, which is the same rule
  // `pos_order_lines.name_snapshot` already follows for the food.
  //
  // **Nothing is seeded.** A discount is a commercial decision, and a till that
  // arrived with somebody else's promotion configured would be inventing one.
  PosMigration(10, 'discounts, and the record of who applied them', [
    '''
    CREATE TABLE IF NOT EXISTS pos_discounts (
      id                 bigserial   PRIMARY KEY,
      restaurant_id      bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      code               text        NOT NULL,
      name_en            text        NOT NULL,
      name_ar            text,
      kind               text        NOT NULL,
      -- Basis points for a percentage, minor units for a fixed amount. Never a
      -- float and never one column doing both jobs: 1250 is 12.5% and 1250 is
      -- also 12.50 EGP, and a single column would make those indistinguishable
      -- the first time somebody read the table without the `kind` beside it.
      value_bp           integer,
      value_minor        bigint,
      scope              text        NOT NULL,
      min_order_minor    bigint,
      -- The cap on a percentage discount — "20% off, up to 50 EGP".
      max_discount_minor bigint,
      starts_at          timestamptz,
      ends_at            timestamptz,
      -- ISO-8601 day numbers, 1 = Monday. Empty means every day, which is the
      -- right reading of "the restaurant did not restrict this" — the same
      -- empty-means-everything rule the licence's `modes[]` follows.
      days_of_week       smallint[]  NOT NULL DEFAULT '{}',
      -- A window that crosses midnight is legitimate and common: 22:00–02:00 is
      -- a late-night offer, so these are deliberately NOT constrained to
      -- from < to.
      time_from          time,
      time_to            time,
      requires_customer  boolean     NOT NULL DEFAULT false,
      requires_manager   boolean     NOT NULL DEFAULT false,
      -- Not offered in the ordinary list; a person has to hold
      -- `discount.apply_restricted` to see it at all.
      is_restricted      boolean     NOT NULL DEFAULT false,
      is_active          boolean     NOT NULL DEFAULT true,
      -- Optimistic concurrency, as the catalogue already has: two managers
      -- editing one discount over the LAN must not silently overwrite each
      -- other.
      revision           integer     NOT NULL DEFAULT 1,
      created_at         timestamptz NOT NULL DEFAULT now(),
      updated_at         timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_discounts_kind_known CHECK (kind IN ('percentage', 'fixed')),
      CONSTRAINT pos_discounts_scope_known CHECK (scope IN ('order', 'item')),
      -- Exactly one value column, and it must be the one the kind names. A
      -- percentage discount carrying a fixed amount is a row nothing can price.
      CONSTRAINT pos_discounts_value_matches_kind CHECK (
        (kind = 'percentage' AND value_bp IS NOT NULL AND value_minor IS NULL)
        OR
        (kind = 'fixed' AND value_minor IS NOT NULL AND value_bp IS NULL)),
      CONSTRAINT pos_discounts_value_sane CHECK (
        (value_bp IS NULL OR (value_bp > 0 AND value_bp <= 10000))
        AND (value_minor IS NULL OR value_minor > 0)),
      CONSTRAINT pos_discounts_limits_sane CHECK (
        (min_order_minor IS NULL OR min_order_minor >= 0)
        AND (max_discount_minor IS NULL OR max_discount_minor > 0)),
      CONSTRAINT pos_discounts_window_sane CHECK (
        starts_at IS NULL OR ends_at IS NULL OR ends_at > starts_at),
      CONSTRAINT pos_discounts_code_unique UNIQUE (restaurant_id, code)
    )
    ''',
    // A `smallint[]` cannot be range-checked by a column CHECK, so the
    // constraint is written over the unnested array.
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_discounts ADD CONSTRAINT pos_discounts_days_are_days CHECK (
        days_of_week <@ ARRAY[1,2,3,4,5,6,7]::smallint[]);
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_discounts_offered_idx
      ON pos_discounts (restaurant_id, scope, is_active)
    ''',

    // What a discount applies to. No rows for a discount means it applies to
    // everything — the same empty-means-everything reading as `days_of_week`,
    // and the reason this is a table rather than three nullable columns.
    '''
    CREATE TABLE IF NOT EXISTS pos_discount_targets (
      discount_id bigint NOT NULL REFERENCES pos_discounts(id) ON DELETE CASCADE,
      target_type text   NOT NULL,
      -- text, not bigint: a category and a product are ids, an order type is a
      -- wire name (`dine_in`). One column that holds all three beats three
      -- columns of which two are always null.
      target_id   text   NOT NULL,
      CONSTRAINT pos_discount_targets_type_known
        CHECK (target_type IN ('category', 'product', 'order_type')),
      PRIMARY KEY (discount_id, target_type, target_id)
    )
    ''',

    // What was actually taken off, and by whom.
    //
    // **Every descriptive column here is a snapshot.** `discount_id` is kept
    // for reporting, and is deliberately NOT a foreign key with a cascade: a
    // restaurant retiring a promotion must not take the record of what it gave
    // away with it. Same argument as `pos_audit_events` carrying no keys.
    '''
    CREATE TABLE IF NOT EXISTS pos_order_discounts (
      id             bigserial   PRIMARY KEY,
      order_id       bigint      NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      -- NULL means the whole order. That distinction is load-bearing on screen
      -- as well as in the ledger: a line discount renders inside its line in
      -- the cart, an order discount renders in the totals block.
      order_line_id  bigint      REFERENCES pos_order_lines(id) ON DELETE CASCADE,
      discount_id    bigint,
      name_snapshot  text        NOT NULL,
      kind           text        NOT NULL,
      value_bp       integer,
      value_minor    bigint,
      -- What it actually came to, after any cap. This is the number that
      -- reduces the bill; the value above is only how it was worked out.
      amount_minor   bigint      NOT NULL,
      reason_id      bigint,
      note           text,
      applied_by     bigint      NOT NULL,
      -- Set when the discount was above the applier's limit and a supervisor
      -- lent the permission. Both people on the row, as everywhere else.
      approved_by_id bigint,
      applied_at     timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_order_discounts_kind_known CHECK (kind IN ('percentage', 'fixed')),
      CONSTRAINT pos_order_discounts_amount_positive CHECK (amount_minor > 0)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_order_discounts_order_idx
      ON pos_order_discounts (order_id)
    ''',
    // "Every discount this person gave last month" is the report that makes the
    // permission worth having.
    '''
    CREATE INDEX IF NOT EXISTS pos_order_discounts_applier_idx
      ON pos_order_discounts (applied_by, applied_at DESC)
    ''',

    // The total taken off the order, stored beside the other totals.
    //
    // Derivable by summing `pos_order_discounts`, and stored anyway, for the
    // same reason `pos_shifts.variance_minor` is: it is a number that appears
    // on a receipt somebody kept, and recomputing it later from rows that may
    // have moved on would quietly rewrite what the customer was told.
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS discount_minor bigint NOT NULL DEFAULT 0',
    // A discount bigger than the goods is not a discount, it is a negative
    // sale. The database refuses to hold one.
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_orders ADD CONSTRAINT pos_orders_discount_sane
        CHECK (discount_minor >= 0 AND discount_minor <= subtotal_minor);
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',

    // How much a role may take off by hand, before a supervisor is needed.
    //
    // **Interim, and named as such.** Wave C moves these into
    // `pos_permission_limits`, which can express a limit per person as well as
    // per role, and can carry the refund ceilings too. They live here now
    // because the discount feature needs a ceiling to enforce and a screen
    // cannot wait for a permission-model rewrite to have one.
    //
    // NULL means **unlimited**, not zero. Reading a missing cap as zero would
    // leave every existing role — including the owner's — unable to discount
    // anything the moment this migration ran.
    'ALTER TABLE pos_roles ADD COLUMN IF NOT EXISTS max_discount_bp integer',
    'ALTER TABLE pos_roles ADD COLUMN IF NOT EXISTS max_discount_minor bigint',
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_roles ADD CONSTRAINT pos_roles_discount_limits_sane CHECK (
        (max_discount_bp IS NULL OR (max_discount_bp >= 0 AND max_discount_bp <= 10000))
        AND (max_discount_minor IS NULL OR max_discount_minor >= 0));
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
  ]),
  // An order that cannot say who sold it is one nobody can question. Until now
  // the only person on a `pos_orders` row was whoever *voided* it — the record
  // named the exception and not the sale.
  //
  // `shift_id` is not an answer to this. It names the drawer, and a drawer is
  // worked by more than one person; on a two-cashier shift, attributing every
  // sale to whoever opened the till is not a smaller truth, it is a wrong one.
  //
  // Three things need this before they can be built: order history (§90) lists
  // the seller, a refund (§18) is issued against a sale somebody made, and
  // sales-by-staff (§59) is a report with no subject without it.
  PosMigration(11, 'who sold it', [
    // Nullable, because every order already written was written without one and
    // there is nobody to backfill them with. An honest blank beats a name
    // chosen by a query.
    //
    // RESTRICT, like `voided_by` and `pos_shifts.opened_by`: deleting a member
    // of staff must never delete the record of what they sold.
    '''
    ALTER TABLE pos_orders
      ADD COLUMN IF NOT EXISTS served_by bigint REFERENCES pos_staff(id) ON DELETE RESTRICT
    ''',
    // History is read one branch at a time, newest first, which is neither of
    // the indexes this table already has: the unique key on the invoice is
    // useless without a number to look up, and `pos_orders_status_idx` only
    // helps when a status filter is set.
    '''
    CREATE INDEX IF NOT EXISTS pos_orders_history_idx
      ON pos_orders (restaurant_id, branch_id, occurred_at DESC)
    ''',
    // Partial, because most orders have no seller yet and an index over a
    // column that is mostly NULL is mostly wasted pages.
    '''
    CREATE INDEX IF NOT EXISTS pos_orders_served_by_idx
      ON pos_orders (restaurant_id, served_by, occurred_at DESC)
      WHERE served_by IS NOT NULL
    ''',
  ]),
  // Money going back out of the drawer.
  //
  // Three tables and four rules, and the rules live here rather than in Dart
  // for the reason the whole schema does: a till is not the only thing that can
  // write to this database, and "we always call the repository" is a promise
  // nobody can keep across a psql prompt, a sync path and a build from next
  // year.
  //
  // The rules:
  //
  //  1. A line cannot be refunded more times than it was sold. Held by the
  //     `refunded_quantity` counter migration 9 already constrained to
  //     `<= quantity` — this migration adds the trigger that maintains it.
  //  2. An order cannot give back more than it took. Same shape: a
  //     `refunded_minor` counter with a CHECK against `total_minor`.
  //  3. A refund line must belong to the order being refunded. Not in the
  //     original plan; it is the one that would otherwise let a mistyped id
  //     refund somebody else's food.
  //  4. A refund says where the money went, and the tender adds up to the
  //     refund. Deferred to commit, because the payments are inserted after
  //     the refund they belong to.
  PosMigration(12, 'refunds — money going back, and the record of it', [
    // The counter, not a SUM over `pos_refunds`. It is the number the *next*
    // refund has to check, inside the same transaction, under the same row
    // lock — recomputing it from another table is how an order gets refunded
    // twice at two tills.
    '''
    ALTER TABLE pos_orders
      ADD COLUMN IF NOT EXISTS refunded_minor bigint NOT NULL DEFAULT 0
    ''',
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_orders ADD CONSTRAINT pos_orders_refunded_within_taken CHECK (
        refunded_minor >= 0 AND refunded_minor <= total_minor);
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',

    // RESTRICT on the order: deleting a sale must never orphan the record of
    // money given back against it.
    //
    // `reason_id` is nullable, which is a deliberate departure from the plan's
    // NOT NULL. §18 lists `refund.reason_required` as a *setting* with a
    // default of true — a NOT NULL column would make the off position
    // unimplementable, and a database that forbids a configuration the
    // specification permits is a database that will be worked around. The
    // policy is enforced in `RefundPolicy`, where it can be configured.
    '''
    CREATE TABLE IF NOT EXISTS pos_refunds (
      id                bigserial    PRIMARY KEY,
      client_refund_id  uuid         NOT NULL,
      restaurant_id     bigint       NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id         bigint       NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      terminal_id       uuid         NOT NULL,
      order_id          bigint       NOT NULL REFERENCES pos_orders(id) ON DELETE RESTRICT,
      shift_id          bigint       REFERENCES pos_shifts(id) ON DELETE SET NULL,
      business_day_id   bigint,
      kind              text         NOT NULL,
      subtotal_minor    bigint       NOT NULL,
      discount_minor    bigint       NOT NULL DEFAULT 0,
      service_minor     bigint       NOT NULL,
      vat_minor         bigint       NOT NULL,
      total_minor       bigint       NOT NULL,
      reason_id         bigint       REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
      note              text,
      refunded_by       bigint       NOT NULL REFERENCES pos_staff(id) ON DELETE RESTRICT,
      approved_by_id    bigint       REFERENCES pos_staff(id) ON DELETE RESTRICT,
      occurred_at       timestamptz  NOT NULL DEFAULT now(),
      -- Idempotency, exactly as an order has it. A till that retries after a
      -- timeout gets the original refund back, never a second one.
      CONSTRAINT pos_refunds_client_id_unique
        UNIQUE (restaurant_id, client_refund_id),
      CONSTRAINT pos_refunds_kind_known CHECK (kind IN ('full', 'partial')),
      -- A refund of nothing is not a refund. It is a row somebody would write
      -- to make a reason code appear against an order without giving anything
      -- back.
      CONSTRAINT pos_refunds_total_positive CHECK (total_minor > 0),
      CONSTRAINT pos_refunds_parts_sane CHECK (
        subtotal_minor >= 0 AND discount_minor >= 0
        AND service_minor >= 0 AND vat_minor >= 0)
    )
    ''',
    'CREATE INDEX IF NOT EXISTS pos_refunds_order_idx ON pos_refunds (order_id)',
    '''
    CREATE INDEX IF NOT EXISTS pos_refunds_history_idx
      ON pos_refunds (restaurant_id, branch_id, occurred_at DESC)
    ''',

    // RESTRICT on the order line for the same reason as the order: the line is
    // what the counter hangs off, and losing it would leave a quantity nothing
    // can explain.
    '''
    CREATE TABLE IF NOT EXISTS pos_refund_lines (
      id               bigserial  PRIMARY KEY,
      refund_id        bigint     NOT NULL REFERENCES pos_refunds(id) ON DELETE CASCADE,
      order_line_id    bigint     NOT NULL REFERENCES pos_order_lines(id) ON DELETE RESTRICT,
      quantity         integer    NOT NULL,
      unit_price_minor bigint     NOT NULL,
      line_total_minor bigint     NOT NULL,
      -- The name as it was sold, again. A dish renamed in March must not
      -- rewrite what a refund receipt said in January.
      name_snapshot    text       NOT NULL,
      CONSTRAINT pos_refund_lines_quantity_positive CHECK (quantity > 0),
      CONSTRAINT pos_refund_lines_prices_sane
        CHECK (unit_price_minor >= 0 AND line_total_minor >= 0),
      -- One row per line per refund. Two rows for the same line inside one
      -- refund would still total correctly and would make the receipt
      -- unreadable.
      CONSTRAINT pos_refund_lines_once_per_refund UNIQUE (refund_id, order_line_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_refund_lines_order_line_idx
      ON pos_refund_lines (order_line_id)
    ''',

    '''
    CREATE TABLE IF NOT EXISTS pos_refund_payments (
      id             bigserial    PRIMARY KEY,
      refund_id      bigint       NOT NULL REFERENCES pos_refunds(id) ON DELETE CASCADE,
      tender_type_id bigint       NOT NULL,
      label          text         NOT NULL,
      amount_minor   bigint       NOT NULL,
      reference      varchar(80),
      occurred_at    timestamptz  NOT NULL DEFAULT now(),
      CONSTRAINT pos_refund_payments_amount_positive CHECK (amount_minor > 0)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_refund_payments_refund_idx
      ON pos_refund_payments (refund_id)
    ''',

    // ── The triggers that hold the counters ──────────────────────────────
    //
    // SECURITY DEFINER, and the till is deliberately NOT granted UPDATE on
    // either counter. The effect is that `refunded_quantity` and
    // `refunded_minor` can only move by inserting a refund row: the counter
    // and the record it summarises cannot disagree, because there is no way to
    // write one without the other.
    //
    // `search_path` is pinned. A SECURITY DEFINER function that resolves its
    // own table names through a caller-controlled search path is the textbook
    // privilege-escalation hole.
    '''
    CREATE OR REPLACE FUNCTION pos_refund_applied() RETURNS trigger
      LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS \$fn\$
    DECLARE
      sold pos_orders%ROWTYPE;
    BEGIN
      -- FOR UPDATE, so two tills refunding the same order queue rather than
      -- both reading a stale `refunded_minor` and both being allowed.
      SELECT * INTO sold FROM pos_orders WHERE id = NEW.order_id FOR UPDATE;

      IF sold.restaurant_id <> NEW.restaurant_id
         OR sold.branch_id <> NEW.branch_id THEN
        RAISE EXCEPTION
          'a refund must belong to the same branch as the order it refunds';
      END IF;

      -- Money that never arrived cannot go back. A voided order took nothing;
      -- a fully refunded one has nothing left.
      IF sold.status NOT IN ('PAID', 'CLOSED', 'PARTIALLY_REFUNDED') THEN
        RAISE EXCEPTION 'order % is %, so there is nothing to refund',
          sold.id, sold.status;
      END IF;

      UPDATE pos_orders
         SET refunded_minor = refunded_minor + NEW.total_minor,
             -- Derived from the counter rather than passed in, so the status
             -- and the money can never drift apart.
             status = CASE
               WHEN refunded_minor + NEW.total_minor >= total_minor
                 THEN 'REFUNDED' ELSE 'PARTIALLY_REFUNDED' END,
             status_changed_at = NEW.occurred_at
       WHERE id = NEW.order_id;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_refunds_apply ON pos_refunds',
    '''
    CREATE TRIGGER pos_refunds_apply AFTER INSERT ON pos_refunds
      FOR EACH ROW EXECUTE FUNCTION pos_refund_applied()
    ''',

    '''
    CREATE OR REPLACE FUNCTION pos_refund_line_applied() RETURNS trigger
      LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS \$fn\$
    BEGIN
      -- The `order_id` clause is the point. Without it a mistyped line id
      -- refunds a quantity off somebody else's order, and every total still
      -- adds up.
      UPDATE pos_order_lines
         SET refunded_quantity = refunded_quantity + NEW.quantity
       WHERE id = NEW.order_line_id
         AND order_id = (SELECT order_id FROM pos_refunds WHERE id = NEW.refund_id);

      IF NOT FOUND THEN
        RAISE EXCEPTION
          'refund line % does not belong to the order being refunded',
          NEW.order_line_id;
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_refund_lines_apply ON pos_refund_lines',
    '''
    CREATE TRIGGER pos_refund_lines_apply AFTER INSERT ON pos_refund_lines
      FOR EACH ROW EXECUTE FUNCTION pos_refund_line_applied()
    ''',

    // Deferred to commit: the payments are inserted after the refund they
    // belong to, so an immediate check would refuse every refund ever written.
    '''
    CREATE OR REPLACE FUNCTION pos_refund_tender_balances() RETURNS trigger
      LANGUAGE plpgsql AS \$fn\$
    DECLARE
      tendered bigint;
    BEGIN
      SELECT COALESCE(SUM(amount_minor), 0) INTO tendered
        FROM pos_refund_payments WHERE refund_id = NEW.id;

      IF tendered <> NEW.total_minor THEN
        RAISE EXCEPTION
          'refund % is %, but % was tendered back — a refund that does not foot is one nobody can reconcile against a drawer',
          NEW.id, NEW.total_minor, tendered;
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_refunds_tendered_in_full ON pos_refunds',
    '''
    CREATE CONSTRAINT TRIGGER pos_refunds_tendered_in_full
      AFTER INSERT ON pos_refunds
      DEFERRABLE INITIALLY DEFERRED
      FOR EACH ROW EXECUTE FUNCTION pos_refund_tender_balances()
    ''',

    // The refund reasons §18 asks for. Seeded like migration 9's, and only
    // where the restaurant has none — a restaurant that has edited its list
    // must not have this build's opinion pushed back over it.
    '''
    INSERT INTO pos_reason_codes (restaurant_id, scope, code, name_en, name_ar, sort_order)
    SELECT r.id, v.scope, v.code, v.name_en, v.name_ar, v.sort_order
      FROM pos_restaurants r
     CROSS JOIN (VALUES
       ('refund', 'customer_unhappy', 'Customer not happy', 'العميل غير راضٍ', 1),
       ('refund', 'wrong_item',       'Wrong item served',  'صنف خاطئ',        2),
       ('refund', 'quality',          'Quality problem',    'مشكلة في الجودة', 3),
       ('refund', 'overcharged',      'Overcharged',        'حُوسب بالزيادة',  4),
       ('refund', 'order_cancelled',  'Order cancelled',    'أُلغي الطلب',     5)
     ) AS v(scope, code, name_en, name_ar, sort_order)
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_reason_codes existing
        WHERE existing.restaurant_id = r.id AND existing.scope = 'refund')
    ''',
  ]),
  // The owner role must hold every capability. It is stated in
  // `SystemRoles.owner`, enforced by `RolesRepository.save`, and was true of
  // every database at the moment it was seeded — and then Wave A added
  // `order.item.delete_before_send`, `order.item.delete_after_send` and
  // `order.view_all`, and every branch server seeded before that kept an owner
  // who could not grant them.
  //
  // That is the exact failure the invariant exists to prevent: a restaurant
  // reaching a state where nobody can grant a capability nobody holds.
  //
  // **Additive, never subtractive.** The union leaves anything a restaurant
  // configured for itself alone, and re-running adds nothing. Only the *owner*
  // is touched: manager, supervisor and cashier are defaults a restaurant
  // edits, and pushing this build's opinion back over an edited role is the
  // thing migration 12's reason seed was careful not to do.
  //
  // The list is a frozen literal, not an interpolation of `PosCapability.all`.
  // An applied migration is history, and history that changes when a Dart
  // constant is edited is not history. A capability added after this needs its
  // own migration — which is the point: somebody has to think about it.
  PosMigration(13, 'the owner role holds every capability Wave A added', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY[
                 'order.item.delete_before_send',
                 'order.item.delete_after_send',
                 'order.view_all'
               ]::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY[
         'order.item.delete_before_send',
         'order.item.delete_after_send',
         'order.view_all'
       ]::text[])
    ''',
  ]),
  // Wave B's foundation: what the restaurant has configured, what is in the
  // drawer, and which trading day a sale belongs to.
  //
  // The settings table lands here rather than in Wave D on purpose. Blind
  // close, the business-day start time and the refund policy are all settings,
  // and hard-coding them now means moving them twice.
  PosMigration(14, 'settings, cash movements and the business day', [
    // Scoped key/value, read as a whole and parsed by typed accessors in Dart.
    //
    // `scope_id` is NOT NULL with an empty-string default rather than nullable,
    // because PostgreSQL treats NULLs as distinct in a UNIQUE constraint — a
    // nullable column here would happily accept the same restaurant-level key
    // twice, and the second write would silently not be an update.
    //
    // `value` is text, not jsonb. Every reader is a typed accessor that knows
    // what shape it wants ('06:00', 'true', '15000'), and a jsonb column would
    // add a parse step on both sides to buy type checking nothing performs.
    '''
    CREATE TABLE IF NOT EXISTS pos_settings (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      scope         text        NOT NULL,
      scope_id      text        NOT NULL DEFAULT '',
      key           text        NOT NULL,
      value         text        NOT NULL,
      updated_at    timestamptz NOT NULL DEFAULT now(),
      updated_by    bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_settings_scope_known
        CHECK (scope IN ('restaurant', 'branch', 'terminal')),
      -- A restaurant-scoped row names no scope; a narrower one must.
      CONSTRAINT pos_settings_scope_id_present CHECK (
        (scope = 'restaurant' AND scope_id = '')
        OR (scope <> 'restaurant' AND scope_id <> '')),
      CONSTRAINT pos_settings_unique_key
        UNIQUE (restaurant_id, scope, scope_id, key)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_settings_lookup_idx
      ON pos_settings (restaurant_id, key)
    ''',

    // A drawer is a physical thing. Most tills have one and it is theirs, which
    // is why `terminal_id` is nullable — a shared drawer at a service counter
    // belongs to the branch, not to a machine.
    '''
    CREATE TABLE IF NOT EXISTS pos_cash_drawers (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id     bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      terminal_id   uuid        REFERENCES pos_terminals(id) ON DELETE SET NULL,
      name          text        NOT NULL,
      is_active     boolean     NOT NULL DEFAULT true,
      created_at    timestamptz NOT NULL DEFAULT now()
    )
    ''',

    // The trading day, which is not the calendar day. A restaurant that closes
    // at 2 a.m. takes money on Saturday that belongs to Friday's takings, and
    // `day.start_time` is what decides. Resolved once when the order is
    // written and stored — never derived at read time, because the offset is a
    // setting somebody can change and a report that re-derived it would
    // silently re-date history.
    '''
    CREATE TABLE IF NOT EXISTS pos_business_days (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id     bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      business_date date        NOT NULL,
      opened_at     timestamptz NOT NULL DEFAULT now(),
      opened_by     bigint      REFERENCES pos_staff(id) ON DELETE RESTRICT,
      closed_at     timestamptz,
      closed_by     bigint      REFERENCES pos_staff(id) ON DELETE RESTRICT,
      -- Closed over the top of blockers. The reason is not optional when it is.
      forced        boolean     NOT NULL DEFAULT false,
      force_reason  text,
      gross_minor   bigint,
      net_minor     bigint,
      CONSTRAINT pos_business_days_unique
        UNIQUE (restaurant_id, branch_id, business_date),
      CONSTRAINT pos_business_days_closed_is_complete CHECK (
        (closed_at IS NULL AND closed_by IS NULL)
        OR (closed_at IS NOT NULL AND closed_by IS NOT NULL)),
      -- A forced close with no reason is the row somebody would want to leave.
      CONSTRAINT pos_business_days_force_is_explained CHECK (
        NOT forced OR (force_reason IS NOT NULL AND force_reason <> ''))
    )
    ''',
    // One open day per branch, held by the database rather than by a query
    // somebody remembers to run. Two open days is two sets of takings for one
    // evening, and nothing downstream could tell which was which.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_business_days_one_open
      ON pos_business_days (restaurant_id, branch_id)
      WHERE closed_at IS NULL
    ''',

    // Money into and out of the drawer that is not a sale.
    //
    // **Amounts are always positive and the `kind` carries the direction.** A
    // pay-out stored as a negative amount under `kind = 'pay_out'` would be
    // negated twice by anything that reads the kind, and the two conventions
    // would coexist for exactly as long as it took somebody to write the second
    // reader.
    '''
    CREATE TABLE IF NOT EXISTS pos_cash_movements (
      id              bigserial   PRIMARY KEY,
      restaurant_id   bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id       bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      terminal_id     uuid        NOT NULL,
      drawer_id       bigint      REFERENCES pos_cash_drawers(id) ON DELETE SET NULL,
      -- NOT NULL, unlike an order's. Cash cannot move without an open drawer,
      -- and a movement nobody can attribute to a shift is one nothing can
      -- reconcile.
      shift_id        bigint      NOT NULL REFERENCES pos_shifts(id) ON DELETE RESTRICT,
      business_day_id bigint,
      kind            text        NOT NULL,
      amount_minor    bigint      NOT NULL DEFAULT 0,
      reason_id       bigint      REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
      note            text,
      staff_id        bigint      NOT NULL REFERENCES pos_staff(id) ON DELETE RESTRICT,
      approved_by_id  bigint      REFERENCES pos_staff(id) ON DELETE RESTRICT,
      occurred_at     timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_cash_movements_kind_known CHECK (kind IN (
        'pay_in', 'pay_out', 'drawer_open', 'float_adjust')),
      -- Opening the drawer moves nothing. Everything else moves something.
      --
      -- Written as a CASE rather than as the plan's
      -- `(kind = 'drawer_open' AND amount_minor = 0) OR amount_minor > 0`,
      -- which does not say that: a `drawer_open` carrying 100 fails the first
      -- clause, passes the second, and is accepted. The first test written
      -- against this caught it.
      CONSTRAINT pos_cash_movements_amount_matches_kind CHECK (
        CASE WHEN kind = 'drawer_open'
             THEN amount_minor = 0
             ELSE amount_minor > 0 END)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_cash_movements_shift_idx
      ON pos_cash_movements (shift_id, occurred_at)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_cash_movements_day_idx
      ON pos_cash_movements (restaurant_id, branch_id, occurred_at DESC)
    ''',

    // The late foreign keys. `business_day_id` has been a bare bigint on orders
    // since migration 9 and on refunds since migration 12, precisely so that
    // those writes could stamp it from the day this table existed rather than
    // needing a backfill of rows nobody can re-date.
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_orders ADD CONSTRAINT pos_orders_business_day_fk
        FOREIGN KEY (business_day_id) REFERENCES pos_business_days(id)
        ON DELETE RESTRICT;
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_refunds ADD CONSTRAINT pos_refunds_business_day_fk
        FOREIGN KEY (business_day_id) REFERENCES pos_business_days(id)
        ON DELETE RESTRICT;
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    '''
    ALTER TABLE pos_shifts ADD COLUMN IF NOT EXISTS business_day_id bigint
      REFERENCES pos_business_days(id) ON DELETE RESTRICT
    ''',
    // §26: a shift opened over a refusal — outside hours, or a second shift on
    // one drawer — names who allowed it.
    '''
    ALTER TABLE pos_shifts ADD COLUMN IF NOT EXISTS opened_with_approval_by bigint
      REFERENCES pos_staff(id) ON DELETE RESTRICT
    ''',

    // The reasons a pay-in and a pay-out pick from. Migration 9 provisioned
    // both scopes and seeded neither; §22 needs them now. Only where the
    // restaurant has none, for the same reason migration 12's refund reasons
    // are: a restaurant that has edited its list must not have this build's
    // opinion pushed back over it.
    '''
    INSERT INTO pos_reason_codes (restaurant_id, scope, code, name_en, name_ar, sort_order)
    SELECT r.id, v.scope, v.code, v.name_en, v.name_ar, v.sort_order
      FROM pos_restaurants r
     CROSS JOIN (VALUES
       ('pay_in',  'float_top_up',  'Float top-up',      'تعزيز العهدة',      1),
       ('pay_in',  'owner_deposit', 'Owner deposit',     'إيداع من المالك',   2),
       ('pay_in',  'correction',    'Correcting a count','تصحيح جرد',         3),
       ('pay_out', 'supplier',      'Supplier payment',  'دفعة لمورّد',       1),
       ('pay_out', 'petty_expense', 'Petty expense',     'مصروف نثري',        2),
       ('pay_out', 'staff_advance', 'Staff advance',     'سلفة موظف',         3),
       ('pay_out', 'bank_drop',     'Bank drop',         'توريد للبنك',       4),
       ('pay_out', 'correction',    'Correcting a count','تصحيح جرد',         5)
     ) AS v(scope, code, name_en, name_ar, sort_order)
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_reason_codes existing
        WHERE existing.restaurant_id = r.id AND existing.scope = v.scope)
    ''',
  ]),
  // Wave B's five keys, on the owner role.
  //
  // Migration 13 said this would be needed again: *"a capability added after
  // this needs its own migration — which is the point, because somebody has to
  // think about it."* This is that migration, and the thinking is that a
  // supervisor may see the expected drawer and the variance, an owner may force
  // a day closed, and neither is a default anybody inherits by accident.
  //
  // Same shape as 13: additive union, idempotent, owner only, frozen literals.
  PosMigration(15, 'the owner role holds the capabilities Wave B added', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY[
                 'cash.open_without_sale',
                 'shift.view_expected_cash',
                 'cash.variance.view',
                 'day.close',
                 'day.force_close'
               ]::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY[
         'cash.open_without_sale',
         'shift.view_expected_cash',
         'cash.variance.view',
         'day.close',
         'day.force_close'
       ]::text[])
    ''',
    // §22 and §24 named the same question twice. `PosCapability.canonical`
    // folds the duplicate on read; this folds it in storage, so a role editor
    // does not show a checkbox for a key the code has stopped believing in.
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               array_remove(capabilities, 'cash.view_expected')
               || ARRAY['shift.view_expected_cash']::text[]))
     WHERE 'cash.view_expected' = ANY(capabilities)
    ''',
  ]),
  // Tax as a breakdown rather than a single figure.
  //
  // The risk register promised this in v1 — *"the money model carries a
  // `tax_lines[]` breakdown from day one so a compliance layer has something to
  // attach to"* — and nothing was built. `pos_orders.vat_minor` is one number
  // with no rate behind it, which cannot express a zero-rated bottle of water
  // beside a standard-rated meal, and cannot produce the per-rate breakdown
  // Egypt's ETA e-receipt requires.
  //
  // It lands **before** anything is filed, because a tax breakdown cannot be
  // retrofitted onto orders already sent to a tax authority.
  PosMigration(16, 'tax groups, and the tax breakdown a filing needs', [
    '''
    CREATE TABLE IF NOT EXISTS pos_tax_groups (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      name_en       text        NOT NULL,
      name_ar       text,
      -- Basis points, like every other rate in this schema. 1400 = 14%.
      rate_bp       integer     NOT NULL,
      -- Exactly one per restaurant, enforced below. It is what a product with
      -- no group of its own is charged at.
      is_default    boolean     NOT NULL DEFAULT false,
      is_active     boolean     NOT NULL DEFAULT true,
      created_at    timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_tax_groups_rate_sane
        CHECK (rate_bp >= 0 AND rate_bp <= 10000),
      CONSTRAINT pos_tax_groups_name_unique UNIQUE (restaurant_id, name_en)
    )
    ''',
    // One default, held by the database. Two would make "what does an
    // unclassified product cost" a question with two answers.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_tax_groups_one_default
      ON pos_tax_groups (restaurant_id) WHERE is_default
    ''',

    // Nullable: "nobody has said" and "somebody chose the standard rate" are
    // different facts. The first follows the restaurant if it changes its
    // default; the second does not.
    '''
    ALTER TABLE pos_products ADD COLUMN IF NOT EXISTS tax_group_id bigint
      REFERENCES pos_tax_groups(id) ON DELETE SET NULL
    ''',

    // The breakdown itself. One row per **rate** per order, not per line: tax
    // is filed by rate, and rounding once per rate is what keeps a ticket's
    // arithmetic identical to what it was when every product shared one.
    //
    // `name_snapshot` and `rate_bp` are snapshots for the same reason a line's
    // name is: a restaurant that renames "VAT 14%" or is moved to 15% next year
    // must not rewrite what a receipt said today.
    '''
    CREATE TABLE IF NOT EXISTS pos_order_taxes (
      id            bigserial PRIMARY KEY,
      order_id      bigint    NOT NULL REFERENCES pos_orders(id) ON DELETE CASCADE,
      tax_group_id  bigint    REFERENCES pos_tax_groups(id) ON DELETE SET NULL,
      name_snapshot text      NOT NULL,
      rate_bp       integer   NOT NULL,
      base_minor    bigint    NOT NULL,
      amount_minor  bigint    NOT NULL,
      CONSTRAINT pos_order_taxes_sane CHECK (
        rate_bp >= 0 AND rate_bp <= 10000
        AND base_minor >= 0 AND amount_minor >= 0),
      -- One row per rate per order. A second row for the same rate would be a
      -- breakdown that does not break anything down.
      CONSTRAINT pos_order_taxes_one_per_rate UNIQUE (order_id, rate_bp, name_snapshot)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_order_taxes_order_idx
      ON pos_order_taxes (order_id)
    ''',

    // Every restaurant gets the rate it has been charging all along, named.
    //
    // Read out of `pos_money_config`'s payload where one exists, so a branch on
    // 15% keeps 15% — reverting it to Egypt's headline 14% would change what
    // customers are charged, which a migration must never do. The path matches
    // `MoneyConfigCodec`: the first entry of `tax_rules` carrying a `rate_bp`.
    '''
    INSERT INTO pos_tax_groups (restaurant_id, name_en, name_ar, rate_bp, is_default)
    SELECT r.id, 'VAT', 'ضريبة القيمة المضافة',
           COALESCE(
             (SELECT (m.payload -> 'tax_rules' -> 0 ->> 'rate_bp')::integer
                FROM pos_money_config m
               WHERE m.restaurant_id = r.id
                 AND jsonb_typeof(m.payload -> 'tax_rules') = 'array'
                 AND jsonb_array_length(m.payload -> 'tax_rules') > 0),
             1400),
           true
      FROM pos_restaurants r
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_tax_groups g WHERE g.restaurant_id = r.id)
    ''',

    // Backfill the breakdown for orders that already exist.
    //
    // One line each, at the restaurant's default rate, based on whatever the
    // order actually charged. It is not a reconstruction of what the rate *was*
    // — nothing recorded that — but it is the honest statement that this much
    // tax was taken, and it means no order is missing a breakdown entirely.
    '''
    INSERT INTO pos_order_taxes (order_id, tax_group_id, name_snapshot, rate_bp,
                                 base_minor, amount_minor)
    SELECT o.id, g.id, g.name_en, g.rate_bp,
           GREATEST(o.subtotal_minor - o.discount_minor + o.service_minor, 0),
           o.vat_minor
      FROM pos_orders o
      JOIN pos_tax_groups g
        ON g.restaurant_id = o.restaurant_id AND g.is_default
     WHERE o.vat_minor > 0
       AND NOT EXISTS (
         SELECT 1 FROM pos_order_taxes t WHERE t.order_id = o.id)
    ''',
  ]),
  // What a branch charges, and what a modifier group allows.
  //
  // Two menu gaps the market treats as table stakes and this schema could not
  // express: delivery prices differing from dine-in (Foodics calls these
  // Location Rules), and the modifier economics every competitor ships — free
  // allowances, pre-selected defaults, a minimum selection.
  PosMigration(17, 'per-branch and per-channel prices, modifier economics', [
    // One row per product per (branch, order type) that differs from the menu.
    //
    // An override table rather than columns on the product: a restaurant with
    // one price for everything writes no rows at all, and the common case stays
    // exactly as cheap to read as it was. Columns would have put four nullable
    // prices on every product to serve the minority that use them.
    '''
    CREATE TABLE IF NOT EXISTS pos_product_prices (
      id          bigserial PRIMARY KEY,
      product_id  bigint    NOT NULL REFERENCES pos_products(id) ON DELETE CASCADE,
      branch_id   bigint    REFERENCES pos_branches(id) ON DELETE CASCADE,
      -- NULL means "every order type at this branch". A row naming one applies
      -- only to it, and beats the branch-wide row — same most-specific-wins
      -- rule the settings table follows.
      order_type  text,
      price_minor bigint,
      -- Sold here at all. A branch that has run out for the season sets false
      -- rather than deleting a product other branches still sell.
      is_available boolean  NOT NULL DEFAULT true,
      CONSTRAINT pos_product_prices_price_sane
        CHECK (price_minor IS NULL OR price_minor >= 0),
      CONSTRAINT pos_product_prices_order_type_known CHECK (
        order_type IS NULL
        OR order_type IN ('dine_in', 'takeaway', 'delivery', 'drive_thru')),
      -- A row that overrides nothing is a row somebody will wonder about.
      CONSTRAINT pos_product_prices_says_something
        CHECK (price_minor IS NOT NULL OR NOT is_available)
    )
    ''',
    // NULLs are distinct in a UNIQUE constraint, so the branch-wide and
    // order-type-wide rows need their own partial indexes to be unique at all.
    // Without these a product could carry two different delivery prices and
    // nothing would say which was meant.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_product_prices_specific
      ON pos_product_prices (product_id, branch_id, order_type)
      WHERE branch_id IS NOT NULL AND order_type IS NOT NULL
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_product_prices_branch_wide
      ON pos_product_prices (product_id, branch_id)
      WHERE branch_id IS NOT NULL AND order_type IS NULL
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_product_prices_channel_wide
      ON pos_product_prices (product_id, order_type)
      WHERE branch_id IS NULL AND order_type IS NOT NULL
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_product_prices_lookup_idx
      ON pos_product_prices (branch_id, product_id)
    ''',

    // Modifier economics, on the group.
    //
    // `free_options` is the one worth naming: "two toppings included, then 5.00
    // each" is how half the market prices a pizza, and the schema could express
    // neither half of that sentence.
    '''
    ALTER TABLE pos_modifier_groups
      ADD COLUMN IF NOT EXISTS min_select integer NOT NULL DEFAULT 0
    ''',
    '''
    ALTER TABLE pos_modifier_groups
      ADD COLUMN IF NOT EXISTS free_options integer NOT NULL DEFAULT 0
    ''',
    '''
    DO \$\$ BEGIN
      ALTER TABLE pos_modifier_groups ADD CONSTRAINT pos_modifier_groups_selection_sane
        CHECK (min_select >= 0 AND free_options >= 0 AND min_select <= max_select);
    EXCEPTION WHEN duplicate_object THEN NULL; END \$\$
    ''',
    // A required group is one that needs at least one. Stated once here so the
    // two ways of saying it cannot drift apart.
    '''
    UPDATE pos_modifier_groups SET min_select = 1
     WHERE is_required AND min_select = 0
    ''',

    // Pre-selected when the sheet opens. "Regular size" already ticked is the
    // difference between three taps and one.
    '''
    ALTER TABLE pos_modifiers
      ADD COLUMN IF NOT EXISTS is_default boolean NOT NULL DEFAULT false
    ''',
  ]),
  // Combos — a meal at one price.
  //
  // Ubiquitous in Egyptian QSR and unpriceable until now: the schema could
  // describe a sandwich, chips and a drink as three lines at three prices, and
  // had no way to say the three together cost 85.00.
  //
  // A combo is **not** a product with modifiers. Its components are real menu
  // items that a kitchen has to make and a receipt has to list, where a modifier
  // is an adjustment to one item. Flattening them into modifiers would price
  // correctly and hand the kitchen a docket for a sandwich with "chips" written
  // on the side of it.
  PosMigration(18, 'combos — a meal at one price', [
    '''
    CREATE TABLE IF NOT EXISTS pos_combos (
      id            bigserial PRIMARY KEY,
      restaurant_id bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- One category, like a product: it has to appear somewhere on the grid.
      category_id   bigint    NOT NULL REFERENCES pos_categories(id) ON DELETE RESTRICT,
      name_en       text      NOT NULL,
      name_ar       text,
      -- What the meal costs. Not derived from the components — the whole point
      -- is that it is less than their sum.
      price_minor   bigint    NOT NULL,
      tax_group_id  bigint    REFERENCES pos_tax_groups(id) ON DELETE SET NULL,
      sku           text,
      is_available  boolean   NOT NULL DEFAULT true,
      sort_order    integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_combos_price_sane CHECK (price_minor >= 0),
      CONSTRAINT pos_combos_sku_unique UNIQUE (restaurant_id, sku)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_combos_category_idx
      ON pos_combos (category_id)
    ''',

    // "Choose a sandwich", "choose a drink". A group with one option and a
    // minimum of one is a fixed component nobody is asked about.
    '''
    CREATE TABLE IF NOT EXISTS pos_combo_groups (
      id         bigserial PRIMARY KEY,
      combo_id   bigint    NOT NULL REFERENCES pos_combos(id) ON DELETE CASCADE,
      name_en    text      NOT NULL,
      name_ar    text,
      min_select integer   NOT NULL DEFAULT 1,
      max_select integer   NOT NULL DEFAULT 1,
      sort_order integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_combo_groups_selection_sane
        CHECK (min_select >= 0 AND max_select >= 1 AND min_select <= max_select)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_combo_groups_combo_idx
      ON pos_combo_groups (combo_id)
    ''',

    // Each option is a real menu item. `price_delta_minor` is the upgrade —
    // large chips instead of regular, +5.00 — and is usually zero.
    '''
    CREATE TABLE IF NOT EXISTS pos_combo_options (
      id                bigserial PRIMARY KEY,
      combo_group_id    bigint    NOT NULL REFERENCES pos_combo_groups(id) ON DELETE CASCADE,
      -- RESTRICT, not CASCADE: deleting a product must not silently empty a
      -- combo group and leave a meal nobody can complete.
      product_id        bigint    NOT NULL REFERENCES pos_products(id) ON DELETE RESTRICT,
      price_delta_minor bigint    NOT NULL DEFAULT 0,
      sort_order        integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_combo_options_once UNIQUE (combo_group_id, product_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_combo_options_group_idx
      ON pos_combo_options (combo_group_id)
    ''',

    // What a combo line was actually made of.
    //
    // The order line carries the combo's name and the combo's price; this
    // carries the items, so the kitchen knows what to make and a receipt can
    // list them under it. Snapshotted names, for the same reason a line's is.
    '''
    CREATE TABLE IF NOT EXISTS pos_order_line_items (
      id            bigserial PRIMARY KEY,
      order_line_id bigint    NOT NULL REFERENCES pos_order_lines(id) ON DELETE CASCADE,
      menu_item_id  bigint,
      name_snapshot text      NOT NULL,
      quantity      integer   NOT NULL DEFAULT 1,
      sort_order    integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_order_line_items_quantity_positive CHECK (quantity > 0)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_order_line_items_line_idx
      ON pos_order_line_items (order_line_id)
    ''',

    // A combo line names its combo. Nullable, because every line written until
    // now is not one.
    '''
    ALTER TABLE pos_order_lines ADD COLUMN IF NOT EXISTS combo_id bigint
      REFERENCES pos_combos(id) ON DELETE SET NULL
    ''',
  ]),
  PosMigration(19, 'who the receipt says sold the food', [
    // One row per branch. Not per restaurant: ETA's seller block carries a
    // branch code and a branch address, and a restaurant group filing one
    // address for four branches is filing three wrong ones.
    //
    // Every text column is NOT NULL DEFAULT '' rather than nullable. A profile
    // is filled in over several sittings — somebody types the name today and
    // finds the activity code next week — so "not yet entered" is the normal
    // state of half these columns, and a NULL that means the same thing as ''
    // only buys two ways to spell it and a coalesce at every read.
    '''
    CREATE TABLE IF NOT EXISTS pos_receipt_profiles (
      id                  bigserial   PRIMARY KEY,
      restaurant_id       bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id           bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      trade_name          text        NOT NULL DEFAULT '',
      -- ETA's `rin`. Nine digits, but unconstrained here: the shape is checked
      -- in Dart where the message can name the box, and a CHECK would also
      -- forbid saving a half-typed profile, which is the normal way one is
      -- entered.
      registration_number text        NOT NULL DEFAULT '',
      activity_code       text        NOT NULL DEFAULT '',
      -- Deliberately not pos_branches.code: that one is the invoice prefix and
      -- the restaurant chooses it. This one the tax authority chose.
      branch_code         text        NOT NULL DEFAULT '',
      country             text        NOT NULL DEFAULT 'EG',
      governate           text        NOT NULL DEFAULT '',
      region_city         text        NOT NULL DEFAULT '',
      street              text        NOT NULL DEFAULT '',
      building_number     text        NOT NULL DEFAULT '',
      postal_code         text        NOT NULL DEFAULT '',
      floor               text        NOT NULL DEFAULT '',
      room                text        NOT NULL DEFAULT '',
      landmark            text        NOT NULL DEFAULT '',
      additional_info     text        NOT NULL DEFAULT '',
      phone               text        NOT NULL DEFAULT '',
      header_note         text        NOT NULL DEFAULT '',
      footer_note         text        NOT NULL DEFAULT '',
      -- Two managers, an office and a counter. Checked on write.
      revision            integer     NOT NULL DEFAULT 0,
      updated_at          timestamptz NOT NULL DEFAULT now(),
      updated_by          bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_receipt_profiles_branch_unique UNIQUE (branch_id)
    )
    ''',
  ]),
  PosMigration(20, 'the e-receipt queue Egypt requires', [
    // A second destination beside the platform outbox, not a reuse of it.
    //
    // They look alike and are not: the outbox carries whatever the platform
    // wants in whatever order, and a failed row can be retried forever. This
    // one carries documents in a **chain** — each receipt names the uuid of the
    // one before it from the same device — and has a legal deadline attached.
    // Folding them together would mean one drain deciding retry policy for
    // both, and the wrong answer for this one is a receipt filed late.
    '''
    CREATE TABLE IF NOT EXISTS pos_eta_receipts (
      id              bigserial   PRIMARY KEY,
      restaurant_id   bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id       bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      -- The sale this documents. Not a foreign key onto a refund: a refund is
      -- its own receipt with its own row and its own uuid.
      order_id        bigint      NOT NULL REFERENCES pos_orders(id) ON DELETE RESTRICT,
      refund_id       bigint      REFERENCES pos_refunds(id) ON DELETE RESTRICT,
      -- Which till issued it. The chain is per device, so this is not
      -- decoration: two tills in one branch have two independent chains.
      device_serial   text        NOT NULL,
      -- SHA-256 of the canonical document, 64 lowercase hex. Computed on this
      -- machine before anything is sent, which is what makes a resubmission
      -- recognisable as the same document rather than as a second one.
      uuid            text        NOT NULL,
      previous_uuid   text        NOT NULL DEFAULT '',
      receipt_number  text        NOT NULL,
      receipt_type    text        NOT NULL,
      -- The document exactly as it will be sent, and the canonical text it was
      -- hashed from. Both stored: a rejection two days later is investigated
      -- against what was actually submitted, not against what rebuilding it
      -- today would produce from a menu that has since changed.
      document        jsonb       NOT NULL,
      canonical       text        NOT NULL,
      signature       text,
      issued_at       timestamptz NOT NULL,
      status          text        NOT NULL DEFAULT 'pending',
      attempts        integer     NOT NULL DEFAULT 0,
      last_attempt_at timestamptz,
      -- Set the moment the authority accepts it. The gap between issued_at and
      -- this is the number the 24-hour rule is about.
      submitted_at    timestamptz,
      -- What came back: their submission id, their long id, and the reason if
      -- they refused.
      submission_uuid text,
      long_id         text,
      error_message   text,
      created_at      timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_eta_receipts_status_known CHECK (
        status IN ('pending', 'signed', 'submitted', 'accepted', 'rejected', 'cancelled')
      ),
      -- The uuid is a fingerprint of the document, so a duplicate is the same
      -- document twice and never two sales. Unique per branch rather than
      -- globally: two branches are two taxpayer submissions.
      CONSTRAINT pos_eta_receipts_uuid_unique UNIQUE (branch_id, uuid)
    )
    ''',
    // The drain's query: the oldest thing not yet accepted, per device, in the
    // order it was issued. Partial, because an accepted receipt is history and
    // the queue is only ever read for what is outstanding.
    '''
    CREATE INDEX IF NOT EXISTS pos_eta_receipts_outstanding_idx
      ON pos_eta_receipts (branch_id, device_serial, issued_at)
      WHERE status <> 'accepted'
    ''',
    // "Has this order been filed" — asked when a receipt is reprinted and by
    // the screen that shows what has not cleared.
    '''
    CREATE INDEX IF NOT EXISTS pos_eta_receipts_order_idx
      ON pos_eta_receipts (order_id)
    ''',
    // The chain head, per device. Read before every new receipt is built and
    // written after it — under a row lock, because two threads reading the
    // same head would build two receipts claiming the same predecessor and
    // the authority would reject the second.
    '''
    CREATE TABLE IF NOT EXISTS pos_eta_chains (
      id            bigserial   PRIMARY KEY,
      branch_id     bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      device_serial text        NOT NULL,
      last_uuid     text        NOT NULL DEFAULT '',
      updated_at    timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_eta_chains_device_unique UNIQUE (branch_id, device_serial)
    )
    ''',
  ]),
  PosMigration(21, 'the QR the customer scans', [
    // Not computed here. ETA's integration toolkit generates the QR alongside
    // the seal, and it encodes more than the uuid — so a payload this app
    // invented would be a square that scans to nothing.
    //
    // Nullable, and printed only when present: a till whose toolkit is not yet
    // configured prints a slip without a QR rather than one with a broken one.
    '''
    ALTER TABLE pos_eta_receipts
      ADD COLUMN IF NOT EXISTS qr_payload text
    ''',
  ]),
  PosMigration(22, 'multiple roles, per-person overrides, and ceilings', [
    // §11 — a person may hold more than one role.
    //
    // **This table holds the *additional* roles, not all of them.**
    // `pos_staff.role_id` stays and remains the primary — the role a person
    // calls their job, the one the staff list shows and the one the seed sets.
    //
    // The plan's shape was to backfill every existing `role_id` into here and
    // treat this as the complete set. That was tried and is wrong twice over.
    // It needs both places written on every role change, forever, or the two
    // readers drift; and worse, when somebody's primary role changes, the
    // backfilled row *stays*, silently leaving them holding the role they were
    // moved off. A promotion that quietly kept the old permissions is the exact
    // failure this wave exists to prevent.
    //
    // So there is nothing to keep in sync: the primary lives in one column, the
    // extras live here, and the union is done at resolution. A later migration
    // that retires `role_id` can insert the primaries at that point, when there
    // is one reader rather than two.
    '''
    CREATE TABLE IF NOT EXISTS pos_staff_roles (
      staff_id bigint NOT NULL REFERENCES pos_staff(id) ON DELETE CASCADE,
      -- RESTRICT, not CASCADE: deleting a role somebody holds has to be
      -- refused and explained, not performed quietly. The repository names
      -- who is still on it.
      role_id  bigint NOT NULL REFERENCES pos_roles(id) ON DELETE RESTRICT,
      PRIMARY KEY (staff_id, role_id)
    )
    ''',
    // §105 — one person's exception to their roles.
    //
    // The capability is stored as **text**, not as a foreign key into a
    // `pos_permissions` table, and that is a deliberate departure from the
    // plan's shape. The catalogue lives in Dart, because the code checks
    // against string constants; a table would be a seeded *copy* of it, and a
    // foreign key onto a copy buys integrity against the wrong thing. It would
    // also mean adding a capability needed a Dart change and a seed row, with a
    // till on an older binary holding a row it cannot interpret.
    //
    // `PosCapability.canonical` is what keeps renames safe here, exactly as it
    // does for `pos_roles.capabilities` — the same discipline migrations 5 and
    // 13 already rely on.
    '''
    CREATE TABLE IF NOT EXISTS pos_staff_permission_overrides (
      staff_id   bigint      NOT NULL REFERENCES pos_staff(id) ON DELETE CASCADE,
      capability text        NOT NULL,
      effect     text        NOT NULL,
      granted_by bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      granted_at timestamptz NOT NULL DEFAULT now(),
      -- Why. An override with no reason is a permission somebody will find in
      -- six months with nobody able to say who asked for it.
      note       text,
      PRIMARY KEY (staff_id, capability),
      CONSTRAINT pos_staff_overrides_effect_known
        CHECK (effect IN ('ALLOW', 'DENY'))
    )
    ''',
    // §16, §18 — numeric ceilings on a role or on one person.
    '''
    CREATE TABLE IF NOT EXISTS pos_permission_limits (
      id            bigserial PRIMARY KEY,
      restaurant_id bigint    NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- 'role' or 'staff'. A polymorphic subject rather than two tables,
      -- because every reader wants both and would otherwise UNION them on
      -- every load.
      subject_type  text      NOT NULL,
      subject_id    bigint    NOT NULL,
      limit_key     text      NOT NULL,
      -- Basis points and minor units, both nullable and both meaningful: a
      -- ceiling can be a share, a cash amount, or one of each. A row with
      -- neither is a limit that limits nothing, which is what the CHECK
      -- refuses — an unlimited subject has no row at all.
      limit_bp      integer,
      limit_minor   bigint,
      updated_at    timestamptz NOT NULL DEFAULT now(),
      updated_by    bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_permission_limits_subject_known
        CHECK (subject_type IN ('role', 'staff')),
      CONSTRAINT pos_permission_limits_says_something
        CHECK (limit_bp IS NOT NULL OR limit_minor IS NOT NULL),
      CONSTRAINT pos_permission_limits_sane
        CHECK ((limit_bp IS NULL OR limit_bp BETWEEN 0 AND 10000)
           AND (limit_minor IS NULL OR limit_minor >= 0)),
      CONSTRAINT pos_permission_limits_unique
        UNIQUE (restaurant_id, subject_type, subject_id, limit_key)
    )
    ''',
    // The resolver's read: every limit for one restaurant, in one query. It
    // resolves per person on sign-in, and a query per subject would be four.
    '''
    CREATE INDEX IF NOT EXISTS pos_permission_limits_subject_idx
      ON pos_permission_limits (restaurant_id, subject_type, subject_id)
    ''',
  ]),
  PosMigration(23, 'payment methods become data (§40)', [
    '''
    CREATE TABLE IF NOT EXISTS pos_tender_types (
      id                 bigserial   PRIMARY KEY,
      restaurant_id      bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- Stable, machine-readable, never shown. A restaurant renaming "Card" to
      -- "بطاقة" must not change what the seed, the tests and the ETA payment
      -- mapping refer to.
      code               text        NOT NULL,
      name_en            text        NOT NULL,
      name_ar            text,
      -- What kind of thing it is, for the code that has to treat classes of
      -- tender differently — ETA files cash and everything-electronic under
      -- different codes, and a wallet is not a card to a reconciliation.
      kind               text        NOT NULL DEFAULT 'other',
      requires_reference boolean     NOT NULL DEFAULT false,
      opens_drawer       boolean     NOT NULL DEFAULT false,
      counts_as_cash     boolean     NOT NULL DEFAULT false,
      refund_allowed     boolean     NOT NULL DEFAULT true,
      is_active          boolean     NOT NULL DEFAULT true,
      sort_order         integer     NOT NULL DEFAULT 0,
      CONSTRAINT pos_tender_types_kind_known CHECK (
        kind IN ('cash', 'card', 'wallet', 'account', 'voucher', 'other')
      ),
      CONSTRAINT pos_tender_types_code_unique UNIQUE (restaurant_id, code)
    )
    ''',

    // **`counts_as_cash` is snapshotted onto the payment, not looked up.**
    //
    // The drawer expectation is a fact about what happened, not about current
    // configuration. A restaurant that decides on Thursday that its wallet
    // tender counts as cash must not change what Tuesday's cash-up said the
    // drawer should have held — and a manager investigating Tuesday's variance
    // needs the number Tuesday was judged against.
    //
    // It also removes the last way this can go wrong across restaurants: the
    // ids in `tender_type_id` were assigned by a hardcoded Dart list, so on a
    // branch server with two restaurants they do not necessarily mean the same
    // thing in both. A row that carries its own answer does not care.
    '''
    ALTER TABLE pos_order_payments
      ADD COLUMN IF NOT EXISTS counts_as_cash boolean NOT NULL DEFAULT false
    ''',
    '''
    ALTER TABLE pos_refund_payments
      ADD COLUMN IF NOT EXISTS counts_as_cash boolean NOT NULL DEFAULT false
    ''',
    // Every row written before this column existed was taken under the
    // hardcoded list, where type 1 was Cash and nothing else was. That is not a
    // guess — it is what `TenderMethod.seeded` said on every build that could
    // have written these rows.
    'UPDATE pos_order_payments SET counts_as_cash = true WHERE tender_type_id = 1',
    'UPDATE pos_refund_payments SET counts_as_cash = true WHERE tender_type_id = 1',

    // The four every restaurant starts with, at the ids the hardcoded list
    // used. `pos_order_payments.tender_type_id` has no foreign key onto this
    // table and deliberately keeps none: a payment is a record of money that
    // moved, and it already snapshots the label and now the cash flag, so it
    // stays readable after somebody retires a tender. Seeding in the same order
    // means a single-restaurant branch server — which is nearly all of them —
    // ends up with the ids its existing rows already name.
    '''
    INSERT INTO pos_tender_types
      (restaurant_id, code, name_en, name_ar, kind, counts_as_cash,
       opens_drawer, requires_reference, sort_order)
    SELECT r.id, v.code, v.name_en, v.name_ar, v.kind, v.counts_as_cash,
           v.opens_drawer, v.requires_reference, v.sort_order
      FROM pos_restaurants r
      CROSS JOIN (VALUES
        ('cash',    'Cash',            'نقدي',    'cash',    true,  true,  false, 1),
        ('card',    'Card',            'بطاقة',   'card',    false, false, true,  2),
        ('wallet',  'Wallet · InstaPay','محفظة',  'wallet',  false, false, true,  3),
        ('account', 'On account',      'على الحساب','account',false, false, false, 4)
      ) AS v(code, name_en, name_ar, kind, counts_as_cash, opens_drawer,
             requires_reference, sort_order)
    ON CONFLICT (restaurant_id, code) DO NOTHING
    ''',
  ]),
  PosMigration(24, 'service charges become data (§38)', [
    '''
    CREATE TABLE IF NOT EXISTS pos_service_charges (
      id            bigserial   PRIMARY KEY,
      restaurant_id bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      name_en       text        NOT NULL,
      name_ar       text,
      -- A rate **or** a fixed amount, never both, never neither. "12% or 20
      -- EGP, whichever" is a question the model would be asking and nobody has
      -- answered, and a bill that took both is a bill nobody can check.
      rate_bp       integer,
      fixed_minor   bigint,
      -- Which order types it applies to. Empty means every one: a restaurant
      -- that has not thought about it gets a charge that applies, and a charge
      -- that silently applied to nothing would be one somebody configured and
      -- never saw.
      order_types   text[]      NOT NULL DEFAULT '{}',
      -- Service is taxable in Egypt. A delivery fee collected on behalf of an
      -- aggregator may not be, and a non-taxable charge stays out of the VAT
      -- base entirely rather than being taxed at zero — those are different
      -- statements on a filing.
      is_taxable    boolean     NOT NULL DEFAULT true,
      is_automatic  boolean     NOT NULL DEFAULT true,
      is_optional   boolean     NOT NULL DEFAULT false,
      is_active     boolean     NOT NULL DEFAULT true,
      sort_order    integer     NOT NULL DEFAULT 0,
      updated_at    timestamptz NOT NULL DEFAULT now(),
      updated_by    bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_service_charges_one_or_the_other CHECK (
        (rate_bp IS NULL) <> (fixed_minor IS NULL)
      ),
      CONSTRAINT pos_service_charges_sane CHECK (
        (rate_bp IS NULL OR rate_bp BETWEEN 0 AND 10000)
        AND (fixed_minor IS NULL OR fixed_minor >= 0)
      )
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_service_charges_restaurant_idx
      ON pos_service_charges (restaurant_id, sort_order)
    ''',
    // **Not seeded.** An empty table means "charge what `pos_money_config`
    // says", which is exactly what every existing restaurant is being charged
    // — see `TaxConfig.serviceFor`. Seeding a row from that config would look
    // harmless and would not be: the two would then drift, and a restaurant
    // editing the old screen would wonder why the bill did not change.
    //
    // The first row a restaurant writes is the moment it takes over, and the
    // Money pane says so.
  ]),
  PosMigration(25, 'order types carry their own rules (§31)', [
    '''
    CREATE TABLE IF NOT EXISTS pos_order_types (
      id                bigserial   PRIMARY KEY,
      restaurant_id     bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- Matches `pos_orders.order_type` and `OrderType.wire`. The code is the
      -- identity; the name is the restaurant's to change.
      code              text        NOT NULL,
      name_en           text        NOT NULL,
      name_ar           text,
      is_active         boolean     NOT NULL DEFAULT true,
      -- The three rules that were hardcoded as `type == OrderType.dineIn`.
      -- That comparison appears in the router, the cart panel and the ticket
      -- engine, and in every one of them what it actually means is "does this
      -- kind of order have a table".
      requires_table    boolean     NOT NULL DEFAULT false,
      requires_customer boolean     NOT NULL DEFAULT false,
      requires_address  boolean     NOT NULL DEFAULT false,
      sort_order        integer     NOT NULL DEFAULT 0,
      updated_at        timestamptz NOT NULL DEFAULT now(),
      updated_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_order_types_code_unique UNIQUE (restaurant_id, code)
    )
    ''',

    // **Two columns from the plan are deliberately absent: `service_charge_id`
    // and `price_list_id`.**
    //
    // Both relationships already exist, pointing the other way.
    // `pos_service_charges.order_types` says which order types a charge
    // applies to (§38), and `pos_product_prices.order_type` keys a price by
    // channel (migration 17). Adding the reverse pointers would model each
    // relationship twice, in opposite directions, with nothing keeping the two
    // in step — and the first time they disagreed, a bill would be wrong and
    // neither row would be obviously at fault.
    //
    // `receipt_template_id` is absent for a duller reason: receipt templates do
    // not exist yet.

    // The four the product ships with, for every restaurant that exists now.
    // A restaurant created later is seeded by `LocalBootstrap.seedOrderTypes`
    // — the same split, and the same reason, as the payment methods in
    // migration 23.
    '''
    INSERT INTO pos_order_types
      (restaurant_id, code, name_en, name_ar, requires_table,
       requires_customer, requires_address, sort_order)
    SELECT r.id, v.code, v.name_en, v.name_ar, v.tbl, v.cust, v.addr, v.sort
      FROM pos_restaurants r
      CROSS JOIN (VALUES
        ('dine_in',    'Dine in',    'صالة',   true,  false, false, 1),
        ('takeaway',   'Takeaway',   'تيك أواي', false, false, false, 2),
        ('delivery',   'Delivery',   'دليفري',  false, true,  true,  3),
        ('drive_thru', 'Drive-thru', 'سيارة',  false, false, false, 4)
      ) AS v(code, name_en, name_ar, tbl, cust, addr, sort)
    ON CONFLICT (restaurant_id, code) DO NOTHING
    ''',
  ]),
  PosMigration(26, 'tax-inclusive pricing, and tax by category (§37)', [
    // **Not `pos_taxes`.** The plan sketched a new table; `pos_tax_groups`
    // (migration 16) already is one — named rates, per-product assignment, ETA
    // codes, a default. A second would be a third tax model beside it and
    // `pos_money_config`, with nothing keeping the three in step.
    //
    // What §37 actually adds over what exists is two things, and this is them.

    // One. Whether menu prices already contain the tax.
    //
    // On the restaurant, not on each tax group. A restaurant is one or the
    // other: Egypt prices exclusive, much of the Gulf and the UK inclusive.
    // Per-tax inclusivity would let somebody say "food is inclusive, the levy
    // is not", which is a receipt no customer can check.
    '''
    ALTER TABLE pos_restaurants
      ADD COLUMN IF NOT EXISTS tax_mode text NOT NULL DEFAULT 'exclusive'
    ''',
    '''
    ALTER TABLE pos_restaurants
      DROP CONSTRAINT IF EXISTS pos_restaurants_tax_mode_known
    ''',
    '''
    ALTER TABLE pos_restaurants
      ADD CONSTRAINT pos_restaurants_tax_mode_known
      CHECK (tax_mode IN ('exclusive', 'inclusive'))
    ''',

    // Two. A tax group on the category, which a product falls back to.
    //
    // This is the useful half of the plan's `pos_tax_targets`. The other half
    // — targeting an order type — is left out: `pos_product_prices.order_type`
    // already varies a price by channel, and a restaurant that needs delivery
    // taxed differently is describing a different price rather than a
    // different rate. Adding it would be a second way to say the same thing.
    '''
    ALTER TABLE pos_categories
      ADD COLUMN IF NOT EXISTS tax_group_id bigint
        REFERENCES pos_tax_groups(id) ON DELETE SET NULL
    ''',
  ]),
  // ── Purchasing ─────────────────────────────────────────────────────────────
  //
  // The head of a chain the product has never had: purchases feed a cost
  // price, a cost price feeds inventory valuation, valuation feeds COGS, COGS
  // feeds profit. Every step above is a number somebody types until this
  // exists — see `16-back-office-scope.md` §3.
  PosMigration(27, 'suppliers — who the restaurant buys from', [
    '''
    CREATE TABLE IF NOT EXISTS pos_suppliers (
      id                bigserial   PRIMARY KEY,
      restaurant_id     bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      name_en           text        NOT NULL,
      name_ar           text,
      -- The restaurant's own reference — an account number with the supplier,
      -- or whatever the bookkeeper already writes on the invoices. Blank for
      -- most of them, so it is defaulted rather than required, and unique only
      -- among the ones that have set it (see the partial index below).
      code              text        NOT NULL DEFAULT '',
      contact_name      text,
      phone             text,
      email             text,
      address           text,
      -- Off the supplier's invoice. A purchase invoice is the *input* side of
      -- the same VAT the receipt reports, and a return claiming input tax has
      -- to say whose.
      tax_number        text,
      -- Days after an invoice before payment is due. Zero is cash on delivery,
      -- which is most of them.
      payment_term_days integer     NOT NULL DEFAULT 0,
      notes             text,
      is_active         boolean     NOT NULL DEFAULT true,
      created_at        timestamptz NOT NULL DEFAULT now(),
      updated_at        timestamptz NOT NULL DEFAULT now(),
      updated_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_suppliers_terms_sane CHECK (payment_term_days >= 0)
    )
    ''',
    // Unique among suppliers that HAVE a code. A plain UNIQUE would let one
    // restaurant have a single supplier with no code, because '' would collide
    // with itself — and blank is the normal case.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_suppliers_code_unique
      ON pos_suppliers (restaurant_id, code) WHERE code <> ''
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_suppliers_active_idx
      ON pos_suppliers (restaurant_id, is_active, name_en)
    ''',

    // **There is deliberately no balance column.** What a supplier is owed is
    // invoices minus payments, and a stored total drifts the first time
    // somebody voids an invoice inside a transaction that fails halfway. It is
    // derived where it is shown, which costs one join and buys a number that
    // cannot disagree with the rows underneath it — the same reasoning that
    // keeps `pos_orders.refunded_minor` under a trigger rather than under the
    // till's hand.

    // The owner role holds the new capability, as migrations 13 and 15 did for
    // theirs. Adding a key to `PosCapability.all` does not add it to a role
    // that already exists, and an owner who could not reach the screen that
    // grants permissions would have no way to grant themselves the one they
    // are missing.
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['purchase.manage']::text[]))
     WHERE code = 'owner'
       AND NOT ('purchase.manage' = ANY(capabilities))
    ''',
    // And the manager role, which the seed gives everything a manager does.
    // Not the supervisor or the cashier: buying is not a shift-floor act, and
    // a till credential that could add a supplier could add one it then pays.
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['purchase.manage']::text[]))
     WHERE code = 'manager'
       AND NOT ('purchase.manage' = ANY(capabilities))
    ''',
  ]),
  PosMigration(28, 'purchase orders — what was asked for', [
    '''
    CREATE TABLE IF NOT EXISTS pos_purchase_orders (
      id             bigserial   PRIMARY KEY,
      restaurant_id  bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      -- Where the goods go. A restaurant group orders per branch, and stock
      -- that arrived at Downtown is not stock Maadi can sell.
      branch_id      bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE RESTRICT,
      -- RESTRICT, not CASCADE: deleting a supplier somebody has ordered from
      -- has to be refused and explained. The repository retires them instead.
      supplier_id    bigint      NOT NULL REFERENCES pos_suppliers(id) ON DELETE RESTRICT,
      -- Snapshotted beside the id, like a payment's label: a purchase history
      -- has to still say who supplied something after a rename.
      supplier_name  text        NOT NULL,
      reference      text        NOT NULL,
      status         text        NOT NULL DEFAULT 'draft',
      currency       text        NOT NULL DEFAULT 'EGP',
      exponent       smallint    NOT NULL DEFAULT 2,
      -- Fixed when it is sent, and checked against the supplier's invoice.
      -- Recomputing them from today's lines would let a cost change after the
      -- fact alter what was agreed.
      subtotal_minor bigint      NOT NULL DEFAULT 0,
      tax_minor      bigint      NOT NULL DEFAULT 0,
      total_minor    bigint      NOT NULL DEFAULT 0,
      -- Null while it is a draft, which is what makes "sent" a fact about the
      -- order rather than a flag somebody set.
      ordered_at     timestamptz,
      expected_at    timestamptz,
      notes          text,
      created_at     timestamptz NOT NULL DEFAULT now(),
      created_by     bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      updated_at     timestamptz NOT NULL DEFAULT now(),
      updated_by     bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_purchase_orders_status_known CHECK (
        status IN ('draft', 'sent', 'partially_received', 'received',
                   'cancelled')
      ),
      CONSTRAINT pos_purchase_orders_sent_has_a_date CHECK (
        status = 'draft' OR status = 'cancelled' OR ordered_at IS NOT NULL
      ),
      CONSTRAINT pos_purchase_orders_reference_unique
        UNIQUE (restaurant_id, reference)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_purchase_orders_open_idx
      ON pos_purchase_orders (restaurant_id, branch_id, status)
      WHERE status IN ('sent', 'partially_received')
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_purchase_orders_supplier_idx
      ON pos_purchase_orders (supplier_id, ordered_at DESC)
    ''',

    '''
    CREATE TABLE IF NOT EXISTS pos_purchase_order_lines (
      id                bigserial PRIMARY KEY,
      purchase_order_id bigint    NOT NULL REFERENCES pos_purchase_orders(id) ON DELETE CASCADE,
      -- The menu item this stocks, when it is one. Null for the things a
      -- restaurant buys and does not sell — cleaning supplies, packaging, gas
      -- — which is most of a purchase order by line count. SET NULL rather
      -- than RESTRICT: archiving a product must not lock last year's orders.
      product_id        bigint    REFERENCES pos_products(id) ON DELETE SET NULL,
      -- Snapshotted, like the supplier name and for the same reason.
      description       text      NOT NULL,
      sku               text,
      -- **Thousandths, not a decimal and never a float.** A restaurant buys
      -- 12.5 kg of chicken; `numeric` would be honest but every read would
      -- arrive as a Dart `double` and sit directly upstream of every cost
      -- price and margin. See `core/money/quantity.dart`.
      ordered_milli     bigint    NOT NULL,
      received_milli    bigint    NOT NULL DEFAULT 0,
      unit              text      NOT NULL DEFAULT 'ea',
      -- Per unit, before tax.
      unit_cost_minor   bigint    NOT NULL,
      -- Snapshotted: input VAT is reclaimable and the return needs the rate
      -- that was charged, not today's.
      tax_rate_bp       integer   NOT NULL DEFAULT 0,
      sort_order        integer   NOT NULL DEFAULT 0,
      CONSTRAINT pos_purchase_order_lines_ordered_positive
        CHECK (ordered_milli > 0),
      CONSTRAINT pos_purchase_order_lines_received_sane
        CHECK (received_milli >= 0),
      CONSTRAINT pos_purchase_order_lines_cost_sane
        CHECK (unit_cost_minor >= 0),
      CONSTRAINT pos_purchase_order_lines_tax_sane
        CHECK (tax_rate_bp BETWEEN 0 AND 10000)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_purchase_order_lines_order_idx
      ON pos_purchase_order_lines (purchase_order_id, sort_order)
    ''',
    // "What is on order for this product" — the question stock control asks
    // before it reorders, and the reason `product_id` is indexed separately.
    '''
    CREATE INDEX IF NOT EXISTS pos_purchase_order_lines_product_idx
      ON pos_purchase_order_lines (product_id)
      WHERE product_id IS NOT NULL
    ''',

    // The reference sequence, per restaurant per year — the same shape
    // `pos_invoice_sequences` uses for sales, and deliberately a second table
    // rather than a shared one: a purchase order and a receipt are numbered
    // for different audiences, and one sequence serving both would make each
    // one's numbering depend on the other's volume.
    '''
    CREATE TABLE IF NOT EXISTS pos_purchase_sequences (
      restaurant_id bigint  NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      period        text    NOT NULL,
      next_number   bigint  NOT NULL DEFAULT 1,
      PRIMARY KEY (restaurant_id, period)
    )
    ''',
  ]),
  PosMigration(29, 'receiving stock, and what it cost (moving average)', [
    // The ledger. Append-only, like the audit events: a movement is a claim
    // about what physically happened, and a row somebody can edit afterwards
    // is a stock figure nobody can defend.
    '''
    CREATE TABLE IF NOT EXISTS pos_stock_movements (
      id                bigserial   PRIMARY KEY,
      restaurant_id     bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id         bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE RESTRICT,
      product_id        bigint      NOT NULL REFERENCES pos_products(id) ON DELETE RESTRICT,
      kind              text        NOT NULL,
      -- Positive in, negative out. One signed column rather than two, because
      -- every reader wants the net and a pair would make each of them decide
      -- the sign themselves.
      quantity_milli    bigint      NOT NULL,
      unit              text        NOT NULL DEFAULT 'ea',
      -- What this movement was priced at: the delivery cost on a receipt, the
      -- carrying average on an issue.
      unit_cost_minor   bigint      NOT NULL DEFAULT 0,
      -- **The resulting position, recorded on the movement itself.**
      -- A moving average is a fold, not a sum: it cannot be recomputed from a
      -- filter the way a supplier balance can, only by replaying every
      -- movement in order. Storing the answer beside the input is what makes
      -- last March's cost auditable without replaying three years.
      balance_milli     bigint      NOT NULL,
      average_cost_minor bigint     NOT NULL,
      purchase_order_id bigint      REFERENCES pos_purchase_orders(id) ON DELETE SET NULL,
      order_id          bigint      REFERENCES pos_orders(id) ON DELETE SET NULL,
      note              text,
      occurred_at       timestamptz NOT NULL DEFAULT now(),
      created_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_stock_movements_kind_known CHECK (
        kind IN ('receipt', 'sale', 'waste', 'adjustment', 'opening',
                 'transfer_in', 'transfer_out')
      ),
      CONSTRAINT pos_stock_movements_not_nothing CHECK (quantity_milli <> 0),
      CONSTRAINT pos_stock_movements_cost_sane CHECK (unit_cost_minor >= 0)
    )
    ''',
    // The ledger is read two ways: everything for one product in order (to
    // replay or to show a history), and everything in a window (to value the
    // stock at a date).
    '''
    CREATE INDEX IF NOT EXISTS pos_stock_movements_product_idx
      ON pos_stock_movements (product_id, occurred_at, id)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_stock_movements_branch_idx
      ON pos_stock_movements (restaurant_id, branch_id, occurred_at)
    ''',

    // The current position, per product per branch.
    //
    // **A cache, and unlike the supplier balance it is a justified one.** A
    // supplier balance is a sum — order-independent, so deriving it costs one
    // aggregate and can never disagree. A moving average is a fold: it depends
    // on the order arrivals happened in, so deriving it means replaying the
    // whole ledger, and doing that on every screen that shows a cost would
    // make the till slower every month it ran.
    //
    // It is written in the same transaction as the movement that changes it,
    // and every movement records the resulting position, so a drift is
    // detectable by replay rather than merely suspected.
    '''
    CREATE TABLE IF NOT EXISTS pos_stock_levels (
      restaurant_id      bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id          bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      product_id         bigint      NOT NULL REFERENCES pos_products(id) ON DELETE CASCADE,
      -- Signed. A restaurant that sells something the system never saw arrive
      -- is telling the truth about the sale and the wrong thing about the
      -- stock; clamping at zero would hide the second and fix neither.
      quantity_milli     bigint      NOT NULL DEFAULT 0,
      unit               text        NOT NULL DEFAULT 'ea',
      average_cost_minor bigint      NOT NULL DEFAULT 0,
      updated_at         timestamptz NOT NULL DEFAULT now(),
      PRIMARY KEY (branch_id, product_id),
      CONSTRAINT pos_stock_levels_cost_sane CHECK (average_cost_minor >= 0)
    )
    ''',

    // How a product is bought, so a receipt knows what a unit means. Null for
    // everything until somebody says otherwise, and read as `ea`.
    '''
    ALTER TABLE pos_products
      ADD COLUMN IF NOT EXISTS stock_unit text
    ''',
    // Whether this product is stocked at all. Most of a menu is not: a
    // restaurant tracks chicken and gas, not every assembled dish, and
    // pretending otherwise would fill the ledger with movements nobody counts.
    '''
    ALTER TABLE pos_products
      ADD COLUMN IF NOT EXISTS is_stocked boolean NOT NULL DEFAULT false
    ''',
  ]),
  PosMigration(30, 'supplier invoices and payments — what is owed, and paid', [
    // The debt. A purchase order is a request and a goods receipt is a fact
    // about the store room; neither is money owed. This is.
    //
    // **No subtotal column and no balance column.** The subtotal is the total
    // less the tax and what is outstanding is the total less the payments —
    // both are one subtraction from rows that are already here, and a stored
    // copy of either is a number that goes wrong the first time a payment is
    // voided inside a transaction that fails halfway.
    '''
    CREATE TABLE IF NOT EXISTS pos_supplier_invoices (
      id                bigserial   PRIMARY KEY,
      restaurant_id     bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id         bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE RESTRICT,
      -- RESTRICT: deleting somebody the restaurant owes money to has to be
      -- refused and explained. The repository retires them instead.
      supplier_id       bigint      NOT NULL REFERENCES pos_suppliers(id) ON DELETE RESTRICT,
      supplier_name     text        NOT NULL,
      -- The order it bills, when there is one. Null for what arrives without
      -- one — a repair, a delivery charge, the gas bottle somebody collected.
      -- SET NULL rather than RESTRICT so archiving old purchasing cannot lock
      -- the ledger, with the reference snapshotted beside it.
      purchase_order_id bigint      REFERENCES pos_purchase_orders(id) ON DELETE SET NULL,
      purchase_order_reference text,
      -- **The supplier's number, off their paper.** The only string the two
      -- businesses have in common, so it is what a phone call is conducted in.
      number            text        NOT NULL,
      currency          text        NOT NULL DEFAULT 'EGP',
      exponent          smallint    NOT NULL DEFAULT 2,
      total_minor       bigint      NOT NULL,
      tax_minor         bigint      NOT NULL DEFAULT 0,
      -- Off the paper, not `now()`. An invoice dated the 3rd and typed on the
      -- 20th is due on the supplier's terms from the 3rd; defaulting this would
      -- quietly hand the restaurant three weeks the supplier has not agreed to.
      issued_at         timestamptz NOT NULL,
      -- Stored rather than derived from the supplier's terms, because those can
      -- change and this invoice's due date must not move when they do.
      due_at            timestamptz NOT NULL,
      note              text,
      -- Cancelled, never deleted: the supplier's numbering is the evidence and
      -- a gap in it is a question nobody can answer next year.
      voided_at         timestamptz,
      voided_by         bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      -- **A reference, not free text.** `pos_orders` voids the same way, and
      -- the reason is that a restaurant which cannot count how many invoices it
      -- cancelled for "entered twice" cannot find the process that keeps
      -- producing them. RESTRICT: a reason somebody has used is retired, not
      -- deleted from under the rows that cite it.
      void_reason_id    bigint      REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
      void_note         text,
      created_at        timestamptz NOT NULL DEFAULT now(),
      created_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      updated_at        timestamptz NOT NULL DEFAULT now(),
      updated_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_supplier_invoices_total_positive CHECK (total_minor > 0),
      CONSTRAINT pos_supplier_invoices_tax_within_total
        CHECK (tax_minor >= 0 AND tax_minor <= total_minor),
      CONSTRAINT pos_supplier_invoices_due_after_issue CHECK (due_at >= issued_at),
      -- A void has a reason or it is not a void. Two nullable columns that must
      -- agree are two columns that will not, unless the database says so.
      CONSTRAINT pos_supplier_invoices_void_has_a_reason
        CHECK ((voided_at IS NULL) = (void_reason_id IS NULL)),
      CONSTRAINT pos_supplier_invoices_number_not_blank
        CHECK (length(btrim(number)) > 0)
    )
    ''',
    // **Entering the same invoice twice is the commonest error in purchase
    // bookkeeping**, and unlike most errors it is one a database can simply
    // refuse. Partial, so that a genuine re-entry after a void is still
    // possible — which is the reason the void exists.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_supplier_invoices_number_unique
      ON pos_supplier_invoices (restaurant_id, supplier_id, lower(btrim(number)))
      WHERE voided_at IS NULL
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_invoices_supplier_idx
      ON pos_supplier_invoices (supplier_id, issued_at DESC)
    ''',
    // "What is overdue" — the one question this table exists to answer quickly.
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_invoices_due_idx
      ON pos_supplier_invoices (restaurant_id, branch_id, due_at)
      WHERE voided_at IS NULL
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_invoices_order_idx
      ON pos_supplier_invoices (purchase_order_id)
      WHERE purchase_order_id IS NOT NULL
    ''',

    // What settles it.
    '''
    CREATE TABLE IF NOT EXISTS pos_supplier_payments (
      id               bigserial   PRIMARY KEY,
      restaurant_id    bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id        bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE RESTRICT,
      supplier_id      bigint      NOT NULL REFERENCES pos_suppliers(id) ON DELETE RESTRICT,
      supplier_name    text        NOT NULL,
      -- Null means paid **on account**: a restaurant hands the dairy man 2,000
      -- on Friday against a running tab. RESTRICT, because deleting an invoice
      -- money is allocated to would leave the money pointing at nothing.
      invoice_id       bigint      REFERENCES pos_supplier_invoices(id) ON DELETE RESTRICT,
      method           text        NOT NULL,
      amount_minor     bigint      NOT NULL,
      currency         text        NOT NULL DEFAULT 'EGP',
      exponent         smallint    NOT NULL DEFAULT 2,
      -- The cheque number, the transfer reference — what a bank would need.
      reference        text,
      paid_at          timestamptz NOT NULL DEFAULT now(),
      note             text,
      -- The drawer movement this money left through, when it left a till. Null
      -- for everything the back office records, which is currently all of it: a
      -- cash movement needs an open shift and a terminal and the office has
      -- neither. Here now so that the day the till offers "pay a supplier" as a
      -- pay-out reason, the two records can be tied together rather than the
      -- same money being counted twice.
      cash_movement_id bigint      REFERENCES pos_cash_movements(id) ON DELETE SET NULL,
      voided_at        timestamptz,
      voided_by        bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      void_reason_id   bigint      REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
      void_note        text,
      created_at       timestamptz NOT NULL DEFAULT now(),
      created_by       bigint      REFERENCES pos_staff(id) ON DELETE SET NULL,
      CONSTRAINT pos_supplier_payments_amount_positive CHECK (amount_minor > 0),
      CONSTRAINT pos_supplier_payments_method_known CHECK (method IN (
        'cash', 'bank_transfer', 'cheque', 'card', 'other')),
      CONSTRAINT pos_supplier_payments_void_has_a_reason
        CHECK ((voided_at IS NULL) = (void_reason_id IS NULL))
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_payments_supplier_idx
      ON pos_supplier_payments (supplier_id, paid_at DESC)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_payments_invoice_idx
      ON pos_supplier_payments (invoice_id)
      WHERE invoice_id IS NOT NULL
    ''',
    // Cheque numbers are how a payment is found again, so they are searched for.
    '''
    CREATE INDEX IF NOT EXISTS pos_supplier_payments_reference_idx
      ON pos_supplier_payments (restaurant_id, reference)
      WHERE reference IS NOT NULL
    ''',

    // ── The two invariants that cannot be a CHECK ────────────────────────
    //
    // Both are cross-row, so both are triggers — the same shape migration 12
    // used for refunds, and for the same reason: a rule enforced only in Dart
    // is a rule that holds until somebody writes the second writer.
    '''
    CREATE OR REPLACE FUNCTION pos_supplier_payment_allocation()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    DECLARE
      bill      pos_supplier_invoices%ROWTYPE;
      allocated bigint;
    BEGIN
      IF NEW.invoice_id IS NULL THEN
        RETURN NEW;   -- on account: nothing to over-allocate.
      END IF;

      -- FOR UPDATE, so two bookkeepers paying the same invoice at once queue
      -- rather than both reading the same stale total and both being allowed.
      SELECT * INTO bill FROM pos_supplier_invoices
        WHERE id = NEW.invoice_id FOR UPDATE;

      IF bill.supplier_id <> NEW.supplier_id THEN
        RAISE EXCEPTION
          'payment is to supplier % but invoice % is from supplier %',
          NEW.supplier_id, bill.id, bill.supplier_id;
      END IF;

      IF bill.restaurant_id <> NEW.restaurant_id THEN
        RAISE EXCEPTION 'a payment and the invoice it settles belong to one restaurant';
      END IF;

      IF bill.voided_at IS NOT NULL THEN
        RAISE EXCEPTION 'invoice % was voided, so there is nothing to pay', bill.id;
      END IF;

      -- Voided payments are excluded, which is what makes a mistyped payment
      -- correctable: void it and the room it took comes back.
      SELECT COALESCE(SUM(amount_minor), 0) INTO allocated
        FROM pos_supplier_payments
       WHERE invoice_id = NEW.invoice_id
         AND voided_at IS NULL
         AND id <> COALESCE(NEW.id, 0);

      IF allocated + NEW.amount_minor > bill.total_minor THEN
        RAISE EXCEPTION
          'invoice % is for %, % is already paid against it, and % more would overpay it — money with nowhere to go belongs on account, not on a bill',
          bill.id, bill.total_minor, allocated, NEW.amount_minor;
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_supplier_payments_allocate ON pos_supplier_payments',
    '''
    CREATE TRIGGER pos_supplier_payments_allocate
      BEFORE INSERT OR UPDATE ON pos_supplier_payments
      FOR EACH ROW EXECUTE FUNCTION pos_supplier_payment_allocation()
    ''',

    // Voiding an invoice money is allocated to would leave payments pointing at
    // a bill that is no longer a bill, and a supplier balance that says the
    // restaurant is in credit when it is not.
    '''
    CREATE OR REPLACE FUNCTION pos_supplier_invoice_void_is_clear()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    DECLARE
      allocated bigint;
    BEGIN
      IF NEW.voided_at IS NULL OR OLD.voided_at IS NOT NULL THEN
        RETURN NEW;
      END IF;

      SELECT COALESCE(SUM(amount_minor), 0) INTO allocated
        FROM pos_supplier_payments
       WHERE invoice_id = NEW.id AND voided_at IS NULL;

      IF allocated > 0 THEN
        RAISE EXCEPTION
          'invoice % has % paid against it — void the payments first, or the money is allocated to a bill that no longer exists',
          NEW.id, allocated;
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_supplier_invoices_void_clear ON pos_supplier_invoices',
    '''
    CREATE TRIGGER pos_supplier_invoices_void_clear
      BEFORE UPDATE ON pos_supplier_invoices
      FOR EACH ROW EXECUTE FUNCTION pos_supplier_invoice_void_is_clear()
    ''',
  ]),
  PosMigration(31, 'why an invoice was cancelled, and why a payment was reversed', [
    // Two new scopes. **Not folded into `void`**: a voided sale and a voided
    // purchase invoice are asked about by different people for different
    // reasons, and one list serving both would offer "Customer changed their
    // mind" to a bookkeeper holding a duplicate from a dairy.
    //
    // The CHECK is rewritten rather than added to, because a CHECK cannot be
    // extended in place. Dropped first so this is re-runnable.
    '''
    ALTER TABLE pos_reason_codes
      DROP CONSTRAINT IF EXISTS pos_reason_codes_scope_known
    ''',
    '''
    ALTER TABLE pos_reason_codes
      ADD CONSTRAINT pos_reason_codes_scope_known CHECK (scope IN (
        'void','refund','discount','price_override',
        'pay_in','pay_out','waste','adjustment',
        'invoice_void','payment_void'))
    ''',

    // Seeded like migration 12's, and only where the restaurant has none: a
    // restaurant that has edited its list must not have this build's opinion
    // pushed back over it.
    '''
    INSERT INTO pos_reason_codes (restaurant_id, scope, code, name_en, name_ar, requires_note, sort_order)
    SELECT r.id, v.scope, v.code, v.name_en, v.name_ar, v.requires_note, v.sort_order
      FROM pos_restaurants r
     CROSS JOIN (VALUES
       ('invoice_void', 'entered_twice',  'Entered twice',              'مُدخلة مرتين',        false, 1),
       ('invoice_void', 'wrong_supplier', 'Wrong supplier',             'مورّد خطأ',           false, 2),
       ('invoice_void', 'wrong_amount',   'Wrong amount',               'مبلغ خطأ',            false, 3),
       ('invoice_void', 'credit_note',    'Cancelled by a credit note', 'أُلغيت بإشعار دائن',  false, 4),
       ('invoice_void', 'goods_returned', 'Goods returned',             'مرتجع للمورّد',       false, 5),
       ('invoice_void', 'other',          'Other — note required',      'أخرى — يلزم كتابة ملاحظة', true, 6)
     ) AS v(scope, code, name_en, name_ar, requires_note, sort_order)
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_reason_codes existing
        WHERE existing.restaurant_id = r.id AND existing.scope = 'invoice_void')
    ''',
    '''
    INSERT INTO pos_reason_codes (restaurant_id, scope, code, name_en, name_ar, requires_note, sort_order)
    SELECT r.id, v.scope, v.code, v.name_en, v.name_ar, v.requires_note, v.sort_order
      FROM pos_restaurants r
     CROSS JOIN (VALUES
       ('payment_void', 'wrong_amount',    'Wrong amount',                   'مبلغ خطأ',              false, 1),
       ('payment_void', 'wrong_invoice',   'Paid against the wrong invoice', 'سُدِّدت على فاتورة خطأ', false, 2),
       ('payment_void', 'wrong_supplier',  'Paid the wrong supplier',        'سُدِّدت لمورّد خطأ',     false, 3),
       ('payment_void', 'cheque_bounced',  'Cheque returned',                'شيك مرتجع',             false, 4),
       ('payment_void', 'entered_twice',   'Entered twice',                  'مُدخلة مرتين',          false, 5),
       ('payment_void', 'other',           'Other — note required',          'أخرى — يلزم كتابة ملاحظة', true, 6)
     ) AS v(scope, code, name_en, name_ar, requires_note, sort_order)
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_reason_codes existing
        WHERE existing.restaurant_id = r.id AND existing.scope = 'payment_void')
    ''',
  ]),
  // A ticket with no table can be put down too.
  //
  // Migration 7 keyed this table on (restaurant_id, table_id) with the table
  // NOT NULL, which was the right shape for the only caller there was — leaving
  // a seated ticket for the floor. The consequence found later is that a
  // takeaway or a delivery could not be parked **at all**, so it survived
  // nothing: not a crash, not a restart, not a cashier who has to serve
  // somebody else first. The Park button on the sale screen was wired to send a
  // round, which is how it went unnoticed.
  //
  // A parked ticket therefore now has two possible identities and exactly one
  // of them at a time: its table, or its own client transaction id. Both are
  // unique indexes rather than Dart checks — the floor's one real invariant is
  // that a table holds at most one open ticket, and that has to be true of the
  // rows, not of the code that happens to write them.
  //
  // No trigger here: every rule in this migration is about a single row. The
  // triggers in this file exist for the case this is not — `pos_refunds_apply`
  // has to look at the order it refunds. A unique index and a CHECK say all of
  // this more cheaply, and fail at the statement that broke them.
  //
  // **32, not 25**: this work was branched from a commit whose last migration
  // was 24, and `main` has since shipped 25 to 31. A duplicate version is the
  // one mistake this table cannot survive — `schema_migrations` records the
  // number, not the statements, so the second 25 to reach a real till would be
  // marked applied without ever running.
  PosMigration(32, 'a parked ticket without a table (the Park button)', [
    // `branch_id` because a held ticket has nothing else that can say which
    // shop it belongs to. The day-close check reached the branch through
    // `pos_dining_tables`, and a ticket with no table would have been invisible
    // to it — an unpaid sale that vanishes at midnight, which is precisely the
    // failure parking is supposed to prevent.
    '''
    ALTER TABLE pos_parked_tickets
      ADD COLUMN IF NOT EXISTS branch_id bigint
        REFERENCES pos_branches(id) ON DELETE CASCADE
    ''',
    '''
    UPDATE pos_parked_tickets t SET branch_id = dt.branch_id
      FROM pos_dining_tables dt
     WHERE dt.id = t.table_id AND t.branch_id IS NULL
    ''',
    'ALTER TABLE pos_parked_tickets DROP CONSTRAINT IF EXISTS pos_parked_tickets_pkey',
    'ALTER TABLE pos_parked_tickets ALTER COLUMN table_id DROP NOT NULL',
    // NULLs are distinct in a unique index by default, which is exactly the
    // behaviour wanted: one row per table, and any number of rows with no
    // table. Spelled out because `NULLS NOT DISTINCT` exists and would break
    // held tickets the moment somebody parked a second one.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_parked_tickets_table_key
      ON pos_parked_tickets (restaurant_id, table_id)
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_parked_tickets_held_key
      ON pos_parked_tickets (restaurant_id, client_transaction_id)
      WHERE table_id IS NULL
    ''',
    // Locatable, always. A row that names neither a table nor a branch is one
    // no till would hydrate and no day close would count.
    '''
    ALTER TABLE pos_parked_tickets
      ADD CONSTRAINT pos_parked_tickets_locatable
      CHECK (table_id IS NOT NULL OR branch_id IS NOT NULL)
    ''',
  ]),
  PosMigration(33, 'a supplier paid out of the till, tied to its drawer movement', [
    // `cash_movement_id` has been on `pos_supplier_payments` since migration 30
    // and written by nothing: the office had no open shift to attribute a
    // movement to, so a restaurant paying its vegetable man 500 out of the till
    // had a drawer 500 short at cash-up with nothing on the shift explaining it.
    // The payment dialog can now say the cash came out of the drawer, and the
    // repository writes both rows in one transaction.
    //
    // **One movement, one payment.** Two payments pointing at the same pay-out
    // would each claim to have moved the same 500, and a statement built from
    // them would say the supplier was paid twice out of a drawer that went down
    // once. Partial, because almost every payment has no movement at all — money
    // from the office safe, a transfer, a cheque.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_supplier_payments_movement_unique
      ON pos_supplier_payments (cash_movement_id)
      WHERE cash_movement_id IS NOT NULL
    ''',

    // And the rest of it, which is cross-row and therefore a trigger — the same
    // shape as `pos_supplier_payment_allocation` two migrations up, for the same
    // reason: a rule enforced only in Dart holds until somebody writes the
    // second writer.
    //
    // The three things a link has to be true about. A payment pointed at a
    // `pay_in`, at another restaurant's drawer, or at a movement for a different
    // amount is a payment whose drawer story is fiction — and every one of them
    // is a plausible outcome of a half-finished transaction or a hand-written
    // UPDATE, which is exactly when nobody is watching.
    '''
    CREATE OR REPLACE FUNCTION pos_supplier_payment_drawer_link()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    DECLARE
      moved pos_cash_movements%ROWTYPE;
    BEGIN
      IF NEW.cash_movement_id IS NULL THEN
        RETURN NEW;   -- paid from the office: no drawer to be wrong about.
      END IF;

      SELECT * INTO moved FROM pos_cash_movements
        WHERE id = NEW.cash_movement_id;

      IF NOT FOUND THEN
        RAISE EXCEPTION
          'payment names cash movement % and there is no such movement — record the payment without a drawer movement, or record the pay-out at the till first',
          NEW.cash_movement_id;
      END IF;

      IF moved.kind <> 'pay_out' THEN
        RAISE EXCEPTION
          'cash movement % is a % — money paid to a supplier leaves the drawer, so only a pay_out can be what it left through',
          moved.id, moved.kind;
      END IF;

      IF moved.restaurant_id <> NEW.restaurant_id THEN
        RAISE EXCEPTION
          'cash movement % belongs to restaurant % and the payment to restaurant % — a drawer and the ledger that spends out of it belong to one business',
          moved.id, moved.restaurant_id, NEW.restaurant_id;
      END IF;

      -- Equal, not "at least". A pay-out of 500 against a payment of 400 leaves
      -- 100 that left the drawer and is owed to nobody, which is a shortage
      -- wearing a reference number.
      IF moved.amount_minor <> NEW.amount_minor THEN
        RAISE EXCEPTION
          'payment is for % and cash movement % moved % — a part of a pay-out is not a payment; void this and record the two separately',
          NEW.amount_minor, moved.id, moved.amount_minor;
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_supplier_payments_drawer ON pos_supplier_payments',
    // UPDATE as well as INSERT. The office's UPDATE grant is column-scoped and
    // does not include `cash_movement_id`, so this fires on a void and finds
    // nothing wrong — which is the point: the invariant is checked by the
    // database rather than trusted to the grant list staying as it is.
    '''
    CREATE TRIGGER pos_supplier_payments_drawer
      BEFORE INSERT OR UPDATE ON pos_supplier_payments
      FOR EACH ROW EXECUTE FUNCTION pos_supplier_payment_drawer_link()
    ''',
  ]),
  PosMigration(34, 'the print queue — a receipt the printer refused is not lost', [
    // **The receipt is stored as bytes, not as a receipt.**
    //
    // The alternative was to store the order id and re-render on retry, which
    // is smaller and was rejected: re-rendering tomorrow prints today's sale
    // through tomorrow's renderer, tomorrow's receipt profile and tomorrow's
    // language — so the slip that finally comes out is not the one the customer
    // was promised. It also cannot work for the one case the queue exists for,
    // a till whose database is fine and whose printer is not: the bytes are
    // already built and sending them again is the whole job.
    //
    // 40KB a receipt on an 80mm roll. A restaurant that printed nothing for a
    // week would hold a few hundred megabytes, which is a housekeeping job
    // somebody can write when there is evidence anybody needs it.
    '''
    CREATE TABLE IF NOT EXISTS pos_print_jobs (
      id             bigserial   PRIMARY KEY,
      restaurant_id  bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id      bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      -- The till that took the money. A receipt has to come out of the printer
      -- at the counter the customer is standing at, so the drain is per
      -- terminal and never picks up another till's paper.
      terminal_id    text        NOT NULL,
      -- What it is a receipt FOR. Nullable because a job can outlive its order
      -- being cancelled, and because a reprint of an order that was purged is
      -- still a job that has to print.
      order_id       bigint      REFERENCES pos_orders(id) ON DELETE SET NULL,
      invoice_number text,
      printer_name   text        NOT NULL,
      kind           text        NOT NULL DEFAULT 'receipt',
      -- The ESC/POS job, complete: reset, picture, feed, drawer kick if the
      -- tender wanted one, cut. Sent verbatim on retry.
      payload        bytea       NOT NULL,
      status         text        NOT NULL DEFAULT 'pending',
      attempts       integer     NOT NULL DEFAULT 0,
      last_attempt_at timestamptz,
      last_error     text,
      queued_at      timestamptz NOT NULL DEFAULT now(),
      printed_at     timestamptz,
      CONSTRAINT pos_print_jobs_status_known CHECK (
        status IN ('pending', 'printed')
      ),
      CONSTRAINT pos_print_jobs_kind_known CHECK (
        kind IN ('receipt', 'reprint')
      ),
      -- A printed job that cannot say when is a job nobody can investigate.
      CONSTRAINT pos_print_jobs_printed_has_time CHECK (
        status <> 'printed' OR printed_at IS NOT NULL
      )
    )
    ''',
    // The drain's query, and the only one: this till's outstanding paper, in
    // the order the sales happened. Partial, because a printed job is history
    // and the queue is only ever read for what is still owed.
    '''
    CREATE INDEX IF NOT EXISTS pos_print_jobs_outstanding_idx
      ON pos_print_jobs (branch_id, terminal_id, id)
      WHERE status = 'pending'
    ''',
    // **A receipt prints once.**
    //
    // The retry loop marks a job printed and stops considering it. That rule
    // held for exactly as long as there was one writer — and the second writer
    // is not hypothetical here, it is two tills sharing a printer, or the same
    // till relaunched while a drain was in flight. A job put back to 'pending'
    // after it printed is a second copy of a receipt for one sale, which is how
    // a refund gets claimed twice.
    //
    // In the database rather than only in Dart, for the reason every rule in
    // this file is: the grant list is column-scoped and can be widened, and a
    // support engineer with psql is a writer nobody reviewed.
    '''
    CREATE OR REPLACE FUNCTION pos_print_job_prints_once()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    BEGIN
      IF OLD.status = 'printed' THEN
        RAISE EXCEPTION
          'print job % already printed at % — a receipt that has been on paper cannot be queued again; issue a reprint, which is a new job and is recorded against whoever asked for it',
          OLD.id, OLD.printed_at;
      END IF;

      -- Marking a job printed stamps the time, so 'printed' and "when" cannot
      -- disagree. The CHECK constraint refuses the row that omits it; this is
      -- what makes the ordinary write not have to think about it.
      IF NEW.status = 'printed' AND NEW.printed_at IS NULL THEN
        NEW.printed_at := now();
      END IF;

      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_print_jobs_print_once ON pos_print_jobs',
    '''
    CREATE TRIGGER pos_print_jobs_print_once
      BEFORE UPDATE ON pos_print_jobs
      FOR EACH ROW EXECUTE FUNCTION pos_print_job_prints_once()
    ''',
  ]),
  PosMigration(35, 'every sale, refund and shift knows its trading day', [
    // **Nothing ever wrote `business_day_id`.** The column has been on orders,
    // refunds and shifts for waves, and the day close totals by it alone — so
    // every day closed recorded gross and net of 0, and the only readers that
    // got the right answer were the ones that had quietly learned to fall back
    // to the day's opening and closing times.
    //
    // A trigger rather than a parameter on each writer. There are two order
    // inserts, a refund insert and a shift insert, and whichever one somebody
    // writes next: a column that has to be remembered at every INSERT is the
    // column that was forgotten at every INSERT. The database already holds the
    // one fact needed — which day is open at this branch — and the unique index
    // on open days guarantees there is at most one.
    //
    // Only when the writer left it NULL: a row that names its day keeps it. No
    // open day leaves it NULL, which is the truth — the sale happened outside a
    // trading day — and every reader already falls back to the day's window.
    //
    // The body is single-quoted rather than dollar-quoted so a `$` never has to
    // survive a Dart string on its way here.
    '''
    CREATE OR REPLACE FUNCTION pos_stamp_business_day() RETURNS trigger
    LANGUAGE plpgsql AS '
    BEGIN
      IF NEW.business_day_id IS NULL THEN
        SELECT d.id INTO NEW.business_day_id
          FROM pos_business_days d
         WHERE d.branch_id = NEW.branch_id
           AND d.closed_at IS NULL
         LIMIT 1;
      END IF;
      RETURN NEW;
    END
    '
    ''',
    'DROP TRIGGER IF EXISTS pos_orders_business_day ON pos_orders',
    '''
    CREATE TRIGGER pos_orders_business_day BEFORE INSERT ON pos_orders
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day()
    ''',
    'DROP TRIGGER IF EXISTS pos_refunds_business_day ON pos_refunds',
    '''
    CREATE TRIGGER pos_refunds_business_day BEFORE INSERT ON pos_refunds
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day()
    ''',
    'DROP TRIGGER IF EXISTS pos_shifts_business_day ON pos_shifts',
    '''
    CREATE TRIGGER pos_shifts_business_day BEFORE INSERT ON pos_shifts
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day()
    ''',
    // Every row written before this migration, filed under the day whose
    // window contains it — the same rule the history screen and the branch
    // view already use as their fallback, so nothing they show moves.
    '''
    UPDATE pos_orders o SET business_day_id = d.id
      FROM pos_business_days d
     WHERE o.business_day_id IS NULL
       AND d.branch_id = o.branch_id
       AND o.occurred_at >= d.opened_at
       AND (d.closed_at IS NULL OR o.occurred_at < d.closed_at)
    ''',
    '''
    UPDATE pos_refunds r SET business_day_id = d.id
      FROM pos_business_days d
     WHERE r.business_day_id IS NULL
       AND d.branch_id = r.branch_id
       AND r.occurred_at >= d.opened_at
       AND (d.closed_at IS NULL OR r.occurred_at < d.closed_at)
    ''',
    '''
    UPDATE pos_shifts s SET business_day_id = d.id
      FROM pos_business_days d
     WHERE s.business_day_id IS NULL
       AND d.branch_id = s.branch_id
       AND s.opened_at >= d.opened_at
       AND (d.closed_at IS NULL OR s.opened_at < d.closed_at)
    ''',
    // **The closed days' figures, recomputed.** They are a SUMMARY the close
    // wrote, not a money record, and they were written as 0 by the bug above.
    // Recomputed with the close's own formula, and only for days that now have
    // sales filed under them: a day with none keeps what it recorded.
    '''
    UPDATE pos_business_days d
       SET gross_minor = t.gross, net_minor = t.net
      FROM (
        SELECT business_day_id,
               coalesce(sum(total_minor), 0)::bigint AS gross,
               coalesce(sum(total_minor - refunded_minor), 0)::bigint AS net
          FROM pos_orders
         WHERE business_day_id IS NOT NULL
           AND status IN ('PAID', 'CLOSED', 'PARTIALLY_REFUNDED', 'REFUNDED')
         GROUP BY business_day_id
      ) t
     WHERE d.id = t.business_day_id
       AND d.closed_at IS NOT NULL
    ''',
  ]),
  PosMigration(36, 'a row is filed under the day it happened in', [
    // **Migration 35 stamped whichever day was open at the moment of writing.**
    // For a sale rung up now that is the same day. But it was not the rule the
    // backfill in 35, the history screen and the branch view all file by — the
    // day whose window CONTAINS the moment — and a row dated into another day,
    // written while today was open, was filed under today by the trigger and
    // under its own day by every reader. The branch view's tests caught the two
    // disagreeing by exactly one sale. One rule, everywhere.
    //
    // The time column differs by table — a shift's is `opened_at`, a sale's and
    // a refund's `occurred_at` — so each trigger names it and the function reads
    // it off the row, rather than the same six lines being written three times.
    //
    // A known edge, stated rather than hidden: on a branch whose tills share a
    // database on another machine, a till whose clock runs behind the host can
    // write a sale seconds "before" the day opened. It stays unfiled — NULL —
    // which is exactly how every reader already treats it.
    '''
    CREATE OR REPLACE FUNCTION pos_stamp_business_day() RETURNS trigger
    LANGUAGE plpgsql AS '
    DECLARE
      stamp_at timestamptz :=
        coalesce((to_jsonb(NEW) ->> TG_ARGV[0])::timestamptz, now());
    BEGIN
      IF NEW.business_day_id IS NULL THEN
        SELECT d.id INTO NEW.business_day_id
          FROM pos_business_days d
         WHERE d.branch_id = NEW.branch_id
           AND d.opened_at <= stamp_at
           AND (d.closed_at IS NULL OR stamp_at < d.closed_at)
         ORDER BY d.opened_at DESC
         LIMIT 1;
      END IF;
      RETURN NEW;
    END
    '
    ''',
    'DROP TRIGGER IF EXISTS pos_orders_business_day ON pos_orders',
    '''
    CREATE TRIGGER pos_orders_business_day BEFORE INSERT ON pos_orders
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day('occurred_at')
    ''',
    'DROP TRIGGER IF EXISTS pos_refunds_business_day ON pos_refunds',
    '''
    CREATE TRIGGER pos_refunds_business_day BEFORE INSERT ON pos_refunds
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day('occurred_at')
    ''',
    'DROP TRIGGER IF EXISTS pos_shifts_business_day ON pos_shifts',
    '''
    CREATE TRIGGER pos_shifts_business_day BEFORE INSERT ON pos_shifts
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_business_day('opened_at')
    ''',
  ]),
  PosMigration(37, 'a record of every copy taken of this database', [
    // The restaurant's own answer to "when did we last have a backup, and was
    // it any good". Until this table there was none: `pg_dump` appeared nowhere
    // in the product, `backup.manage` was a grantable permission with no screen
    // behind it, and one failed disk was the whole trading history.
    //
    // **No foreign key on `restaurant_id`, exactly as `pos_audit_events` has
    // none.** The first draft had `REFERENCES pos_restaurants ON DELETE
    // CASCADE`, on the reasoning that a backup of a business this database no
    // longer knows about is evidence of nothing. That is a contradiction with
    // the append-only trigger below and the test found it immediately: a
    // cascade IS a DELETE, the trigger refuses DELETE from every connection, so
    // `DELETE FROM pos_restaurants` would have failed on any install that had
    // ever taken a backup — including, quietly, the tear-down of half the
    // database suites. A ledger cannot have rows that something else is allowed
    // to remove on its behalf.
    //
    // **`trigger_kind`, not `trigger`.** TRIGGER is a reserved word, and a
    // column that needs quoting forever is a column somebody eventually forgets
    // to quote.
    '''
    CREATE TABLE IF NOT EXISTS pos_backups (
      id             bigserial   PRIMARY KEY,
      restaurant_id  bigint      NOT NULL,
      branch_id      bigint,
      terminal_id    uuid,
      taken_at       timestamptz NOT NULL DEFAULT now(),
      -- The staff row, and the name at the time. Denormalised for the same
      -- reason the ledger does it: "who took the last backup" must still read
      -- correctly after they have left.
      taken_by       bigint,
      taken_by_name  text        NOT NULL,
      trigger_kind   text        NOT NULL,
      outcome        text        NOT NULL,
      -- Kept even for a failure. "We tried to write to D:\\backups and could
      -- not" is the sentence that gets the disk looked at.
      file_path      text        NOT NULL,
      size_bytes     bigint      NOT NULL DEFAULT 0,
      -- SHA-256, lower-case hex. Its job is one comparison: whether the file on
      -- disk is still the file this row is about.
      checksum       text,
      tables_found   integer     NOT NULL DEFAULT 0,
      failure        text,
      detail         text,
      CONSTRAINT pos_backups_outcome_known
        CHECK (outcome IN ('verified', 'unverified', 'failed')),
      CONSTRAINT pos_backups_trigger_known
        CHECK (trigger_kind IN ('manual', 'day_close')),
      CONSTRAINT pos_backups_counts_sane
        CHECK (size_bytes >= 0 AND tables_found >= 0),
      CONSTRAINT pos_backups_actor_present
        CHECK (length(trim(taken_by_name)) > 0),
      CONSTRAINT pos_backups_file_present
        CHECK (length(trim(file_path)) > 0),
      -- A verified row has to have something behind it. Without this, a row
      -- claiming 'verified' with no file, no checksum and no tables would read
      -- on screen as the backup that saves the restaurant.
      CONSTRAINT pos_backups_verified_has_substance
        CHECK (outcome <> 'verified'
               OR (size_bytes > 0 AND checksum IS NOT NULL AND tables_found > 0)),
      -- And the mirror: exactly the rows that are not verified carry a reason.
      -- A failure with no reason is a row nobody can act on; a success with one
      -- is a contradiction.
      CONSTRAINT pos_backups_failure_explained
        CHECK ((outcome = 'verified') = (failure IS NULL)),
      CONSTRAINT pos_backups_checksum_shaped
        CHECK (checksum IS NULL OR checksum ~ '^[0-9a-f]{64}\$')
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_backups_tenant_time_idx
      ON pos_backups (restaurant_id, taken_at DESC)
    ''',
    // **One row per file, and this one is genuinely cross-row.** Two rows
    // naming the same path means the older one's checksum and size describe a
    // file that has since been overwritten — so the list would offer a restore
    // from a February archive and hand back March. Partial, because a failed
    // attempt wrote nothing: several failures against the same unwritable path
    // in the same second are all true at once.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_backups_file_unique
      ON pos_backups (restaurant_id, file_path)
      WHERE outcome <> 'failed'
    ''',

    // Append-only, held by the database and not by the interface having no
    // update on it.
    //
    // The rule this protects is a human one. A pane showing "last night's
    // backup could not be verified" is an uncomfortable row, and the shortest
    // path to making it go away is one UPDATE — after which the restaurant
    // believes it has a copy it does not have, which is strictly worse than
    // knowing it has none. The message says what to do instead, because
    // somebody reading it at that moment has a real problem and deserves a next
    // step rather than a refusal.
    r'''
    CREATE OR REPLACE FUNCTION pos_backups_append_only() RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'pos_backups is append-only; % is not permitted — a backup that failed is the record that it failed. Fix what it reports and take another one; the new row is what makes the warning go away.', TG_OP
        USING ERRCODE = 'restrict_violation';
    END;
    $$ LANGUAGE plpgsql
    ''',
    'DROP TRIGGER IF EXISTS pos_backups_no_rewrite ON pos_backups',
    '''
    CREATE TRIGGER pos_backups_no_rewrite
      BEFORE UPDATE OR DELETE ON pos_backups
      FOR EACH ROW EXECUTE FUNCTION pos_backups_append_only()
    ''',
    // TRUNCATE fires no row trigger and is exactly how a table gets emptied by
    // somebody who has just found out that DELETE is blocked.
    'DROP TRIGGER IF EXISTS pos_backups_no_truncate ON pos_backups',
    '''
    CREATE TRIGGER pos_backups_no_truncate
      BEFORE TRUNCATE ON pos_backups
      FOR EACH STATEMENT EXECUTE FUNCTION pos_backups_append_only()
    ''',
  ]),
  PosMigration(38, 'one receipt per sale, and one per refund', [
    // The design leaned on `pos_eta_receipts_uuid_unique` to stop a sale being
    // filed twice, and it cannot: a receipt's uuid is the hash of a document
    // that names the receipt BEFORE it, so the same sale queued twice is two
    // different documents with two different uuids, and the index lets both
    // in. A replayed submission and the reconciler racing the settlement are
    // both that. The guard has to be on what the receipt is ABOUT.
    //
    // Duplicates already written are cancelled, keeping the first — not
    // deleted: a receipt row is part of a legal record even unsubmitted, and
    // nothing has ever been submitted (there is no drain yet), so no
    // cancelled one has reached the authority. The drain, when it comes, skips
    // cancelled rows when it walks a chain.
    """
    UPDATE pos_eta_receipts r
       SET status = 'cancelled',
           error_message = 'Duplicate of receipt ' || keep.id
             || ' for the same sale; never submitted.'
      FROM (SELECT order_id, min(id) AS id FROM pos_eta_receipts
             WHERE refund_id IS NULL AND status <> 'cancelled'
             GROUP BY order_id) keep
     WHERE r.refund_id IS NULL AND r.status IN ('pending', 'signed')
       AND r.order_id = keep.order_id AND r.id <> keep.id
    """,
    """
    UPDATE pos_eta_receipts r
       SET status = 'cancelled',
           error_message = 'Duplicate of receipt ' || keep.id
             || ' for the same refund; never submitted.'
      FROM (SELECT refund_id, min(id) AS id FROM pos_eta_receipts
             WHERE refund_id IS NOT NULL AND status <> 'cancelled'
             GROUP BY refund_id) keep
     WHERE r.refund_id IS NOT NULL AND r.status IN ('pending', 'signed')
       AND r.refund_id = keep.refund_id AND r.id <> keep.id
    """,
    // Partial on `cancelled`, so a receipt cancelled for a reason can be
    // replaced by the one that should have been sent.
    """
    CREATE UNIQUE INDEX IF NOT EXISTS pos_eta_receipts_one_per_sale
      ON pos_eta_receipts (order_id)
      WHERE refund_id IS NULL AND status <> 'cancelled'
    """,
    """
    CREATE UNIQUE INDEX IF NOT EXISTS pos_eta_receipts_one_per_refund
      ON pos_eta_receipts (refund_id)
      WHERE refund_id IS NOT NULL AND status <> 'cancelled'
    """,
  ]),
  PosMigration(39, 'the units stock is counted and bought in', [
    // A list the back office owns, where there was a closed set in code. The
    // seven every restaurant starts with are seeded; a sack of rice or a tray
    // of thirty eggs is the restaurant's to add.
    //
    // **The code is what the rest of the schema stores** — purchase lines and
    // stock rows keep `unit text` and always have — so this table names codes
    // rather than replacing them, and no existing row changes.
    //
    // `eta_unit_type` is what an e-receipt says the item was sold in. The
    // seeded values are the UN/ECE codes the authority's list is built on
    // (EA, KGM, GRM, LTR, MLT; BX and PK from the packaging list) — to be
    // checked against the authority's published table before the first filing
    // that uses anything but EA.
    r'''
    CREATE TABLE IF NOT EXISTS pos_units (
      id              bigserial   PRIMARY KEY,
      restaurant_id   bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      code            text        NOT NULL,
      name_en         text        NOT NULL,
      name_ar         text,
      eta_unit_type   text        NOT NULL DEFAULT 'EA',
      allows_fraction boolean     NOT NULL DEFAULT false,
      is_active       boolean     NOT NULL DEFAULT true,
      sort_order      integer     NOT NULL DEFAULT 0,
      updated_at      timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_units_code_shaped CHECK (code ~ '^[a-z][a-z0-9_]{0,15}$'),
      CONSTRAINT pos_units_name_present CHECK (length(trim(name_en)) > 0),
      CONSTRAINT pos_units_eta_shaped CHECK (eta_unit_type ~ '^[A-Z0-9]{1,6}$'),
      CONSTRAINT pos_units_code_unique UNIQUE (restaurant_id, code)
    )
    ''',
    r'''
    CREATE OR REPLACE FUNCTION pos_seed_units(restaurant bigint) RETURNS void
    LANGUAGE sql AS $$
      INSERT INTO pos_units (restaurant_id, code, name_en, name_ar,
                             eta_unit_type, allows_fraction, sort_order)
      VALUES (restaurant, 'ea',   'Each',       'قطعة',     'EA',  false, 10),
             (restaurant, 'kg',   'Kilogram',   'كيلوجرام', 'KGM', true,  20),
             (restaurant, 'g',    'Gram',       'جرام',     'GRM', true,  30),
             (restaurant, 'l',    'Litre',      'لتر',      'LTR', true,  40),
             (restaurant, 'ml',   'Millilitre', 'مليلتر',   'MLT', true,  50),
             (restaurant, 'box',  'Box',        'علبة',     'BX',  false, 60),
             (restaurant, 'pack', 'Pack',       'عبوة',     'PK',  false, 70)
      ON CONFLICT (restaurant_id, code) DO NOTHING
    $$
    ''',
    // Every new restaurant gets them, by the database rather than by each of
    // the three places that create one (the wizard, pos_migrate --seed, the
    // cloud bootstrap) remembering to. SECURITY DEFINER so the account that
    // inserts the restaurant needs no grant on the units for it to work.
    r'''
    CREATE OR REPLACE FUNCTION pos_restaurant_units() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
    BEGIN
      PERFORM pos_seed_units(NEW.id);
      RETURN NEW;
    END;
    $$
    ''',
    'DROP TRIGGER IF EXISTS pos_restaurants_seed_units ON pos_restaurants',
    r'''
    CREATE TRIGGER pos_restaurants_seed_units
      AFTER INSERT ON pos_restaurants
      FOR EACH ROW EXECUTE FUNCTION pos_restaurant_units()
    ''',
    'SELECT pos_seed_units(id) FROM pos_restaurants',
  ]),
  PosMigration(40, 'an item can be bought and counted without being sold', [
    // Chicken, oil, a gas cylinder: bought, received, counted — and never on
    // the menu. They are product rows, because receiving, stock movements and
    // stock levels all key on pos_products.id and a second table would be a
    // second ledger. What keeps one off the cashier's screen is having no
    // category: the menu query joins categories, so it can never appear.
    'ALTER TABLE pos_products ALTER COLUMN category_id DROP NOT NULL',
    // And only a stocked item may be without one. An uncategorised product
    // that is not counted either is a row nobody can find anywhere.
    'ALTER TABLE pos_products '
        'DROP CONSTRAINT IF EXISTS pos_products_uncategorised_is_stock',
    '''
    ALTER TABLE pos_products
      ADD CONSTRAINT pos_products_uncategorised_is_stock
      CHECK (category_id IS NOT NULL OR is_stocked)
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_products_stocked_idx
      ON pos_products (restaurant_id)
      WHERE is_stocked
    ''',
  ]),
  PosMigration(41, 'a payment method remembers that the platform sent it', [
    // A cloud till takes its payment methods from the bootstrap bundle
    // (POS-BE-013), and until now sent the platform its OWN row ids — which the
    // platform refused, or booked against whichever of its tenders shared the
    // number.
    //
    // **The platform id is a column, not the primary key.** Products keep the
    // platform id as their key; this table cannot. Its rows 1–4 were written by
    // migration 23 and the installer before any bundle said anything, and a
    // queued payment names its tender by exactly that local id. Had the seeder
    // overwritten row 1 with the platform's tender 1, every sale still queued
    // on the till's own Cash would have drained as whatever the platform calls
    // tender 1 — the defect, relabelled. With the id in its own column a
    // payment either names a row the platform sent, and the drain sends that
    // row's platform id, or it does not, and the drain holds it for a person.
    'ALTER TABLE pos_tender_types ADD COLUMN IF NOT EXISTS platform_id bigint',
    // What the seeder's upsert is keyed on. NULLs are distinct, so every row a
    // restaurant authored itself passes untouched.
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_tender_types_platform_unique
      ON pos_tender_types (restaurant_id, platform_id)
    ''',
    // The code prefix below belongs to the seeder. Nothing can have written one
    // yet, but a CHECK added over a row that breaks it fails this migration on
    // a till in a restaurant — so anything that did is moved aside first.
    '''
    UPDATE pos_tender_types SET code = 'local-' || id || '-' || code
     WHERE platform_id IS NULL AND code LIKE 'platform-%'
    ''',
    'ALTER TABLE pos_tender_types '
        'DROP CONSTRAINT IF EXISTS pos_tender_types_platform_shape',
    // Two promises, one constraint.
    //
    // The code: a platform row's is `platform-<id>` and nobody else may use the
    // prefix, so the seeder's INSERT can never trip UNIQUE(restaurant_id, code)
    // and roll back a whole bundle over a name.
    //
    // The id: a platform row never sits at 1–4. Those are the ids of
    // `TenderMethod.seeded`, which the payment screen still offers while its
    // list loads and whenever no row is active, and a payment taken on that
    // fallback must read as "not the platform's". If the serial ever handed a
    // platform tender id 1, the fallback Cash would drain as that tender. The
    // seeder `setval`s past 4 before it inserts; this is what refuses it if it
    // did not.
    '''
    ALTER TABLE pos_tender_types
      ADD CONSTRAINT pos_tender_types_platform_shape CHECK (
        (platform_id IS NULL AND code NOT LIKE 'platform-%')
        OR (platform_id IS NOT NULL
            AND code = 'platform-' || platform_id
            AND id > 4)
      )
    ''',
  ]),
  PosMigration(42, 'a restaurant has one owner, and the owner is fixed', [
    // Two rules, both cross-row, so both are triggers — the same shape as
    // `pos_supplier_payment_allocation` in migration 30, and for the same
    // reason: `PostgresStaffDirectoryRepository` checks them too, but it is one
    // of four writers of `pos_staff`. The wizard's `seedOwner`, `pos_migrate
    // --seed` and the cloud `BootstrapSeeder` all write it without going near
    // the repository, and the first two write owners.
    //
    // **Counted among ACTIVE staff.** That is what keeps ownership
    // transferable: disable the old owner, then appoint the new one. "One
    // owner row, ever" would have made the installer's account the owner for
    // the life of the restaurant, since nobody is ever deleted here.
    //
    // **Existing rows are not rewritten.** A branch server that ran an earlier
    // build may already have two active owners, and which of them is the real
    // one is the restaurant's question, not a migration's. Both keep working:
    // the UPDATE trigger fires only when `role_id` or `is_active` actually
    // changes, so renaming either of them, resetting a PIN or the repository's
    // `role_id = coalesce(@role, role_id)` pass straight through. The rule
    // bites the next time somebody is made owner or brought back as one.
    //
    // **SECURITY DEFINER**, and it is not decoration. The owner-role row is
    // locked `FOR NO KEY UPDATE`, which needs UPDATE on `pos_roles`, and on a
    // cloud till the seeder flips `is_active` over the till's own credential —
    // which holds SELECT there and nothing more. As an ordinary trigger it
    // would fail every bundle that touched an owner's row with "permission
    // denied". Granting the till UPDATE on `pos_roles` to make a lock work
    // would hand a recovered till credential the power to rewrite what the
    // owner role holds. `search_path` is pinned, as it must be for any
    // SECURITY DEFINER function.
    //
    // One interaction worth knowing: if the platform re-enables somebody who
    // is on the owner role *locally* (roles are not in the bundle) while
    // another local owner is active, this refuses the seeder's upsert and the
    // bundle rolls back. That is the rule doing its job, loudly; the message
    // says which person to disable.
    r'''
    CREATE OR REPLACE FUNCTION pos_staff_one_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      owner_role bigint;
      incumbent  text;
    BEGIN
      IF NEW.role_id IS NULL THEN
        RETURN NEW;
      END IF;

      -- Locked, so two managers appointing an owner from two tills at once
      -- queue on this row rather than each counting the other's uncommitted
      -- appointment as nobody and both committing. NO KEY UPDATE rather than
      -- UPDATE: it does not block the KEY SHARE lock every other staff row's
      -- foreign key takes on its role.
      SELECT id INTO owner_role FROM pos_roles
       WHERE id = NEW.role_id AND code = 'owner'
         FOR NO KEY UPDATE;
      IF owner_role IS NULL THEN
        RETURN NEW;
      END IF;

      -- Whoever is made the owner arrives with nothing extra. Extra roles and
      -- exceptions mean nothing on somebody who holds everything, and a DENY
      -- among them is how a restaurant locks itself out of the screen that
      -- would take it off. The repository clears them in the same transaction;
      -- this is for everybody else.
      IF TG_OP = 'UPDATE' AND OLD.role_id IS DISTINCT FROM NEW.role_id AND (
           EXISTS (SELECT 1 FROM pos_staff_roles WHERE staff_id = NEW.id)
        OR EXISTS (SELECT 1 FROM pos_staff_permission_overrides
                    WHERE staff_id = NEW.id)) THEN
        RAISE EXCEPTION
          '% still has extra roles or permission exceptions — clear them before making them the owner, who holds every permission already',
          NEW.name;
      END IF;

      IF NOT NEW.is_active THEN
        RETURN NEW;   -- a disabled owner is not counted, so a handover can be staged.
      END IF;

      -- The same-username exclusion is for `ON CONFLICT (restaurant_id,
      -- username) DO NOTHING`, which the installer and `--seed` both use: a
      -- BEFORE INSERT trigger fires before the conflict is found, so without
      -- it every re-run of the wizard would be refused over its own owner.
      -- A plain INSERT of that username still fails, on the unique constraint.
      SELECT name INTO incumbent FROM pos_staff
       WHERE restaurant_id = NEW.restaurant_id
         AND role_id = owner_role
         AND is_active
         AND id <> NEW.id
         AND NOT (TG_OP = 'INSERT' AND coalesce(username = NEW.username, false))
       ORDER BY id
       LIMIT 1;

      IF incumbent IS NOT NULL THEN
        RAISE EXCEPTION
          '% is already the owner of this restaurant, and a restaurant has one — disable % first, then appoint the new owner',
          incumbent, incumbent;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_staff_one_owner_insert ON pos_staff',
    '''
    CREATE TRIGGER pos_staff_one_owner_insert
      BEFORE INSERT ON pos_staff
      FOR EACH ROW EXECUTE FUNCTION pos_staff_one_owner()
    ''',
    'DROP TRIGGER IF EXISTS pos_staff_one_owner_update ON pos_staff',
    // WHEN, not `UPDATE OF role_id, is_active`. A column list fires whenever
    // the column is in the SET list, and the repository's UPDATE always names
    // `role_id` — so a rename of either of two legacy owners would be refused.
    '''
    CREATE TRIGGER pos_staff_one_owner_update
      BEFORE UPDATE ON pos_staff
      FOR EACH ROW
      WHEN (OLD.role_id IS DISTINCT FROM NEW.role_id
         OR OLD.is_active IS DISTINCT FROM NEW.is_active)
      EXECUTE FUNCTION pos_staff_one_owner()
    ''',

    // Owner is somebody's job, never an extra role — and the owner is given
    // no extra roles of their own. The first half holds even when there is no
    // owner at the moment: an owner-as-extra-role would count as the owner for
    // the rule above while the staff list said "Manager".
    //
    // `FOR SHARE` on the staff row, so that granting somebody an extra role and
    // appointing them owner cannot both commit from two sessions: the UPDATE
    // of `role_id` waits for this, and this waits for it.
    r'''
    CREATE OR REPLACE FUNCTION pos_staff_roles_not_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      holder text;
    BEGIN
      IF EXISTS (SELECT 1 FROM pos_roles WHERE id = NEW.role_id AND code = 'owner') THEN
        RAISE EXCEPTION
          'the owner role cannot be an extra role — to make somebody the owner, set it as their role (pos_staff.role_id), after disabling the current owner';
      END IF;

      SELECT s.name INTO holder FROM pos_staff s
        JOIN pos_roles r ON r.id = s.role_id
       WHERE s.id = NEW.staff_id AND r.code = 'owner'
         FOR SHARE OF s;
      IF holder IS NOT NULL THEN
        RAISE EXCEPTION
          '% is the owner and already holds every permission, so the owner is given no extra roles',
          holder;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_staff_roles_no_owner ON pos_staff_roles',
    '''
    CREATE TRIGGER pos_staff_roles_no_owner
      BEFORE INSERT OR UPDATE ON pos_staff_roles
      FOR EACH ROW EXECUTE FUNCTION pos_staff_roles_not_owner()
    ''',

    // No exceptions for the owner. An ALLOW on somebody who holds everything
    // says nothing; a DENY is a lock-out — `staff.manage` denied to the only
    // owner leaves nobody able to open the screen that would remove it.
    r'''
    CREATE OR REPLACE FUNCTION pos_staff_overrides_not_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      holder text;
    BEGIN
      SELECT s.name INTO holder FROM pos_staff s
        JOIN pos_roles r ON r.id = s.role_id
       WHERE s.id = NEW.staff_id AND r.code = 'owner'
         FOR SHARE OF s;
      IF holder IS NOT NULL THEN
        RAISE EXCEPTION
          '% is the owner — a permission exception on the owner means nothing if it allows and locks the restaurant out if it denies, so there is nothing to set here',
          holder;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_staff_overrides_no_owner '
        'ON pos_staff_permission_overrides',
    '''
    CREATE TRIGGER pos_staff_overrides_no_owner
      BEFORE INSERT OR UPDATE ON pos_staff_permission_overrides
      FOR EACH ROW EXECUTE FUNCTION pos_staff_overrides_not_owner()
    ''',
  ]),
  PosMigration(43, 'a main device shares its licence with its tablets', [
    // A tablet is a child of the main device and activates nothing of its own
    // (`TerminalRole`), so the licence has to reach it through the one thing
    // they share. One row per restaurant, replaced on every renewal.
    //
    // Not a secret, and not trusted either: the row holds the signed licence
    // exactly as issued, and a child verifies the signature against the key in
    // its own binary. A row somebody edited is a licence that fails to verify.
    '''
    CREATE TABLE IF NOT EXISTS pos_site_licence (
      restaurant_id bigint      PRIMARY KEY REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      payload       text        NOT NULL,
      signature     text        NOT NULL,
      key_id        text        NOT NULL,
      -- The main device's mode, which its children run in.
      mode          text        NOT NULL,
      published_at  timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_site_licence_mode_known CHECK (mode IN ('cloud', 'offline'))
    )
    ''',
    // The till grant, for a database installed before this table existed:
    // `LocalBootstrap.tillGrants` covers new installs, and nothing else would
    // re-run it here. Named for the default role because that is the one every
    // install the wizard made has; a hand-named role is re-granted with
    // `pos_migrate --grant-to`, as for every table before it.
    r'''
    DO $grant$
    BEGIN
      IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'pos_till') THEN
        GRANT SELECT, INSERT, UPDATE ON pos_site_licence TO pos_till;
      END IF;
    END $grant$
    ''',
  ]),
  PosMigration(44, 'a purchase order only moves forward, and stock keeps its unit', [
    // Three rules that were held by a button and an assert, and both failed.
    // Each is cross-row or about history, so each is a trigger — the shape of
    // `pos_supplier_payment_allocation` in migration 30, for its reason: the
    // repositories check all three first and say them in words, but a rule
    // held only in Dart holds until somebody writes the second writer.
    //
    // **No existing row is rewritten.** Each trigger fires on a change, so a
    // branch that ran an earlier build keeps whatever it has — including stock
    // already stored in a unit that disagrees with its item. Which figure is
    // right there is a stock count's question, not a migration's.

    // ── A purchase order moves forward only ──────────────────────────────
    //
    // draft → sent | cancelled; sent → partially_received | received |
    // cancelled; partially_received → received. The same graph
    // `PurchaseEngine` draws, plus the receipts' own moves.
    //
    // **partially_received → cancelled is the one that mattered.** Cancel was
    // only hidden on a part-received order, and `setStatus` updated whatever
    // it was given — so a receipt booked from another till between the pane
    // drawing and the tap let an order be cancelled with its goods already in
    // stock. The way out of a short delivery is to close the difference, which
    // is not built; until it is, the order stays open.
    //
    // **received is not checked against the lines.** Receiving derives it
    // from them, and short-closing (CB-09 D11) will need to write it with
    // lines still short. A trigger that demanded every line full would have
    // to be taken back by the migration that builds that.
    //
    // No lock is taken here: the UPDATE that fires this already holds the
    // order's row, and every writer of its lines (`saveDraft`, receiving)
    // locks that row first.
    r'''
    CREATE OR REPLACE FUNCTION pos_purchase_order_moves_forward()
      RETURNS trigger LANGUAGE plpgsql AS $fn$
    BEGIN
      IF OLD.status IN ('received', 'cancelled') THEN
        RAISE EXCEPTION
          'purchase order % is %, and a closed order does not reopen — write a new order for anything more',
          OLD.reference, OLD.status;
      END IF;

      IF OLD.status = 'partially_received' AND NEW.status = 'cancelled' THEN
        RAISE EXCEPTION
          'goods have already arrived against purchase order %, so it cannot be cancelled — they are in stock and this order is their record; leave it open for the rest',
          OLD.reference;
      END IF;

      IF NOT (
           (OLD.status = 'draft' AND NEW.status IN ('sent', 'cancelled'))
        OR (OLD.status = 'sent'
            AND NEW.status IN ('partially_received', 'received', 'cancelled'))
        OR (OLD.status = 'partially_received' AND NEW.status = 'received')
      ) THEN
        RAISE EXCEPTION
          'purchase order % cannot go from % to % — an order only moves forward: draft, then sent, then received or cancelled',
          OLD.reference, OLD.status, NEW.status;
      END IF;

      IF NEW.status = 'sent' AND NOT EXISTS (
           SELECT 1 FROM pos_purchase_order_lines
            WHERE purchase_order_id = NEW.id) THEN
        RAISE EXCEPTION
          'purchase order % has no lines — add what is being ordered before sending it',
          OLD.reference;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_purchase_orders_move_forward ON pos_purchase_orders',
    // WHEN, so the receipt's own "set it to what it already is" and every
    // edit of a draft's supplier or notes pass without the function running.
    '''
    CREATE TRIGGER pos_purchase_orders_move_forward
      BEFORE UPDATE ON pos_purchase_orders
      FOR EACH ROW
      WHEN (OLD.status IS DISTINCT FROM NEW.status)
      EXECUTE FUNCTION pos_purchase_order_moves_forward()
    ''',

    // ── Stock held in a unit stays in it ─────────────────────────────────
    //
    // There is no conversion in this product, and a relabel is a conversion
    // by 1. Receiving used to overwrite the level's unit with the delivery's,
    // so 5 kg arriving on 10 boxes was stored as 15 kg — with an average cost
    // blended across both. A level may take a new unit only when it holds
    // nothing; negative counts as holding, since a debt in boxes is not
    // settled in kilos.
    //
    // The receipt's upsert (`ON CONFLICT DO UPDATE`) fires this too, which is
    // the case it exists for.
    r'''
    CREATE OR REPLACE FUNCTION pos_stock_level_keeps_unit()
      RETURNS trigger LANGUAGE plpgsql AS $fn$
    DECLARE
      item text;
    BEGIN
      SELECT name_en INTO item FROM pos_products WHERE id = OLD.product_id;
      RAISE EXCEPTION
        '% is held in stock as % % at branch %, so it cannot be counted in % — nothing converts one unit into another; book it in as %, or wait until none is held',
        coalesce(item, 'product ' || OLD.product_id),
        round(OLD.quantity_milli::numeric / 1000, 3), OLD.unit,
        OLD.branch_id, NEW.unit, OLD.unit;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_stock_levels_keep_unit ON pos_stock_levels',
    '''
    CREATE TRIGGER pos_stock_levels_keep_unit
      BEFORE UPDATE ON pos_stock_levels
      FOR EACH ROW
      WHEN (OLD.unit IS DISTINCT FROM NEW.unit AND OLD.quantity_milli <> 0)
      EXECUTE FUNCTION pos_stock_level_keeps_unit()
    ''',

    // And the item's unit — which is what the next purchase line is written
    // in — cannot move away from stock held in another. This is the door the
    // 15 kg came through: change Chicken from box to kg with ten boxes on the
    // shelf, and every order after it books kilos onto boxes. Blank reads as
    // `ea`, as `QuantityUnit.fromWire` does.
    //
    // Only an actual change fires it, so renaming an item whose stock already
    // disagrees with it (a branch that ran an earlier build) still works.
    // Receiving takes FOR SHARE on the product row, so a receipt and this
    // UPDATE queue; and a function's queries each see what is committed by
    // the time they run, so the one that waits sees the other's stock.
    r'''
    CREATE OR REPLACE FUNCTION pos_product_unit_follows_stock()
      RETURNS trigger LANGUAGE plpgsql AS $fn$
    DECLARE
      asked text := coalesce(nullif(trim(NEW.stock_unit), ''), 'ea');
      held  pos_stock_levels%ROWTYPE;
    BEGIN
      SELECT * INTO held FROM pos_stock_levels
       WHERE product_id = NEW.id AND quantity_milli <> 0 AND unit <> asked
       ORDER BY branch_id
       LIMIT 1;

      IF FOUND THEN
        RAISE EXCEPTION
          '% has % % in stock at branch %, so its unit cannot change to % — nothing converts one unit into another; it can change once none is held in %',
          NEW.name_en, round(held.quantity_milli::numeric / 1000, 3),
          held.unit, held.branch_id, asked, held.unit;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_products_unit_follows_stock ON pos_products',
    r'''
    CREATE TRIGGER pos_products_unit_follows_stock
      BEFORE UPDATE ON pos_products
      FOR EACH ROW
      WHEN (coalesce(nullif(trim(OLD.stock_unit), ''), 'ea')
            IS DISTINCT FROM coalesce(nullif(trim(NEW.stock_unit), ''), 'ea'))
      EXECUTE FUNCTION pos_product_unit_follows_stock()
    ''',
  ]),
  PosMigration(45, 'an option group can be shared, and a size can be on sale', [
    // Sizes and extras authored the way the platform authors them, so an
    // offline menu and a cloud one mean the same thing by the same words. A
    // group is either typed on one item (inline) or kept in the restaurant's
    // library (global), and a library group reaches items by link, by
    // category, or everywhere.
    'ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS is_global boolean NOT NULL DEFAULT false',
    "ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS apply_scope text NOT NULL DEFAULT 'items'",
    r'''
    DO $$ BEGIN
      ALTER TABLE pos_modifier_groups ADD CONSTRAINT pos_modifier_groups_scope_known
        CHECK (apply_scope IN ('items', 'categories', 'all'));
    EXCEPTION WHEN duplicate_object THEN NULL; END $$
    ''',
    // A group typed on one item reaching every item would be a library group
    // nobody can find in the library.
    r'''
    DO $$ BEGIN
      ALTER TABLE pos_modifier_groups ADD CONSTRAINT pos_modifier_groups_scope_is_global
        CHECK (apply_scope = 'items' OR is_global);
    EXCEPTION WHEN duplicate_object THEN NULL; END $$
    ''',
    // The heading on the sheet, when it should differ from the library name.
    // Null means use the name — which is every group that existed before.
    'ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS display_name_en text',
    'ALTER TABLE pos_modifier_groups ADD COLUMN IF NOT EXISTS display_name_ar text',

    // A size on offer. `price_delta_minor` stays the REGULAR price and this is
    // what the customer is charged when set — the pair a strike-through needs.
    // Strictly below, as the platform checks it: a "sale" at the full price is
    // a strike-through that saves nothing.
    //
    // Only sizes use it, and that is not checked here. It is a rule across two
    // tables, the catalogue read ignores it on an extra, and the one writer
    // drops it there — so a stray value costs nobody anything.
    //
    // The cloud bundle seeds `price_delta_minor` with what a size charges and
    // leaves this null, which stays correct: the charged price is
    // `COALESCE(discounted_price_minor, price_delta_minor)` either way.
    'ALTER TABLE pos_modifiers ADD COLUMN IF NOT EXISTS discounted_price_minor bigint',
    r'''
    DO $$ BEGIN
      ALTER TABLE pos_modifiers ADD CONSTRAINT pos_modifiers_sale_price_sane
        CHECK (discounted_price_minor IS NULL
               OR (discounted_price_minor >= 0
                   AND discounted_price_minor < price_delta_minor));
    EXCEPTION WHEN duplicate_object THEN NULL; END $$
    ''',

    // The categories a category-wide group reaches. Current shape rather than
    // history, so both sides cascade: a group or a category that goes takes
    // its links with it, as the platform's pivot does.
    '''
    CREATE TABLE IF NOT EXISTS pos_modifier_group_categories (
      group_id    bigint NOT NULL REFERENCES pos_modifier_groups(id) ON DELETE CASCADE,
      category_id bigint NOT NULL REFERENCES pos_categories(id) ON DELETE CASCADE,
      PRIMARY KEY (group_id, category_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_modifier_group_categories_category_idx
      ON pos_modifier_group_categories (category_id)
    ''',

    // **The groups that were already shared.** Before this, nothing here
    // authored a group — `attachModifierGroups` only linked existing ones —
    // so a group on two items, or on none, was shared in all but name. Left
    // inline, the item editor would treat it as that item's own and delete it
    // from under the other item the first time somebody removed it from one.
    // Marked global, it appears in the library, which is where a manager will
    // look for it. A group on exactly one item stays that item's.
    //
    // A cloud till's next bundle rewrites every group anyway, so this changes
    // nothing there that lasts.
    '''
    UPDATE pos_modifier_groups g SET is_global = true
     WHERE NOT g.is_global
       AND (SELECT count(*) FROM pos_product_modifier_groups l
             WHERE l.group_id = g.id) <> 1
    ''',

    // ── A group reaches its items through one path at a time ─────────────
    //
    // Linked one by one, through its categories, or everywhere — never two at
    // once, because the platform clears the old path when the scope changes,
    // and a till still holding the old links would offer the group on items
    // the restaurant took it off. The repository clears them first and says
    // so; these are for the writers that do not come through it.
    //
    // FOR SHARE on the group, so a link and a scope change on the same group
    // queue rather than each seeing the other's row as it was: the link waits
    // for the new scope and is refused by it, or the change waits for the
    // link and then finds it.
    r'''
    CREATE OR REPLACE FUNCTION pos_modifier_group_link_follows_scope()
      RETURNS trigger LANGUAGE plpgsql AS $fn$
    DECLARE
      g pos_modifier_groups%ROWTYPE;
    BEGIN
      SELECT * INTO g FROM pos_modifier_groups WHERE id = NEW.group_id FOR SHARE;
      -- A missing group is the foreign key's to say, and it says it better.
      IF NOT FOUND THEN
        RETURN NEW;
      END IF;

      IF TG_TABLE_NAME = 'pos_product_modifier_groups' AND g.apply_scope <> 'items' THEN
        RAISE EXCEPTION
          'option group "%" already reaches % by itself, so it cannot also be linked to one item — set it back to chosen items first, or leave the item to pick it up',
          g.name_en,
          CASE g.apply_scope WHEN 'all' THEN 'every item' ELSE 'the items in its categories' END;
      END IF;

      IF TG_TABLE_NAME = 'pos_modifier_group_categories' AND g.apply_scope <> 'categories' THEN
        RAISE EXCEPTION
          'option group "%" applies to %, not to chosen categories — set it to categories before linking one',
          g.name_en,
          CASE g.apply_scope WHEN 'all' THEN 'every item' ELSE 'chosen items' END;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_product_modifier_groups_follow_scope ON pos_product_modifier_groups',
    '''
    CREATE TRIGGER pos_product_modifier_groups_follow_scope
      BEFORE INSERT OR UPDATE ON pos_product_modifier_groups
      FOR EACH ROW
      EXECUTE FUNCTION pos_modifier_group_link_follows_scope()
    ''',
    'DROP TRIGGER IF EXISTS pos_modifier_group_categories_follow_scope ON pos_modifier_group_categories',
    '''
    CREATE TRIGGER pos_modifier_group_categories_follow_scope
      BEFORE INSERT OR UPDATE ON pos_modifier_group_categories
      FOR EACH ROW
      EXECUTE FUNCTION pos_modifier_group_link_follows_scope()
    ''',
    // And the other side: the scope cannot move while links of the old kind
    // remain. Refused rather than cleaned up here, because a trigger that
    // quietly deleted a restaurant's links is a trigger nobody would think to
    // suspect when they went missing.
    r'''
    CREATE OR REPLACE FUNCTION pos_modifier_group_scope_leaves_no_links()
      RETURNS trigger LANGUAGE plpgsql AS $fn$
    BEGIN
      IF NEW.apply_scope <> 'items' AND EXISTS (
           SELECT 1 FROM pos_product_modifier_groups WHERE group_id = NEW.id) THEN
        RAISE EXCEPTION
          'option group "%" is still linked to items one by one, so it cannot start applying to % — remove those links first; a group reaches its items through one path at a time',
          NEW.name_en, NEW.apply_scope;
      END IF;

      IF NEW.apply_scope <> 'categories' AND EXISTS (
           SELECT 1 FROM pos_modifier_group_categories WHERE group_id = NEW.id) THEN
        RAISE EXCEPTION
          'option group "%" is still linked to categories, so it cannot start applying to % — remove those links first; a group reaches its items through one path at a time',
          NEW.name_en, NEW.apply_scope;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    'DROP TRIGGER IF EXISTS pos_modifier_groups_scope_leaves_no_links ON pos_modifier_groups',
    '''
    CREATE TRIGGER pos_modifier_groups_scope_leaves_no_links
      BEFORE UPDATE ON pos_modifier_groups
      FOR EACH ROW
      WHEN (OLD.apply_scope IS DISTINCT FROM NEW.apply_scope)
      EXECUTE FUNCTION pos_modifier_group_scope_leaves_no_links()
    ''',
  ]),
  // `admin.enter` — who may open Admin Mode. The owner role holds every
  // capability (migration 13), and a key added after a role exists reaches it
  // only by a migration saying so: the seed runs for new restaurants alone.
  // Without this every existing owner is refused at their own back office.
  //
  // **Owner only.** Managers opened the back office before this; now they do
  // not until the owner gives the Manager role this key in Roles — the owner's
  // decision (12 Sep 2026), made once and deliberately rather than inherited
  // by accident.
  //
  // **46, not 44.** Admin Mode was first written as 44 on a branch that was
  // lost before it merged; by the time it was recovered, main had shipped a
  // different 44 (purchase orders) and 45 (shared option groups). Reusing a
  // shipped number would cost every branch server that already ran it this
  // migration, silently: the migrator skips a version it has recorded.
  //
  // Same shape as 13 and 15: additive union, idempotent, owner only.
  PosMigration(46, 'the owner role may enter Admin Mode', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['admin.enter']::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY['admin.enter']::text[])
    ''',
  ]),
  // `payment.remove` — taking a payment back off a bill not yet settled. It
  // had no key, so anybody at the payment screen could do it. Now it has one,
  // and the roles that did it before keep doing it: the owner (who holds
  // everything), the manager and the supervisor. A cashier reaches it through
  // a supervisor's PIN, which is the point of giving it a key.
  //
  // The seeded roles by code only, and additively. A restaurant's own roles
  // are the restaurant's to decide about in Roles — and the people on them now
  // need a supervisor for it, which is the safe direction to be wrong in.
  //
  // 47 rather than 45 for the reason 46 gives.
  PosMigration(47, 'the roles that took payments off bills keep it', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['payment.remove']::text[]))
     WHERE code IN ('owner', 'manager', 'supervisor')
       AND NOT (capabilities @> ARRAY['payment.remove']::text[])
    ''',
  ]),
  // `report.export` — taking the Reports tab or the Sales list away as an
  // Excel file (BO-11). New, so it reaches an existing owner role only by a
  // migration saying so; without this the owner of every install from before
  // it could not export, and `RolesRepository.save` would refuse to save the
  // owner role at all, because the owner must hold every capability.
  //
  // **Owner only**, as 46 is and for the same reason: nobody exported before,
  // so there is nobody to keep it for, and who else may is the owner's to
  // decide in Roles (owner decision, 14 Sep 2026).
  //
  // Same shape as 46: additive union, idempotent, owner only.
  PosMigration(48, 'the owner role may export to Excel', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['report.export']::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY['report.export']::text[])
    ''',
  ]),
  // Cloud money records need durable client ids of their own.  An order's
  // outbox cannot represent the shift that opened before it, the drawer event
  // that followed it, or a later refund; each is independently idempotent on
  // the platform.  Source rows stay the canonical local facts while this small
  // queue records their delivery state.
  PosMigration(49, 'cloud lifecycle ids and the non-order sync outbox', [
    'ALTER TABLE pos_shifts ADD COLUMN IF NOT EXISTS client_transaction_id uuid',
    'ALTER TABLE pos_shifts ADD COLUMN IF NOT EXISTS close_client_transaction_id uuid',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_shifts_client_transaction_unique
      ON pos_shifts (restaurant_id, client_transaction_id)
      WHERE client_transaction_id IS NOT NULL
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_shifts_close_client_transaction_unique
      ON pos_shifts (restaurant_id, close_client_transaction_id)
      WHERE close_client_transaction_id IS NOT NULL
    ''',
    'ALTER TABLE pos_cash_movements ADD COLUMN IF NOT EXISTS client_transaction_id uuid',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_cash_movements_client_transaction_unique
      ON pos_cash_movements (restaurant_id, client_transaction_id)
      WHERE client_transaction_id IS NOT NULL
    ''',
    // The platform assigns the real invoice.  The terminal's original invoice
    // remains immutable and locally unique, so two isolated tills can reconcile
    // without colliding when their provisional sequences overlap.
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS server_invoice_number text',
    '''
    CREATE TABLE IF NOT EXISTS pos_sync_outbox (
      id                    bigserial   PRIMARY KEY,
      restaurant_id         bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id             bigint      NOT NULL REFERENCES pos_branches(id) ON DELETE CASCADE,
      event_type            text        NOT NULL,
      source_id             bigint      NOT NULL,
      client_transaction_id uuid        NOT NULL,
      enqueued_at           timestamptz NOT NULL DEFAULT now(),
      attempts              integer     NOT NULL DEFAULT 0,
      last_attempt_at       timestamptz,
      last_error            text,
      delivered_at          timestamptz,
      quarantined_at        timestamptz,
      quarantine_code       text,
      CONSTRAINT pos_sync_outbox_event_known CHECK (event_type IN (
        'shift_open', 'shift_close', 'cash_movement', 'refund')),
      CONSTRAINT pos_sync_outbox_attempts_sane CHECK (attempts >= 0),
      CONSTRAINT pos_sync_outbox_idempotency_unique
        UNIQUE (restaurant_id, client_transaction_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_sync_outbox_pending_idx
      ON pos_sync_outbox (restaurant_id, branch_id, enqueued_at)
      WHERE delivered_at IS NULL AND quarantined_at IS NULL
    ''',
  ]),
  // The platform draws a credit note from its own `CN-` sequence when it
  // accepts a refund (POS-BE-010), exactly as it draws an invoice number when
  // it accepts a sale.  It is kept for the same reason `server_invoice_number`
  // is: it is the number an auditor asks for and the till cannot derive it.
  //
  // A separate column rather than a reuse of anything local, because the
  // refund has no local credit note series to overwrite — and if it ever gains
  // one, two offline tills will legitimately issue the same local reference,
  // which is what made the order's platform invoice a column of its own.
  PosMigration(50, 'a refund keeps the platform\'s credit note number', [
    'ALTER TABLE pos_refunds '
        'ADD COLUMN IF NOT EXISTS server_credit_note_number text',
  ]),
  // Who the food is for (POS-BE-014, owner go 27 Sep 2026). A cashier taking a
  // phone order had nowhere to put a name and a number, and a delivery ticket
  // needs both.
  //
  // **The phone is the identity**, exactly as it is on the platform: the
  // directory there keys on `restaurant_id + phone` and normalises
  // Arabic-Indic digits before it looks, so the till stores the normalised
  // form and matches on it. A second normalisation rule here would split the
  // directory the moment somebody typed ٠١٠ instead of 010.
  //
  // `platform_id` is the platform's own id, null until the customer has been
  // through the outbox. It is what lets a sale reference a customer created at
  // the counter thirty seconds ago with no connection: the order carries the
  // local row, and the drain fills the platform's id in when it lands.
  PosMigration(51, 'the counter knows who the food is for', [
    '''
    CREATE TABLE IF NOT EXISTS pos_customers (
      id                    serial PRIMARY KEY,
      restaurant_id         integer NOT NULL REFERENCES pos_restaurants(id)
                              ON DELETE CASCADE,
      platform_id           integer,
      client_transaction_id uuid NOT NULL,
      name                  text NOT NULL,
      phone                 text NOT NULL,
      email                 text,
      address               text,
      note                  text,
      created_at            timestamptz NOT NULL DEFAULT now(),
      updated_at            timestamptz NOT NULL DEFAULT now()
    )
    ''',
    // One person per number per restaurant — the platform's own constraint,
    // held locally so a till cannot create the split it would then upload.
    'CREATE UNIQUE INDEX IF NOT EXISTS pos_customers_phone_key '
        'ON pos_customers (restaurant_id, phone)',
    'CREATE UNIQUE INDEX IF NOT EXISTS pos_customers_client_key '
        'ON pos_customers (client_transaction_id)',
    // What the search box actually asks: a name fragment or the tail of a
    // number, on every keystroke, while somebody waits at the counter.
    'CREATE INDEX IF NOT EXISTS pos_customers_name_idx '
        'ON pos_customers (restaurant_id, lower(name))',
    // The sale's own reference. Nullable: most sales are to nobody in
    // particular, and requiring a customer to take money would be the worst
    // possible way to enforce a directory.
    'ALTER TABLE pos_orders '
        'ADD COLUMN IF NOT EXISTS customer_id integer '
        'REFERENCES pos_customers(id) ON DELETE SET NULL',
    // A customer created at the counter is uploaded like a shift or a refund,
    // so `customer` joins the closed set of event types the outbox will
    // accept. The constraint is what turns "something wrote a row this build
    // cannot send" into a write that fails loudly instead of a row that sits
    // in the queue forever being skipped.
    'ALTER TABLE pos_sync_outbox '
        'DROP CONSTRAINT IF EXISTS pos_sync_outbox_event_known',
    "ALTER TABLE pos_sync_outbox ADD CONSTRAINT pos_sync_outbox_event_known "
        "CHECK (event_type IN ('shift_open', 'shift_close', 'cash_movement', "
        "'refund', 'customer'))",
  ]),
  PosMigration(52, 'an opening cost is a movement that moves nothing', [
    // Setting the first cost of an item already on the shelf changes what the
    // stock is worth and not how much of it there is, so its ledger row has a
    // quantity of zero. The constraint that forbade a zero-quantity movement
    // was right for every other kind — a receipt of nothing is a mistake — and
    // is relaxed for `opening` alone, whose whole purpose this is. Relaxing a
    // CHECK admits rows the old one refused and invalidates none already
    // written, so it is safe on a live database.
    'ALTER TABLE pos_stock_movements '
        'DROP CONSTRAINT IF EXISTS pos_stock_movements_not_nothing',
    "ALTER TABLE pos_stock_movements ADD CONSTRAINT "
        "pos_stock_movements_not_nothing "
        "CHECK (quantity_milli <> 0 OR kind = 'opening')",
  ]),
  // `customers.create` — adding a customer from the order (XORD-001). The
  // payment screen's customer box let anybody add one, with no key at all.
  // Now it has one, and the roles that could keep doing it: the owner (who
  // holds everything), the manager, the supervisor and the cashier — a cashier
  // is the person at the counter taking the phone number, so withholding it
  // from them would turn a feature into a regression on the day of the update.
  //
  // The seeded roles by code only, and additively, as 47 does: a restaurant's
  // own roles are the restaurant's to decide about in Roles, and the people on
  // them can still pick a customer already on file, which needs only
  // `pos.operate`. Idempotent: a role that already holds it is left alone.
  PosMigration(53, 'the roles that added customers at the counter keep it', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['customers.create']::text[]))
     WHERE code IN ('owner', 'manager', 'supervisor', 'cashier')
       AND NOT (capabilities @> ARRAY['customers.create']::text[])
    ''',
  ]),
  PosMigration(54, 'a terminal is the machine, registered once', [
    // The hand-registration path inserted a row with a fresh id on every call,
    // so a wizard that was retried, killed or reset spent one `max_terminals`
    // seat per attempt — and a child's seat check counts these rows. The id
    // each installation already mints once (`TerminalProfile.installationId`,
    // the one the licence fingerprint hashes) is now kept on its row, and is
    // unique per restaurant, so `registerManually` can upsert on it.
    //
    // Nullable, and the index partial, so every row already written stays
    // valid untouched. A till registered before this has no id here, so if it
    // registers again it gets a keyed row beside its old one — one duplicate,
    // once, and never another. Not backfilled by matching names: two tills on
    // a branch may share one, and guessing would hand one machine another's
    // terminal id and put two tills' sales under one name.
    //
    // No grant: the till already holds table-wide SELECT, INSERT and UPDATE on
    // `pos_terminals`, which covers a new column and the ON CONFLICT upsert.
    'ALTER TABLE pos_terminals ADD COLUMN IF NOT EXISTS install_id text',
    'CREATE UNIQUE INDEX IF NOT EXISTS pos_terminals_install_id_unique '
        'ON pos_terminals (restaurant_id, install_id) '
        'WHERE install_id IS NOT NULL',
  ]),
  PosMigration(55, 'admin mode asks for a password', [
    // ADR-006b slice D, as the owner narrowed it: a password for Admin Mode
    // only. Cashiers keep their PIN at every other door, so `pin_salt` and
    // `pin_hash` are not touched — four writers fill them, and POS-BE-024
    // owns what they mean on a cloud till.
    //
    // A new column, nullable: NULL is "has not set one yet", which is every
    // row on the day this runs. That person opens Admin Mode with their PIN
    // once and is made to choose a password before it opens. One text column
    // in the format `PasswordHash` writes — scheme, iterations, salt, key —
    // so the work factor can be raised later without a second migration.
    //
    // No grant. The till already holds table-wide SELECT on `pos_staff`,
    // which is what the Dart-side check reads the hash with until slice E
    // moves it behind a function; the administrator holds table-wide
    // SELECT, INSERT, UPDATE, which is what Management writes it with. The
    // offline till's REVOKE of INSERT/UPDATE on `pos_staff` covers the new
    // columns too, so a stolen till credential cannot set anybody's password.
    'ALTER TABLE pos_staff ADD COLUMN IF NOT EXISTS password_hash text',
    'ALTER TABLE pos_staff ADD COLUMN IF NOT EXISTS password_set_at timestamptz',
    // The shape, held where every writer meets it. Without this the column
    // takes anything — a plaintext typed at a psql prompt by somebody trying
    // to help, which the till would then refuse to match and nobody would
    // know why. The iteration floor is the same: a row hashed with ten
    // rounds is a password in all but name. The regex bounds the count to
    // nine digits before the cast, so the cast cannot overflow, and CASE is
    // what makes the order certain — AND does not promise to short-circuit.
    'ALTER TABLE pos_staff DROP CONSTRAINT IF EXISTS pos_staff_password_hash_shape',
    r"ALTER TABLE pos_staff ADD CONSTRAINT pos_staff_password_hash_shape CHECK ("
        r"password_hash IS NULL OR CASE "
        r"WHEN password_hash ~ '^pbkdf2-sha256\$[0-9]{1,9}\$[A-Za-z0-9+/]+={0,2}\$[A-Za-z0-9+/]+={0,2}$' "
        r"THEN split_part(password_hash, '$', 2)::integer >= 600000 "
        r"ELSE false END)",
    // A hash and the moment it was set travel together: clearing one and not
    // the other would leave the staff pane saying "set on 3 May" about a
    // password that is not there.
    'ALTER TABLE pos_staff DROP CONSTRAINT IF EXISTS pos_staff_password_set_together',
    'ALTER TABLE pos_staff ADD CONSTRAINT pos_staff_password_set_together '
        'CHECK ((password_hash IS NULL) = (password_set_at IS NULL))',
  ]),
  // `pos.settings.order_types.manage` — choosing which order types are sold
  // (XORD-002). That pane used to answer to `settings.manage`, so the people who
  // could do it before are exactly the roles holding that key: every one of them
  // gets the new key, the seeded roles AND a restaurant's own. Keyed on the
  // capability rather than on the role code for that reason — a custom role
  // that managed settings must not lose the order-types switch on the day of
  // the update.
  //
  // Additive and idempotent: a role that already holds it is left alone, and
  // nothing is removed from anybody.
  //
  // 56, not 54: main shipped 54 (terminal identity) and 55 (Admin Mode password)
  // while this was in progress, and the migrator silently skips a version it has
  // already recorded.
  PosMigration(56, 'whoever managed settings may choose the order types', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['pos.settings.order_types.manage']::text[]))
     WHERE capabilities @> ARRAY['settings.manage']::text[]
       AND NOT (capabilities @> ARRAY['pos.settings.order_types.manage']::text[])
    ''',
    // …and a person granted `settings.manage` directly, beside their role.
    '''
    UPDATE pos_staff
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['pos.settings.order_types.manage']::text[]))
     WHERE capabilities @> ARRAY['settings.manage']::text[]
       AND NOT (capabilities @> ARRAY['pos.settings.order_types.manage']::text[])
    ''',
  ]),
  // `content_languages` — which languages the menu is written in (XORD-005).
  // Three values; the default is `both`, which is exactly how every till behaves
  // today, so adding the column changes nothing until somebody chooses.
  // Additive: a defaulted column on a table of a handful of rows, no rewrite
  // worth the name, and no read of it is required for the old build to run.
  PosMigration(
    57,
    'the restaurant says which languages its menu is written in',
    [
      '''
    ALTER TABLE pos_restaurants
      ADD COLUMN IF NOT EXISTS content_languages text NOT NULL DEFAULT 'both'
    ''',
      'ALTER TABLE pos_restaurants '
          'DROP CONSTRAINT IF EXISTS pos_restaurants_content_languages_known',
      "ALTER TABLE pos_restaurants ADD CONSTRAINT "
          "pos_restaurants_content_languages_known "
          "CHECK (content_languages IN ('ar', 'en', 'both'))",
    ],
  ),
  // The business logo (XORD-021), kept on the restaurant row.
  //
  // The IMAGE, not a link: a link dies the moment the till is offline, and the
  // start screen must not depend on a server it cannot reach. The branch
  // database is shared by every till on the LAN, so one copy serves them all.
  //
  //   logo_bytes / logo_mime   the image and what it really is
  //   logo_source              'local' (chosen in this till's back office) or
  //                            'platform' (downloaded because the bundle named it)
  //   logo_remote_url          what the platform last SAID the logo is
  //   logo_fetched_url         the URL the stored bytes came from
  //
  // The last two are separate on purpose: the bundle is seeded inside a
  // transaction that must not wait on the network, so the seeder records what
  // the platform wants and a later step fetches it. A fetch that fails leaves
  // the old logo in place and the difference between the two columns is what
  // says "still to fetch".
  //
  // Additive: every column nullable and nothing reads them until the new build
  // runs, so the previous build is unaffected. The till role already holds
  // INSERT and UPDATE on the table (`local_bootstrap`), which covers new
  // columns. The checks keep a half-written row from existing: bytes always
  // come with a type and a source, and the source is one of the two.
  PosMigration(58, 'the restaurant keeps its logo on the till', [
    'ALTER TABLE pos_restaurants ADD COLUMN IF NOT EXISTS logo_bytes bytea',
    'ALTER TABLE pos_restaurants ADD COLUMN IF NOT EXISTS logo_mime text',
    'ALTER TABLE pos_restaurants ADD COLUMN IF NOT EXISTS logo_source text',
    'ALTER TABLE pos_restaurants ADD COLUMN IF NOT EXISTS logo_remote_url text',
    'ALTER TABLE pos_restaurants ADD COLUMN IF NOT EXISTS logo_fetched_url text',
    'ALTER TABLE pos_restaurants '
        'ADD COLUMN IF NOT EXISTS logo_updated_at timestamptz',
    'ALTER TABLE pos_restaurants DROP CONSTRAINT IF EXISTS pos_restaurants_logo_whole',
    "ALTER TABLE pos_restaurants ADD CONSTRAINT pos_restaurants_logo_whole "
        "CHECK ((logo_bytes IS NULL) = (logo_mime IS NULL) "
        "AND (logo_bytes IS NULL) = (logo_source IS NULL))",
    'ALTER TABLE pos_restaurants DROP CONSTRAINT IF EXISTS pos_restaurants_logo_known',
    "ALTER TABLE pos_restaurants ADD CONSTRAINT pos_restaurants_logo_known "
        "CHECK (logo_mime IS NULL OR logo_mime IN "
        "('image/png', 'image/jpeg', 'image/webp'))",
  ]),
  // `business.branding.manage` — the owner keeps authority over the logo
  // (XORD-021). Seeded to the owner role only, by code: the logo is the face of
  // the restaurant, and anybody else is given the key in Roles. The owner role
  // must hold every capability (the role editor refuses to save one that does
  // not), so an install that predates the key needs this row for the owner to
  // be able to save their own role at all. Idempotent.
  PosMigration(59, 'the owner holds the branding key', [
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['business.branding.manage']::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY['business.branding.manage']::text[])
    ''',
  ]),
  // Financial accounts (XORD-015, stage 1): the places the business keeps its
  // money — a cash drawer, a bank account, an e-wallet — and which one each
  // payment method pays into, per branch. Nothing is posted to an account yet:
  // payments, refunds and the cash-up are untouched.
  //
  // On a cloud till the platform authors both tables and the seeder writes them
  // from the bundle's `money` block, with the platform's account id kept as the
  // primary key (like branches and products). On an offline till the owner
  // authors them here, and they never leave the machine.
  //
  // **Accounts are retired, never deleted**: stage 2 will name an account on a
  // payment, and a payment has to keep a row to point at. `branch_id` is NULL
  // for an account the whole business shares; it has no ON DELETE action, so a
  // removed branch cannot quietly turn its drawer into a shared account.
  // `currency` is NULL on an offline till — this database has no restaurant
  // currency to read it from — and the platform's value on a cloud one; it is
  // shown, not compared.
  //
  // The default is one row per (payment method, branch). `branch_key` is the
  // branch id as a NON-null number, 0 meaning "the whole business", because a
  // UNIQUE over a nullable column lets duplicate NULLs in. `tender_type_id` is
  // the LOCAL payment-method id (the seeder translates the platform's).
  PosMigration(60, 'financial accounts and the account a payment method pays into', [
    '''
    CREATE TABLE IF NOT EXISTS pos_financial_accounts (
      id              bigserial   PRIMARY KEY,
      restaurant_id   bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      branch_id       bigint      REFERENCES pos_branches(id),
      name            text        NOT NULL,
      kind            text        NOT NULL,
      currency        text,
      reference_label text,
      is_active       boolean     NOT NULL DEFAULT true,
      sort_order      integer     NOT NULL DEFAULT 0,
      created_at      timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_financial_accounts_kind_known CHECK (
        kind IN ('cash', 'bank', 'wallet')
      ),
      CONSTRAINT pos_financial_accounts_name_present CHECK (btrim(name) <> '')
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_financial_accounts_restaurant_idx
      ON pos_financial_accounts (restaurant_id, branch_id)
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_tender_account_defaults (
      id                   bigserial   PRIMARY KEY,
      restaurant_id        bigint      NOT NULL REFERENCES pos_restaurants(id) ON DELETE CASCADE,
      tender_type_id       bigint      NOT NULL REFERENCES pos_tender_types(id) ON DELETE CASCADE,
      branch_id            bigint      REFERENCES pos_branches(id),
      branch_key           bigint      NOT NULL DEFAULT 0,
      financial_account_id bigint      NOT NULL REFERENCES pos_financial_accounts(id),
      created_at           timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_tender_account_defaults_unique UNIQUE (tender_type_id, branch_key),
      CONSTRAINT pos_tender_account_defaults_key_matches CHECK (
        branch_key = COALESCE(branch_id, 0)
      )
    )
    ''',
    // `finance.accounts` — the owner manages the accounts, and everyone else is
    // given the key in Roles (same shape as migrations 56 and 59). The owner role
    // must hold every capability, so an install that predates the key needs this
    // row for the owner to be able to save their own role at all. Idempotent.
    '''
    UPDATE pos_roles
       SET capabilities = ARRAY(
             SELECT DISTINCT unnest(
               capabilities || ARRAY['finance.accounts']::text[]))
     WHERE code = 'owner'
       AND NOT (capabilities @> ARRAY['finance.accounts']::text[])
    ''',
  ]),
  // A table need not say how many it seats. The platform already allows it
  // (`seats_count` is nullable there), a food truck's or a cloud kitchen's
  // "table" is a pickup spot with no size, and the till used to invent a 2 for
  // it. Dropping NOT NULL is metadata-only in PostgreSQL (no rewrite, no scan,
  // a momentary lock); the `seats > 0` CHECK stays and passes for NULL, so a
  // stated number is still positive. Idempotent: DROP NOT NULL on a nullable
  // column is a no-op.
  PosMigration(61, 'a table need not say how many it seats', [
    'ALTER TABLE pos_dining_tables ALTER COLUMN seats DROP NOT NULL',
  ]),
  // `pos_staff` becomes `pos_users`, and everything named after it follows:
  // the two per-person tables, the `staff_id` / `actor_staff_id` columns, the
  // id sequence, auto-named constraints, and the three owner-guard triggers.
  //
  // **A rename, not a copy.** Every row, foreign key, index, grant and
  // sequence value is kept, because `ALTER ... RENAME` only changes a name in
  // the catalogue: no rewrite, no scan, an ACCESS EXCLUSIVE lock held for the
  // length of one catalogue update. The whole migration is one transaction
  // (see `PosMigrator`), so a failure leaves the old names in place.
  //
  // **What does not follow, on purpose:**
  //  * `staff.manage` and every other capability code: they are rows in
  //    `pos_roles` and strings in the platform's role bundle.
  //  * `pos_permission_limits.subject_type = 'staff'`: a stored value, and a
  //    discriminator the platform may mirror.
  //  * JSON keys inside `pos_parked_tickets.payload` (`staff_id`,
  //    `by_staff_id`): documents written by older builds that a newer till
  //    must still read.
  //
  // **Rollout.** A till on an older binary against a database that has run
  // this fails on its first query: `pos_staff` no longer exists. Upgrade every
  // till on the branch together, and migrate through the newer binary first —
  // the same constraint every migration here carries, only louder.
  PosMigration(62, 'pos_staff becomes pos_users', [
    'ALTER TABLE pos_staff RENAME TO pos_users',
    'ALTER TABLE pos_staff_roles RENAME TO pos_user_roles',
    'ALTER TABLE pos_staff_permission_overrides '
        'RENAME TO pos_user_permission_overrides',
    'ALTER SEQUENCE pos_staff_id_seq RENAME TO pos_users_id_seq',

    'ALTER TABLE pos_user_roles RENAME COLUMN staff_id TO user_id',
    'ALTER TABLE pos_user_permission_overrides '
        'RENAME COLUMN staff_id TO user_id',
    'ALTER TABLE pos_cash_movements RENAME COLUMN staff_id TO user_id',
    'ALTER TABLE pos_order_line_events RENAME COLUMN staff_id TO user_id',
    'ALTER TABLE pos_audit_events '
        'RENAME COLUMN actor_staff_id TO actor_user_id',

    // Constraint and index names the database generated (or that this file
    // chose) with `staff` in them. Looked up rather than listed, because the
    // auto-generated ones (`pos_staff_pkey`, `..._staff_id_fkey`) depend on
    // what the table was created with and a name that is not there must not
    // fail the migration. A primary key or unique constraint carries its index
    // with it.
    r'''
    DO $rename$
    DECLARE
      c record;
      renamed text;
    BEGIN
      FOR c IN
        SELECT con.conrelid::regclass::text AS tbl, con.conname
          FROM pg_constraint con
         WHERE con.conrelid IN (
                 'pos_users'::regclass,
                 'pos_user_roles'::regclass,
                 'pos_user_permission_overrides'::regclass,
                 'pos_cash_movements'::regclass,
                 'pos_order_line_events'::regclass)
           AND con.conname LIKE '%staff%'
      LOOP
        renamed := replace(replace(replace(replace(replace(c.conname,
          'pos_staff_roles', 'pos_user_roles'),
          'pos_staff_permission_overrides', 'pos_user_permission_overrides'),
          'pos_staff_overrides', 'pos_user_overrides'),
          'staff_id', 'user_id'),
          'pos_staff', 'pos_users');
        EXECUTE format('ALTER TABLE %s RENAME CONSTRAINT %I TO %I',
                       c.tbl, c.conname, renamed);
      END LOOP;
    END $rename$
    ''',

    // The trigger functions name the table and the column inside their bodies,
    // which PostgreSQL resolves when they run, not when they are created — so
    // after the renames above they would fail on the next write to `pos_users`.
    // Renamed and re-created here with the new names; the triggers follow their
    // function by OID and need only a new name of their own. Bodies are
    // otherwise exactly migration 42's.
    'ALTER FUNCTION pos_staff_one_owner() RENAME TO pos_users_one_owner',
    'ALTER FUNCTION pos_staff_roles_not_owner() '
        'RENAME TO pos_user_roles_not_owner',
    'ALTER FUNCTION pos_staff_overrides_not_owner() '
        'RENAME TO pos_user_overrides_not_owner',
    'ALTER TRIGGER pos_staff_one_owner_insert ON pos_users '
        'RENAME TO pos_users_one_owner_insert',
    'ALTER TRIGGER pos_staff_one_owner_update ON pos_users '
        'RENAME TO pos_users_one_owner_update',
    'ALTER TRIGGER pos_staff_roles_no_owner ON pos_user_roles '
        'RENAME TO pos_user_roles_no_owner',
    'ALTER TRIGGER pos_staff_overrides_no_owner '
        'ON pos_user_permission_overrides '
        'RENAME TO pos_user_overrides_no_owner',
    r'''
    CREATE OR REPLACE FUNCTION pos_users_one_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      owner_role bigint;
      incumbent  text;
    BEGIN
      IF NEW.role_id IS NULL THEN
        RETURN NEW;
      END IF;

      SELECT id INTO owner_role FROM pos_roles
       WHERE id = NEW.role_id AND code = 'owner'
         FOR NO KEY UPDATE;
      IF owner_role IS NULL THEN
        RETURN NEW;
      END IF;

      IF TG_OP = 'UPDATE' AND OLD.role_id IS DISTINCT FROM NEW.role_id AND (
           EXISTS (SELECT 1 FROM pos_user_roles WHERE user_id = NEW.id)
        OR EXISTS (SELECT 1 FROM pos_user_permission_overrides
                    WHERE user_id = NEW.id)) THEN
        RAISE EXCEPTION
          '% still has extra roles or permission exceptions — clear them before making them the owner, who holds every permission already',
          NEW.name;
      END IF;

      IF NOT NEW.is_active THEN
        RETURN NEW;
      END IF;

      SELECT name INTO incumbent FROM pos_users
       WHERE restaurant_id = NEW.restaurant_id
         AND role_id = owner_role
         AND is_active
         AND id <> NEW.id
         AND NOT (TG_OP = 'INSERT' AND coalesce(username = NEW.username, false))
       ORDER BY id
       LIMIT 1;

      IF incumbent IS NOT NULL THEN
        RAISE EXCEPTION
          '% is already the owner of this restaurant, and a restaurant has one — disable % first, then appoint the new owner',
          incumbent, incumbent;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    r'''
    CREATE OR REPLACE FUNCTION pos_user_roles_not_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      holder text;
    BEGIN
      IF EXISTS (SELECT 1 FROM pos_roles WHERE id = NEW.role_id AND code = 'owner') THEN
        RAISE EXCEPTION
          'the owner role cannot be an extra role — to make somebody the owner, set it as their role (pos_users.role_id), after disabling the current owner';
      END IF;

      SELECT s.name INTO holder FROM pos_users s
        JOIN pos_roles r ON r.id = s.role_id
       WHERE s.id = NEW.user_id AND r.code = 'owner'
         FOR SHARE OF s;
      IF holder IS NOT NULL THEN
        RAISE EXCEPTION
          '% is the owner and already holds every permission, so the owner is given no extra roles',
          holder;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
    r'''
    CREATE OR REPLACE FUNCTION pos_user_overrides_not_owner()
      RETURNS trigger LANGUAGE plpgsql
      SECURITY DEFINER SET search_path = public AS $fn$
    DECLARE
      holder text;
    BEGIN
      SELECT s.name INTO holder FROM pos_users s
        JOIN pos_roles r ON r.id = s.role_id
       WHERE s.id = NEW.user_id AND r.code = 'owner'
         FOR SHARE OF s;
      IF holder IS NOT NULL THEN
        RAISE EXCEPTION
          '% is the owner — a permission exception on the owner means nothing if it allows and locks the restaurant out if it denies, so there is nothing to set here',
          holder;
      END IF;

      RETURN NEW;
    END $fn$
    ''',
  ]),
  // A table's open check carries a version, so two tills on one branch cannot
  // silently replace each other's check (XORD-044). Before this the seated
  // upsert overwrote the row on `(restaurant_id, table_id)` with no check at
  // all: a till whose floor still showed T3 free put its own ticket over the
  // one another till had sent to the kitchen. The till's save moves it on
  // (`PostgresParkedTickets.save`); no till older than this exists in a
  // restaurant, so there is no blind writer to guard against.
  //
  // **Cost.** `ADD COLUMN ... NOT NULL DEFAULT 0` with a constant default is a
  // catalogue change on PostgreSQL 11 and later: no table rewrite.
  PosMigration(63, 'a table\'s open check carries a version', [
    '''
    ALTER TABLE pos_parked_tickets
      ADD COLUMN IF NOT EXISTS version integer NOT NULL DEFAULT 0
    ''',
  ]),
  // `pos_restaurants` becomes `pos_businesses`, and everything named after it
  // follows: every `restaurant_id` column, the id sequence, constraint, index
  // and trigger names, the bodies of the functions that name them, and the
  // settings scope `'restaurant'` (owner, 2026-11-07: Xorder serves cafés, food
  // trucks and cloud kitchens as well, so the code and the schema say
  // "business").
  //
  // **A rename, not a copy**, exactly as migration 62: every row, key, grant
  // and sequence value is kept; `ALTER ... RENAME` changes only a name in the
  // catalogue. One transaction (see `PosMigrator`), so a failure leaves the old
  // names in place. Looked up rather than listed, so a name an older database
  // never had does not fail the migration.
  //
  // **What does not follow, on purpose:** the platform's wire fields
  // (`restaurant`, `restaurant_id` in the cloud API and bootstrap bundle) and
  // the role code `restaurant_manager`, which the platform also sends — both
  // are the cloud's to rename, mapped in `lib/data/cloud/`.
  //
  // **Rollout.** As 62: a till on an older binary fails on its first query
  // once this has run. Upgrade every till on the branch together.
  PosMigration(64, 'pos_restaurants becomes pos_businesses', [
    'ALTER TABLE pos_restaurants RENAME TO pos_businesses',
    'ALTER SEQUENCE pos_restaurants_id_seq RENAME TO pos_businesses_id_seq',
    r'''
    DO $rename$
    DECLARE
      c record;
    BEGIN
      FOR c IN
        SELECT table_name FROM information_schema.columns
         WHERE table_schema = 'public' AND column_name = 'restaurant_id'
      LOOP
        EXECUTE format('ALTER TABLE %I RENAME COLUMN restaurant_id TO business_id',
                       c.table_name);
      END LOOP;

      -- Constraints first: a primary key or unique constraint carries its
      -- index with it, so the index loop below finds only the free-standing.
      FOR c IN
        SELECT con.conrelid::regclass::text AS tbl, con.conname
          FROM pg_constraint con
          JOIN pg_namespace n ON n.oid = con.connamespace
         WHERE n.nspname = 'public' AND con.conname LIKE '%restaurant%'
      LOOP
        EXECUTE format('ALTER TABLE %s RENAME CONSTRAINT %I TO %I', c.tbl,
          c.conname,
          replace(replace(c.conname, 'pos_restaurants', 'pos_businesses'),
                  'restaurant', 'business'));
      END LOOP;

      FOR c IN
        SELECT cl.relname
          FROM pg_class cl
          JOIN pg_namespace n ON n.oid = cl.relnamespace
         WHERE n.nspname = 'public' AND cl.relkind = 'i'
           AND cl.relname LIKE '%restaurant%'
      LOOP
        EXECUTE format('ALTER INDEX %I RENAME TO %I', c.relname,
          replace(replace(c.relname, 'pos_restaurants', 'pos_businesses'),
                  'restaurant', 'business'));
      END LOOP;

      FOR c IN
        SELECT t.tgname, t.tgrelid::regclass::text AS tbl
          FROM pg_trigger t
         WHERE NOT t.tgisinternal AND t.tgname LIKE '%restaurant%'
      LOOP
        EXECUTE format('ALTER TRIGGER %I ON %s RENAME TO %I', c.tgname, c.tbl,
          replace(replace(c.tgname, 'pos_restaurants', 'pos_businesses'),
                  'restaurant', 'business'));
      END LOOP;

      -- Function bodies are resolved when they run, not when they are made,
      -- so each one that names the old table or column would fail on its next
      -- call. Re-created from its own definition with the new table and column
      -- names only: a parameter called `restaurant` (pos_seed_units) cannot be
      -- renamed by CREATE OR REPLACE, and it is nobody's business outside the
      -- function, so the bare word is left alone.
      FOR c IN
        SELECT p.oid
          FROM pg_proc p
          JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public'
           AND (p.prosrc LIKE '%pos_restaurants%'
                OR p.prosrc LIKE '%restaurant_id%')
      LOOP
        EXECUTE replace(replace(pg_get_functiondef(c.oid),
          'pos_restaurants', 'pos_businesses'),
          'restaurant_id', 'business_id');
      END LOOP;
    END $rename$
    ''',
    // The settings scope is a stored value, guarded by two CHECKs (migration
    // 14) that name it.
    'ALTER TABLE pos_settings DROP CONSTRAINT IF EXISTS pos_settings_scope_known',
    'ALTER TABLE pos_settings '
        'DROP CONSTRAINT IF EXISTS pos_settings_scope_id_present',
    "UPDATE pos_settings SET scope = 'business' WHERE scope = 'restaurant'",
    "ALTER TABLE pos_settings ADD CONSTRAINT pos_settings_scope_known "
        "CHECK (scope IN ('business', 'branch', 'terminal'))",
    "ALTER TABLE pos_settings ADD CONSTRAINT pos_settings_scope_id_present "
        "CHECK ((scope = 'business' AND scope_id = '') "
        "OR (scope <> 'business' AND scope_id <> ''))",
  ]),
  // Waiter handhelds paired with the till that holds the tables (waiter-app,
  // WA1). A device keeps a token; the till keeps only its SHA-256, so the
  // table can be read without handing anyone a working token. Revoking stamps
  // `revoked_at` and leaves the row: who took orders on what is history.
  //
  // Additive: a new table, nothing else touched. The SQLite counterpart is in
  // `sqliteUpgrades` (a cloud till hosts handhelds too).
  PosMigration(65, 'waiter handhelds paired with this till', [
    '''
    CREATE TABLE IF NOT EXISTS pos_waiter_devices (
      id           bigserial   PRIMARY KEY,
      business_id  bigint      NOT NULL REFERENCES pos_businesses(id) ON DELETE CASCADE,
      branch_id    bigint      REFERENCES pos_branches(id),
      name         text        NOT NULL,
      token_hash   text        NOT NULL,
      paired_at    timestamptz NOT NULL DEFAULT now(),
      last_seen_at timestamptz,
      revoked_at   timestamptz,
      CONSTRAINT pos_waiter_devices_token_unique UNIQUE (token_hash),
      CONSTRAINT pos_waiter_devices_name_present CHECK (btrim(name) <> '')
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_waiter_devices_business_idx
      ON pos_waiter_devices (business_id, branch_id)
    ''',
  ]),
  // A waiter's working shifts, clocked on the handheld (waiter shift clock).
  // A waiter must have one open to work tables; finishing stamps `ended_at`.
  // One open shift per person, held by a partial unique index, so two
  // handhelds starting at once cannot open two. Rows are never deleted: the
  // back office reads them as the time record.
  //
  // Additive: a new table. The SQLite counterpart is in `sqliteUpgrades`.
  PosMigration(66, 'waiter shifts clocked on the handheld', [
    '''
    CREATE TABLE IF NOT EXISTS pos_waiter_shifts (
      id                bigserial   PRIMARY KEY,
      business_id       bigint      NOT NULL REFERENCES pos_businesses(id) ON DELETE CASCADE,
      branch_id         bigint      REFERENCES pos_branches(id),
      user_id           bigint      NOT NULL REFERENCES pos_users(id),
      started_device_id bigint      REFERENCES pos_waiter_devices(id),
      ended_device_id   bigint      REFERENCES pos_waiter_devices(id),
      started_at        timestamptz NOT NULL DEFAULT now(),
      ended_at          timestamptz,
      CONSTRAINT pos_waiter_shifts_ends_after_start CHECK (ended_at IS NULL OR ended_at >= started_at)
    )
    ''',
    '''
    CREATE UNIQUE INDEX IF NOT EXISTS pos_waiter_shifts_one_open
      ON pos_waiter_shifts (user_id) WHERE ended_at IS NULL
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_waiter_shifts_business_idx
      ON pos_waiter_shifts (business_id, branch_id, started_at)
    ''',
  ]),
  // One item's own price for one size of a shared library size group
  // (POS-BE-037, library-size-item-prices). The platform's library group keeps
  // one price per size; an item linking it may sell a size at its own price or
  // not at all. A row exists only where the item differs. `price_delta_minor`
  // is the CHARGED figure, as on `pos_modifiers` for a size cloud-seeded from
  // the bundle (sale price when there is one).
  //
  // Seeded from the bundle, never authored on the till, and gone with its
  // product or size (cascade), so the seeder's wipe-and-reload needs no DELETE
  // of its own. Additive: a new table. The SQLite counterpart is in
  // `sqliteUpgrades`; the grants are in `LocalBootstrap.tillGrants`.
  PosMigration(67, 'per-item prices for library sizes', [
    '''
    CREATE TABLE IF NOT EXISTS pos_product_modifier_prices (
      product_id        bigint  NOT NULL REFERENCES pos_products(id) ON DELETE CASCADE,
      modifier_id       bigint  NOT NULL REFERENCES pos_modifiers(id) ON DELETE CASCADE,
      price_delta_minor bigint  NOT NULL,
      is_offered        boolean NOT NULL DEFAULT true,
      PRIMARY KEY (product_id, modifier_id),
      CONSTRAINT pos_product_modifier_prices_price_sane CHECK (price_delta_minor >= 0)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_product_modifier_prices_modifier_idx
      ON pos_product_modifier_prices (modifier_id)
    ''',
  ]),
  // The business's preferred language (receipt-omits-line-options): the one
  // its slips print in, whatever the cashier's screen is set to. A cloud till
  // copies the platform's `default_language` here from every bundle; `content_
  // languages` alone cannot say it, because a bilingual business is `both`.
  // Nullable and unchecked by old builds: NULL is "not said", which keeps
  // today's behaviour (the slip follows the screen). Additive, no rewrite.
  PosMigration(68, 'the business says which language its slips print in', [
    '''
    ALTER TABLE pos_businesses
      ADD COLUMN IF NOT EXISTS default_language text
    ''',
    'ALTER TABLE pos_businesses '
        'DROP CONSTRAINT IF EXISTS pos_businesses_default_language_known',
    "ALTER TABLE pos_businesses ADD CONSTRAINT "
        "pos_businesses_default_language_known "
        "CHECK (default_language IS NULL OR default_language IN ('ar', 'en'))",
  ]),
  // The count of orders in a trading day (XORD-036): 1, 2, 3 ... for the order
  // a cashier calls out. It is **not** the invoice number — that one is the
  // legal and tax number, unique per branch and year, and stays exactly as it
  // is. This one is shared by every till of the branch, restarts at 1 with the
  // trading day, and is printed beside the invoice number.
  //
  // **A trigger, for the reason migration 35 gave.** The trading day of an order
  // is chosen by the database (`pos_stamp_business_day`), so the number has to
  // be taken from that same day; and there are two order inserts, a sale and a
  // void, with a third one always possible.
  //
  // **Order of triggers.** PostgreSQL fires BEFORE triggers in name order, so
  // `pos_orders_business_day` (which fills `business_day_id`) runs before
  // `pos_orders_number`, which reads it. A test pins that.
  //
  // **The upsert is the lock.** Two tills settling at the same instant queue on
  // the day's counter row and get consecutive numbers. Voided orders keep their
  // number. An order outside any trading day keeps NULL, never an invented one.
  // A sale that loses the idempotency race (`ON CONFLICT DO NOTHING`) has spent
  // a number: a gap, tolerated for the invoice number in the same way.
  //
  // Additive: a nullable column with no default (no table rewrite) and a new
  // table. Old orders keep NULL. An older build against a migrated database
  // still works; a newer build against an unmigrated one does not, so every
  // till of a branch runs the new build before this is applied. The till role
  // is granted the counter table (`LocalBootstrap.tillGrants`). A cloud till's
  // SQLite file gets the same through `sqliteUpgrades[69]`.
  //
  // First written as migration 63 on 2026-10-28 (`09b47ec6`), never shipped;
  // 63 went to XORD-044, so this is 69.
  PosMigration(69, 'the count of orders in a trading day, shared by every till', [
    '''
    CREATE TABLE IF NOT EXISTS pos_order_day_counters (
      business_day_id bigint  PRIMARY KEY
        REFERENCES pos_business_days(id) ON DELETE CASCADE,
      last_value      integer NOT NULL DEFAULT 0,
      CONSTRAINT pos_order_day_counters_sane CHECK (last_value >= 0)
    )
    ''',
    'ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS day_order_number integer',
    '''
    CREATE OR REPLACE FUNCTION pos_stamp_day_order_number() RETURNS trigger
    LANGUAGE plpgsql AS '
    BEGIN
      IF NEW.day_order_number IS NULL AND NEW.business_day_id IS NOT NULL THEN
        INSERT INTO pos_order_day_counters (business_day_id, last_value)
        VALUES (NEW.business_day_id, 1)
        ON CONFLICT (business_day_id)
        DO UPDATE SET last_value = pos_order_day_counters.last_value + 1
        RETURNING last_value INTO NEW.day_order_number;
      END IF;
      RETURN NEW;
    END
    '
    ''',
    'DROP TRIGGER IF EXISTS pos_orders_number ON pos_orders',
    '''
    CREATE TRIGGER pos_orders_number BEFORE INSERT ON pos_orders
      FOR EACH ROW EXECUTE FUNCTION pos_stamp_day_order_number()
    ''',
  ]),
  // XORD-107: a bill closed at 0.00 — a "free bill" — says who allowed it, why
  // and who ate it, and the shift report counts them (owner, 2026-12-14).
  //
  // A table of its own, one row per order, rather than columns on pos_orders:
  // one sale in a thousand is a free bill, and nine nullable columns on every
  // order — each needing the till's column-scoped UPDATE grant reconsidered —
  // would be the wrong price for it. The reason list gets a scope of its own,
  // rewritten into the CHECK as migration 31 did for `invoice_void`.
  //
  // A cloud till's SQLite file gets the same through `sqliteUpgrades[70]`.
  PosMigration(70, 'a bill given away says who allowed it, why and who ate it', [
    '''
    ALTER TABLE pos_reason_codes
      DROP CONSTRAINT IF EXISTS pos_reason_codes_scope_known
    ''',
    '''
    ALTER TABLE pos_reason_codes
      ADD CONSTRAINT pos_reason_codes_scope_known CHECK (scope IN (
        'void','refund','discount','price_override',
        'pay_in','pay_out','waste','adjustment',
        'invoice_void','payment_void','free_bill'))
    ''',
    // Seeded for every business that already exists, and only where it has
    // none — `seedReasonCodes` runs at setup, so without this an existing
    // install would offer an empty, required list and a bill nobody can close.
    '''
    INSERT INTO pos_reason_codes (business_id, scope, code, name_en, name_ar, requires_note, sort_order)
    SELECT b.id, v.scope, v.code, v.name_en, v.name_ar, v.requires_note, v.sort_order
      FROM pos_businesses b
     CROSS JOIN (VALUES
       ('free_bill', 'staff_meal',  'Staff meal',                  'وجبة موظفين',          false, 1),
       ('free_bill', 'complaint',   'Complaint compensation',      'تعويض عن شكوى',        false, 2),
       ('free_bill', 'owner_guest', 'Owner or guest of the house', 'المالك أو ضيف المحل',  false, 3),
       ('free_bill', 'promotion',   'Promotion',                   'عرض ترويجي',           false, 4)
     ) AS v(scope, code, name_en, name_ar, requires_note, sort_order)
     WHERE NOT EXISTS (
       SELECT 1 FROM pos_reason_codes existing
        WHERE existing.business_id = b.id AND existing.scope = 'free_bill')
    ''',
    '''
    CREATE TABLE IF NOT EXISTS pos_order_free_bills (
      order_id          bigint      PRIMARY KEY
        REFERENCES pos_orders(id) ON DELETE CASCADE,
      business_id       bigint      NOT NULL
        REFERENCES pos_businesses(id) ON DELETE CASCADE,
      approved_by       bigint      NOT NULL REFERENCES pos_users(id),
      approved_by_name  text        NOT NULL,
      reason_id         bigint      NOT NULL
        REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
      reason_code       text        NOT NULL,
      note              text,
      recipient_kind    text        NOT NULL,
      recipient_user_id bigint      REFERENCES pos_users(id),
      recipient_name    text,
      recipient_phone   text,
      value_minor       bigint      NOT NULL,
      -- The platform check version a refused table settle was made against,
      -- so the cloud drain can retry exactly that settle (cloud tills only;
      -- see OutboxDrain.freeBillSettleHeld). Null everywhere else.
      platform_check_version integer,
      created_at        timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_order_free_bills_kind_known
        CHECK (recipient_kind IN ('staff', 'customer')),
      CONSTRAINT pos_order_free_bills_recipient_named CHECK (
        (recipient_kind = 'staff' AND recipient_user_id IS NOT NULL)
        OR (recipient_kind = 'customer'
            AND trim(coalesce(recipient_name, '')) <> ''
            AND trim(coalesce(recipient_phone, '')) <> '')),
      CONSTRAINT pos_order_free_bills_value_sane CHECK (value_minor >= 0)
    )
    ''',
    // Cross-row, so a trigger: a free bill is a bill that took nothing. Both
    // directions — the free bill written onto a sale that took money, and
    // money written onto a sale already closed as free — because a rule held
    // in one writer only holds until somebody writes the second.
    '''
    CREATE OR REPLACE FUNCTION pos_free_bill_is_free()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    DECLARE
      total bigint;
      scope text;
    BEGIN
      SELECT total_minor INTO total FROM pos_orders WHERE id = NEW.order_id;
      IF total IS DISTINCT FROM 0 THEN
        RAISE EXCEPTION
          'order % comes to %, so it is not a free bill — take payment for it instead',
          NEW.order_id, total;
      END IF;
      IF EXISTS (SELECT 1 FROM pos_order_payments WHERE order_id = NEW.order_id) THEN
        RAISE EXCEPTION
          'order % has payments on it, so it cannot be recorded as given away',
          NEW.order_id;
      END IF;
      SELECT r.scope INTO scope FROM pos_reason_codes r WHERE r.id = NEW.reason_id;
      IF scope IS DISTINCT FROM 'free_bill' THEN
        RAISE EXCEPTION
          'reason % is a % reason; a free bill needs one from the free-bill list',
          NEW.reason_id, scope;
      END IF;
      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_order_free_bills_is_free ON pos_order_free_bills',
    '''
    CREATE TRIGGER pos_order_free_bills_is_free
      BEFORE INSERT ON pos_order_free_bills
      FOR EACH ROW EXECUTE FUNCTION pos_free_bill_is_free()
    ''',
    '''
    CREATE OR REPLACE FUNCTION pos_payment_not_on_free_bill()
      RETURNS trigger LANGUAGE plpgsql AS \$fn\$
    BEGIN
      IF EXISTS (SELECT 1 FROM pos_order_free_bills WHERE order_id = NEW.order_id) THEN
        RAISE EXCEPTION
          'order % was closed as a free bill; a payment for it is a new sale, not this one',
          NEW.order_id;
      END IF;
      RETURN NEW;
    END \$fn\$
    ''',
    'DROP TRIGGER IF EXISTS pos_order_payments_not_free ON pos_order_payments',
    '''
    CREATE TRIGGER pos_order_payments_not_free
      BEFORE INSERT ON pos_order_payments
      FOR EACH ROW EXECUTE FUNCTION pos_payment_not_on_free_bill()
    ''',
  ]),
  // tax-change-safety (BR-2a): the money settings a shift opened with.
  //
  // A cloud till copies its `pos_money_config` payload (the platform's tax
  // rules and charges, with their `revision`) onto the shift in the same
  // INSERT that opens it, and prices every sale of that shift with the copy,
  // so a change the owner saves mid-service applies when the next shift opens.
  // Null on every shift opened before this, on an offline till (it has no
  // platform revisions) and on a cloud till never seeded: those price with the
  // live settings, as before. A nullable column, no default: no rewrite.
  //
  // A cloud till's SQLite file gets the same through `sqliteUpgrades[71]`.
  PosMigration(71, 'a shift keeps the tax and fee settings it opened with', [
    'ALTER TABLE pos_shifts ADD COLUMN IF NOT EXISTS money_payload jsonb',
  ]),
  // The accounts each payment method may pay into
  // (payment-method-multiple-accounts): Card into CIB and into Elahly. Which
  // of them is the default stays in `pos_tender_account_defaults`, untouched.
  //
  // A link has no branch: the account's own branch decides where it is
  // offered. `tender_type_id` is the LOCAL payment-method id, as there. The
  // account has no ON DELETE action: accounts are retired, never deleted.
  //
  // Every default already saved becomes a link, so nothing set up today
  // changes. No payment reads a link. Idempotent.
  //
  // A cloud till's SQLite file gets the same through `sqliteUpgrades[72]`.
  PosMigration(72, 'a payment method can pay into several accounts', [
    '''
    CREATE TABLE IF NOT EXISTS pos_tender_account_links (
      id                   bigserial   PRIMARY KEY,
      business_id          bigint      NOT NULL REFERENCES pos_businesses(id) ON DELETE CASCADE,
      tender_type_id       bigint      NOT NULL REFERENCES pos_tender_types(id) ON DELETE CASCADE,
      financial_account_id bigint      NOT NULL REFERENCES pos_financial_accounts(id),
      created_at           timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT pos_tender_account_links_unique UNIQUE (tender_type_id, financial_account_id)
    )
    ''',
    '''
    CREATE INDEX IF NOT EXISTS pos_tender_account_links_account_idx
      ON pos_tender_account_links (financial_account_id)
    ''',
    '''
    INSERT INTO pos_tender_account_links (business_id, tender_type_id, financial_account_id)
    SELECT DISTINCT business_id, tender_type_id, financial_account_id
      FROM pos_tender_account_defaults
    ON CONFLICT (tender_type_id, financial_account_id) DO NOTHING
    ''',
  ]),
];

/// Brings the branch database up to the current schema.
///
/// Safe to call from every till on every launch: the advisory lock serialises
/// concurrent runners and `schema_migrations` makes each step run once.
class PosMigrator {
  const PosMigrator(this._db, {this.migrations = posMigrations});

  final SqlDatabase _db;
  final List<PosMigration> migrations;

  /// Returns the versions actually applied by *this* call.
  ///
  /// On a cloud till's SQLite file this is [SqliteMigrator]: the same
  /// schema, generated from these migrations, with the same versions
  /// recorded (pos-cloud-single-till-sqlite).
  Future<List<int>> migrate(DeploymentConfig config) async {
    if (_db.dialect == SqlDialect.sqlite) {
      return SqliteMigrator(_db, migrations: migrations).migrate(config);
    }
    return _migratePostgres(config);
  }

  Future<List<int>> _migratePostgres(
    DeploymentConfig config,
  ) async => _db.runTx(config, (tx) async {
    // Held for the length of the transaction and released on commit, so a
    // till that crashes mid-migration does not wedge the branch.
    await tx.execute('SELECT pg_advisory_xact_lock($_migrationLockKey)');

    // Then, and only then, a limit on waiting for a table (XORD-075). After
    // the advisory lock because `lock_timeout` bounds that wait too, and a
    // second runner queued behind the first must wait its turn, not fail.
    // Migration 64 renames nearly every table in one transaction; each ALTER
    // waits for every open read on its table, and every till's next query
    // queues behind the ALTER — the whole branch stops. Five seconds lets a
    // till's ordinary statement finish and gives up well before the driver's
    // own ten-second query timeout would, rolling back whole with nothing
    // recorded: the upgrade is then run again with the tills closed, which
    // is the rollout anyway. No limit (the default) was the alternative, and
    // it is what froze service. LOCAL: gone at commit, as the lock is.
    await tx.execute("SET LOCAL lock_timeout = '5s'");

    await tx.execute('''
          CREATE TABLE IF NOT EXISTS schema_migrations (
            version    integer     PRIMARY KEY,
            applied_at timestamptz NOT NULL DEFAULT now()
          )
        ''');

    final existing = await tx.execute('SELECT version FROM schema_migrations');
    final applied = existing.map((row) => row[0] as int).toSet();

    final ran = <int>[];
    for (final migration in migrations) {
      if (applied.contains(migration.version)) continue;
      for (final statement in migration.statements) {
        await tx.execute(statement);
      }
      await tx.execute(
        Sql.named('INSERT INTO schema_migrations (version) VALUES (@version)'),
        parameters: {'version': migration.version},
      );
      ran.add(migration.version);
    }
    return ran;
  });
}
