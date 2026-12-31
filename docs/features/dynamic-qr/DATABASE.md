# QR code builder — database (dynamic-qr)

Two migrations, both additive, written and run only by the SQLite test suite (never run on a real database by Claude).

## `2026_12_15_000100_add_qr_design_to_restaurants_table`
- `restaurants.qr_design` JSON **nullable**, no default, guarded with `hasColumn`. NULL = never designed = today's plain code.
- Model: cast `array`; **not** in `$fillable` (only `QrDesignController` writes it); audited through `Restaurant`'s `Auditable` trait (the diff includes `qr_design`).
- PostgreSQL (read, not run): `ALTER TABLE restaurants ADD COLUMN qr_design json NULL` is catalogue-only (no rewrite), brief `ACCESS EXCLUSIVE` lock. `down()` drops the column (test environments only).
- Stored shape: `App\Support\QrDesign::toArray()` with `version: 1`.

## `2026_12_15_000200_create_dynamic_qr_tables`
`dynamic_qrs`: `id`, `restaurant_id` FK cascade, `code` varchar(16) **unique**, `label` varchar(120), `target_type` varchar(16) (`menu|table`), `dining_table_id` nullable FK `nullOnDelete`, `is_active` bool default true, `created_by` nullable FK users `nullOnDelete`, timestamps, `deleted_at`; index (`restaurant_id`, `is_active`). Model `DynamicQr` (`BelongsToRestaurant`, `Auditable`, `SoftDeletes`).

`dynamic_qr_scan_days`: `id`, `dynamic_qr_id` FK cascade, `day` date, `scans` unsigned int default 0; unique (`dynamic_qr_id`, `day`). No personal data (no IP, no user agent).

- New empty tables: no lock or backfill cost. No engine-specific SQL (no partial index, no `ON CONFLICT`).
- Scan counting: `UPDATE … SET scans = scans + 1 WHERE dynamic_qr_id = ? AND date(day) = ?`, else `INSERT`, retried as an increment on a unique violation. **UNVERIFIED on PostgreSQL:** `whereDate` on a `date` column and the unique-violation retry inside a request without an explicit transaction were exercised on SQLite only.
- Rollback: code rollback leaves the column and tables in place, harmless. Never `migrate:rollback` in production.
