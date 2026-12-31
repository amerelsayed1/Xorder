import '../../core/config/deployment.dart';
import '../postgres/migrations.dart' show PosMigration;
import '../sql/sql.dart';
import 'sqlite_schema.dart';
import 'sqlite_triggers.dart';

/// PostgreSQL migrations after [sqliteSchemaMatchesMigration], as SQLite
/// statements, keyed by the PostgreSQL version they mirror.
///
/// **Every PostgreSQL migration after the baseline needs an entry here**, even
/// an empty one for a migration that touches nothing a cloud till keeps
/// (`sqlite_schema_test.dart` fails until it has one). That is how the two
/// schemas are kept in step (pos-cloud-single-till-sqlite, FEATURE §10).
const sqliteUpgrades = <int, List<String>>{
  // Waiter handhelds paired with this till (waiter-app, WA1).
  65: [
    '''CREATE TABLE IF NOT EXISTS "pos_waiter_devices" (
  "id" INTEGER PRIMARY KEY AUTOINCREMENT,
  "business_id" INTEGER NOT NULL,
  "branch_id" INTEGER,
  "name" TEXT NOT NULL,
  "token_hash" TEXT NOT NULL,
  "paired_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  "last_seen_at" TEXT,
  "revoked_at" TEXT,
  CONSTRAINT "pos_waiter_devices_token_unique" UNIQUE (token_hash),
  CONSTRAINT "pos_waiter_devices_name_present" CHECK ((trim(name) <> '')),
  FOREIGN KEY (branch_id) REFERENCES pos_branches(id),
  FOREIGN KEY (business_id) REFERENCES pos_businesses(id) ON DELETE CASCADE
)''',
    '''CREATE INDEX IF NOT EXISTS pos_waiter_devices_business_idx ON pos_waiter_devices (business_id, branch_id)''',
  ],
  // Waiter shifts clocked on the handheld (waiter shift clock).
  66: [
    '''CREATE TABLE IF NOT EXISTS "pos_waiter_shifts" (
  "id" INTEGER PRIMARY KEY AUTOINCREMENT,
  "business_id" INTEGER NOT NULL,
  "branch_id" INTEGER,
  "user_id" INTEGER NOT NULL,
  "started_device_id" INTEGER,
  "ended_device_id" INTEGER,
  "started_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  "ended_at" TEXT,
  CONSTRAINT "pos_waiter_shifts_ends_after_start" CHECK ((ended_at IS NULL OR ended_at >= started_at)),
  FOREIGN KEY (business_id) REFERENCES pos_businesses(id) ON DELETE CASCADE,
  FOREIGN KEY (branch_id) REFERENCES pos_branches(id),
  FOREIGN KEY (user_id) REFERENCES pos_users(id),
  FOREIGN KEY (started_device_id) REFERENCES pos_waiter_devices(id),
  FOREIGN KEY (ended_device_id) REFERENCES pos_waiter_devices(id)
)''',
    '''CREATE UNIQUE INDEX IF NOT EXISTS pos_waiter_shifts_one_open ON pos_waiter_shifts (user_id) WHERE ended_at IS NULL''',
    '''CREATE INDEX IF NOT EXISTS pos_waiter_shifts_business_idx ON pos_waiter_shifts (business_id, branch_id, started_at)''',
  ],
  // Per-item prices for library sizes (POS-BE-037).
  67: [
    '''CREATE TABLE IF NOT EXISTS "pos_product_modifier_prices" (
  "product_id" INTEGER NOT NULL,
  "modifier_id" INTEGER NOT NULL,
  "price_delta_minor" INTEGER NOT NULL,
  "is_offered" INTEGER NOT NULL DEFAULT 1,
  CONSTRAINT "pos_product_modifier_prices_price_sane" CHECK ((price_delta_minor >= 0)),
  PRIMARY KEY (product_id, modifier_id),
  FOREIGN KEY (product_id) REFERENCES pos_products(id) ON DELETE CASCADE,
  FOREIGN KEY (modifier_id) REFERENCES pos_modifiers(id) ON DELETE CASCADE
)''',
    '''CREATE INDEX IF NOT EXISTS pos_product_modifier_prices_modifier_idx ON pos_product_modifier_prices (modifier_id)''',
  ],
  // The business's preferred language, which its slips print in.
  68: [
    '''ALTER TABLE pos_businesses ADD COLUMN default_language TEXT CHECK (default_language IS NULL OR default_language IN ('ar', 'en'))''',
  ],
  // The count of orders in a trading day (XORD-036). On PostgreSQL one BEFORE
  // INSERT trigger takes the number from the day `pos_orders_business_day`
  // stamped. Here the day is stamped by an AFTER INSERT trigger that UPDATEs
  // the row (sqlite_triggers.dart), and SQLite does not promise an order
  // between two AFTER triggers. So the number is taken by whichever of these
  // two sees the day first: the INSERT one when the writer named the day, the
  // UPDATE one when the day trigger filled it in. Each skips a row that already
  // has a number, so it is taken once. A cloud till is one till, so its count
  // is its own; the repository reads the number back after the insert, since
  // RETURNING runs before AFTER triggers.
  69: [
    '''CREATE TABLE IF NOT EXISTS "pos_order_day_counters" (
  "business_day_id" INTEGER PRIMARY KEY,
  "last_value" INTEGER NOT NULL DEFAULT 0,
  CONSTRAINT "pos_order_day_counters_sane" CHECK ((last_value >= 0)),
  FOREIGN KEY (business_day_id) REFERENCES pos_business_days(id) ON DELETE CASCADE
)''',
    '''ALTER TABLE pos_orders ADD COLUMN day_order_number INTEGER''',
    '''CREATE TRIGGER IF NOT EXISTS pos_orders_number AFTER INSERT ON pos_orders
  WHEN NEW.day_order_number IS NULL AND NEW.business_day_id IS NOT NULL
BEGIN
  INSERT INTO pos_order_day_counters (business_day_id, last_value)
  VALUES (NEW.business_day_id, 1)
  ON CONFLICT (business_day_id) DO UPDATE SET last_value = last_value + 1;
  UPDATE pos_orders SET day_order_number = (
    SELECT c.last_value FROM pos_order_day_counters AS c
     WHERE c.business_day_id = NEW.business_day_id)
   WHERE rowid = NEW.rowid;
END''',
    '''CREATE TRIGGER IF NOT EXISTS pos_orders_number_on_day
  AFTER UPDATE OF business_day_id ON pos_orders
  WHEN OLD.business_day_id IS NULL AND NEW.business_day_id IS NOT NULL
   AND NEW.day_order_number IS NULL
BEGIN
  INSERT INTO pos_order_day_counters (business_day_id, last_value)
  VALUES (NEW.business_day_id, 1)
  ON CONFLICT (business_day_id) DO UPDATE SET last_value = last_value + 1;
  UPDATE pos_orders SET day_order_number = (
    SELECT c.last_value FROM pos_order_day_counters AS c
     WHERE c.business_day_id = NEW.business_day_id)
   WHERE rowid = NEW.rowid;
END''',
  ],  // A bill given away (XORD-107): the reason list's new scope, its defaults,
  // and the free-bill record with PostgreSQL's two triggers.
  //
  // **SQLite cannot alter a CHECK**, and `pos_reason_codes_scope_known` is in
  // the baseline file. So the table is rebuilt: copied aside, dropped, created
  // with the wider CHECK and filled again with the same ids. Four tables point
  // at it, and the migrator runs inside a transaction where `foreign_keys`
  // cannot be switched off — so `defer_foreign_keys` instead, which holds every
  // check to the commit, by when each id is back. It resets itself at commit.
  // Rejected: editing the CHECK's text through `writable_schema`, which is
  // refused on a connection in defensive mode and corrupts the file if one
  // character is wrong; and leaving the CHECK alone, which refuses the very
  // reasons the payment screen needs.
  70: [
    'PRAGMA defer_foreign_keys = ON',
    '''CREATE TABLE pos_reason_codes_before_70 AS
  SELECT id, business_id, scope, code, name_en, name_ar, requires_note, sort_order, is_active, created_at, updated_at
    FROM pos_reason_codes''',
    'DROP TABLE pos_reason_codes',
    '''CREATE TABLE "pos_reason_codes" (
  "id" INTEGER PRIMARY KEY AUTOINCREMENT,
  "business_id" INTEGER NOT NULL,
  "scope" TEXT NOT NULL,
  "code" TEXT NOT NULL,
  "name_en" TEXT NOT NULL,
  "name_ar" TEXT,
  "requires_note" INTEGER NOT NULL DEFAULT 0,
  "sort_order" INTEGER NOT NULL DEFAULT 0,
  "is_active" INTEGER NOT NULL DEFAULT 1,
  "created_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  "updated_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  CONSTRAINT "pos_reason_codes_scope_known" CHECK ((scope IN ('void', 'refund', 'discount', 'price_override', 'pay_in', 'pay_out', 'waste', 'adjustment', 'invoice_void', 'payment_void', 'free_bill'))),
  FOREIGN KEY (business_id) REFERENCES pos_businesses(id) ON DELETE CASCADE,
  UNIQUE (business_id, scope, code)
)''',
    '''INSERT INTO pos_reason_codes (id, business_id, scope, code, name_en, name_ar, requires_note, sort_order, is_active, created_at, updated_at)
  SELECT id, business_id, scope, code, name_en, name_ar, requires_note, sort_order, is_active, created_at, updated_at
    FROM pos_reason_codes_before_70''',
    'DROP TABLE pos_reason_codes_before_70',
    '''CREATE INDEX IF NOT EXISTS pos_reason_codes_pick_idx ON pos_reason_codes (business_id, scope, sort_order) WHERE is_active''',
    '''INSERT INTO pos_reason_codes (business_id, scope, code, name_en, name_ar, requires_note, sort_order)
  WITH v(scope, code, name_en, name_ar, requires_note, sort_order) AS (VALUES
    ('free_bill', 'staff_meal',  'Staff meal',                  'وجبة موظفين',          0, 1),
    ('free_bill', 'complaint',   'Complaint compensation',      'تعويض عن شكوى',        0, 2),
    ('free_bill', 'owner_guest', 'Owner or guest of the house', 'المالك أو ضيف المحل',  0, 3),
    ('free_bill', 'promotion',   'Promotion',                   'عرض ترويجي',           0, 4))
  SELECT b.id, v.scope, v.code, v.name_en, v.name_ar, v.requires_note, v.sort_order
    FROM pos_businesses b CROSS JOIN v
   WHERE NOT EXISTS (
     SELECT 1 FROM pos_reason_codes existing
      WHERE existing.business_id = b.id AND existing.scope = 'free_bill')''',
    '''CREATE TABLE IF NOT EXISTS "pos_order_free_bills" (
  "order_id" INTEGER PRIMARY KEY,
  "business_id" INTEGER NOT NULL,
  "approved_by" INTEGER NOT NULL,
  "approved_by_name" TEXT NOT NULL,
  "reason_id" INTEGER NOT NULL,
  "reason_code" TEXT NOT NULL,
  "note" TEXT,
  "recipient_kind" TEXT NOT NULL,
  "recipient_user_id" INTEGER,
  "recipient_name" TEXT,
  "recipient_phone" TEXT,
  "value_minor" INTEGER NOT NULL,
  "platform_check_version" INTEGER,
  "created_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  CONSTRAINT "pos_order_free_bills_kind_known" CHECK ((recipient_kind IN ('staff', 'customer'))),
  CONSTRAINT "pos_order_free_bills_recipient_named" CHECK (((recipient_kind = 'staff' AND recipient_user_id IS NOT NULL) OR (recipient_kind = 'customer' AND trim(coalesce(recipient_name, '')) <> '' AND trim(coalesce(recipient_phone, '')) <> ''))),
  CONSTRAINT "pos_order_free_bills_value_sane" CHECK ((value_minor >= 0)),
  FOREIGN KEY (order_id) REFERENCES pos_orders(id) ON DELETE CASCADE,
  FOREIGN KEY (business_id) REFERENCES pos_businesses(id) ON DELETE CASCADE,
  FOREIGN KEY (approved_by) REFERENCES pos_users(id),
  FOREIGN KEY (reason_id) REFERENCES pos_reason_codes(id) ON DELETE RESTRICT,
  FOREIGN KEY (recipient_user_id) REFERENCES pos_users(id)
)''',
    // PostgreSQL's `pos_free_bill_is_free` and `pos_payment_not_on_free_bill`,
    // with the same refusals in the same words.
    '''CREATE TRIGGER IF NOT EXISTS pos_order_free_bills_is_free
  BEFORE INSERT ON pos_order_free_bills
  WHEN (SELECT total_minor FROM pos_orders WHERE id = NEW.order_id) IS NOT 0
BEGIN
  SELECT RAISE(ABORT, 'order comes to more than nothing, so it is not a free bill — take payment for it instead');
END''',
    '''CREATE TRIGGER IF NOT EXISTS pos_order_free_bills_unpaid
  BEFORE INSERT ON pos_order_free_bills
  WHEN EXISTS (SELECT 1 FROM pos_order_payments WHERE order_id = NEW.order_id)
BEGIN
  SELECT RAISE(ABORT, 'order has payments on it, so it cannot be recorded as given away');
END''',
    '''CREATE TRIGGER IF NOT EXISTS pos_order_free_bills_reason_scope
  BEFORE INSERT ON pos_order_free_bills
  WHEN (SELECT scope FROM pos_reason_codes WHERE id = NEW.reason_id) IS NOT 'free_bill'
BEGIN
  SELECT RAISE(ABORT, 'a free bill needs a reason from the free-bill list');
END''',
    '''CREATE TRIGGER IF NOT EXISTS pos_order_payments_not_free
  BEFORE INSERT ON pos_order_payments
  WHEN EXISTS (SELECT 1 FROM pos_order_free_bills WHERE order_id = NEW.order_id)
BEGIN
  SELECT RAISE(ABORT, 'order was closed as a free bill; a payment for it is a new sale, not this one');
END''',
  ],
  // tax-change-safety: the money settings a shift opened with (migration 71).
  71: ['ALTER TABLE pos_shifts ADD COLUMN money_payload TEXT'],
  // The accounts each payment method may pay into, starting from the defaults
  // already here (payment-method-multiple-accounts). `WHERE true` is SQLite's
  // way to tell an upsert's ON from a join's.
  72: [
    '''CREATE TABLE IF NOT EXISTS "pos_tender_account_links" (
  "id" INTEGER PRIMARY KEY AUTOINCREMENT,
  "business_id" INTEGER NOT NULL,
  "tender_type_id" INTEGER NOT NULL,
  "financial_account_id" INTEGER NOT NULL,
  "created_at" TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')),
  CONSTRAINT "pos_tender_account_links_unique" UNIQUE (tender_type_id, financial_account_id),
  FOREIGN KEY (business_id) REFERENCES pos_businesses(id) ON DELETE CASCADE,
  FOREIGN KEY (tender_type_id) REFERENCES pos_tender_types(id) ON DELETE CASCADE,
  FOREIGN KEY (financial_account_id) REFERENCES pos_financial_accounts(id)
)''',
    '''CREATE INDEX IF NOT EXISTS pos_tender_account_links_account_idx ON pos_tender_account_links (financial_account_id)''',
    '''INSERT INTO pos_tender_account_links (business_id, tender_type_id, financial_account_id)
  SELECT DISTINCT business_id, tender_type_id, financial_account_id
    FROM pos_tender_account_defaults WHERE true
  ON CONFLICT (tender_type_id, financial_account_id) DO NOTHING''',
  ],
};

/// Brings a cloud till's SQLite file up to the current schema.
///
/// A new file gets [sqliteSchema] and [sqliteTriggers] in one transaction, and
/// is recorded as having every PostgreSQL migration up to the one that schema
/// matches — so code that asks "has migration N run?" gets the same answer on
/// either engine. After that, each [sqliteUpgrades] entry runs once.
class SqliteMigrator {
  const SqliteMigrator(this._db, {required this.migrations});

  final SqlDatabase _db;
  final List<PosMigration> migrations;

  /// Returns the PostgreSQL versions recorded by *this* call.
  Future<List<int>> migrate(DeploymentConfig config) =>
      _db.runTx(config, (tx) async {
        await tx.execute(
          'CREATE TABLE IF NOT EXISTS schema_migrations ('
          ' version INTEGER PRIMARY KEY,'
          " applied_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%f000Z', 'now')))",
        );
        final existing = await tx.execute('SELECT version FROM schema_migrations');
        final applied = {for (final row in existing) row[0]! as int};

        final ran = <int>[];
        Future<void> record(int version) async {
          await tx.execute(
            Sql.named('INSERT INTO schema_migrations (version) VALUES (@v)'),
            parameters: {'v': version},
          );
          ran.add(version);
        }

        if (applied.isEmpty) {
          for (final statement in [...sqliteSchema, ...sqliteTriggers]) {
            await tx.execute(statement);
          }
          for (final m in migrations) {
            if (m.version <= sqliteSchemaMatchesMigration) await record(m.version);
          }
        }
        for (final m in migrations) {
          if (m.version <= sqliteSchemaMatchesMigration) continue;
          if (applied.contains(m.version) || ran.contains(m.version)) continue;
          final upgrade = sqliteUpgrades[m.version];
          if (upgrade == null) {
            throw StateError(
              'PostgreSQL migration ${m.version} has no SQLite counterpart in '
              'sqliteUpgrades — a cloud till cannot be brought up to it.',
            );
          }
          for (final statement in upgrade) {
            await tx.execute(statement);
          }
          await record(m.version);
        }
        return ran;
      });
}
