# Branch order number — technical plan (approved 2026-10-28 and implemented; see FEATURE.md section 14 and TEST_REPORT.md)
Status: implemented, uncommitted · 2026-10-28 · Spec: `FEATURE.md` (decisions of 2026-10-28) · Repo: `xorder-pos` only · Verified against `xorder-pos` `c67c754` (working tree has one unrelated uncommitted file, `test/data/local_bootstrap_test.dart`, which I will not touch or revert) · `xorder-cloud` untouched (12 unrelated uncommitted files there).

## R. Per shift, per till — plan of 2026-12-27 (awaiting the owner's go)

**Why:** the owner expected the receipt's number to count the shift's orders; it counts the branch's business day (decision of 2026-10-28). On 2026-12-27 the owner chose "per shift, per till: restart at 1 when a shift opens; two tills may show the same number".

**What exists (verified 2026-12-27):** migration 69 (`packages/shared_module/lib/data/postgres/migrations.dart:5185`) keeps `pos_order_day_counters` keyed by `business_day_id` and a `BEFORE INSERT` trigger `pos_orders_number`; the cloud till's SQLite mirror is `sqliteUpgrades[69]` (`lib/data/sqlite/sqlite_migrator.dart:82`), two `AFTER` triggers. Every sale's insert already carries `shift_id`, read from the till's open shift (`postgres_orders_repository.dart:115`, `:351`). The till role's grant is `local_bootstrap.dart:899`. Migration 69 is committed locally (`83cf0b0c`), never released; the owner's local cloud till has already applied it.

**Change (one new migration, 72 — 71 was taken by tax-change-safety on 2026-12-27 — both engines; additive):**
1. New table `pos_order_shift_counters (shift_id PK → pos_shifts ON DELETE CASCADE, last_value ≥ 0)`.
2. Replace the trigger function: key the counter by `NEW.shift_id`; no shift → NULL (never invented). Same upsert-as-lock.
3. Seed: for each shift still open, `last_value` = its orders already numbered, so a shift open during the upgrade goes on from where it is rather than repeating a number.
4. SQLite: drop both 69 triggers, create one `AFTER INSERT` trigger on `shift_id` (the shift is known at insert; the day trigger is no longer involved).
5. Keep the column `day_order_number` (renaming a populated column is not additive; the name is internal). Old orders keep their numbers. Leave `pos_order_day_counters` in place, unused.
6. Grant the till role `SELECT, INSERT, UPDATE` on the new table.
7. Arabic label «رقم الطلب اليومي» ("daily order number") becomes «رقم الطلب»; English stays "Order no.".

**Not changed:** the invoice number; the cloud sync payload (the number is not sent); voided orders keep their number; history `#` column and receipt layout.

**Tests:** rewrite `test/data/day_order_number_test.dart` for the new rule on PostgreSQL and SQLite: first sale of a shift is 1; the next shift on the same till starts at 1; two tills' shifts count separately (both may be 1); no open shift → NULL; a replay spends no number; a voided sale keeps its number; a shift open during the upgrade continues; old orders untouched. `till_grants_enforced_test.dart` for the new table. Receipt label test (ar). Then `flutter analyze`, the shared suite, `POS_TEST_ENGINE=sqlite` for the data suites, and `scripts/check.sh` if you allow the local PostgreSQL run.

**Rollout:** POS only, no cloud change. Offline branches: every till runs the new build before 72 is applied (as for 69). Rollback: a migration 73 pointing the function back at the day counter.

**Approval needed:** migration 72 (schema + trigger change on `pos_orders`, an order-write path).

## 0. Re-do on today's schema — plan of 2026-12-13 (approved 2026-12-13, "Go, mirror on cloud"; built 2026-12-14, uncommitted — see TEST_REPORT.md)

The October build (`09b47ec6`, sections 1–6 below) never reached `main` or the monorepo. It cannot be merged (17 conflicts). This section is the plan to build it again on `feat/floor-sections-timers` at `baacf5a6`. The rules (BR-1…BR-7) and acceptance criteria (AC-1…AC-10) in `FEATURE.md` are unchanged unless listed under 0.2.

### 0.1 What changed since October (verified in source 2026-12-13)
- **Migration number.** 63 is now XORD-044 (parked-ticket version), 64 renames `pos_restaurants` → `pos_businesses` and every `restaurant_id` → `business_id`, 65–68 are taken. The new migration is **69**. Migrations 67 and 68 are themselves **uncommitted** in this working tree (`git diff` on `migrations.dart`: +44 lines), so 69 sits on top of uncommitted work.
- **The October SQL survives almost as is.** The counter is keyed by `business_day_id` only and never named `restaurant_id`, so migration 64 does not affect it. The trigger `pos_orders_business_day` (`migrations.dart:3382`) still exists with that name (64 renames only names that contain `restaurant`), so the name-order rule still holds (`pos_orders_business_day` < `pos_orders_number`).
- **Cloud tills now run on SQLite** (pos-cloud-single-till-sqlite), not their own PostgreSQL. Every PostgreSQL migration after 64 needs an entry in `sqliteUpgrades` (`lib/data/sqlite/sqlite_migrator.dart`; `sqlite_schema_test.dart` fails without it). On SQLite the business day is stamped by an **AFTER INSERT** trigger (`sqlite_triggers.dart:118`), not BEFORE, so the number cannot be taken in the same way, and `RETURNING` will not see a value an AFTER trigger writes.
- **The till's grants** live in `LocalBootstrap.tillGrants` (`local_bootstrap.dart:705`), and `bin/pos_migrate.dart` no longer holds a grant list. The counter table grant goes there only.
- **The orders repository** (`postgres_orders_repository.dart`, `submit` :71, `voidOrder` :279) has changed in about 9 places since October, so the edits are re-written by hand from the old diff, not patched.

### 0.2 Decisions to confirm
1. **Cloud tills (SQLite): mirror or leave empty?** Recommended: **mirror** — migration 69's SQLite entry adds the column, the counter table and an AFTER INSERT trigger that runs after the business-day one. A cloud till is a single till, so it gets its own count of the day (the October decision "cloud branches count per till", now the natural case). Alternative: an empty entry, so cloud tills show "—" for now.
2. **Waiter handhelds and platform-shared checks (POS-BE-034)** are not covered: the number is given when the order row is written at payment, on the till that settles. No cloud contract change, no `xorder-cloud` change.

### 0.3 Stages (each ends with its tests; rollback = revert the stage; the migration is additive and old builds ignore it)
1. **Schema (PostgreSQL).** `PosMigration(69, …)` = the October 63 SQL (counter table `pos_order_day_counters`, nullable `pos_orders.day_order_number`, `pos_stamp_day_order_number()` and trigger `pos_orders_number`). `tillGrants`: `SELECT, INSERT, UPDATE ON pos_order_day_counters`. Update any test that pins the latest migration. Tests: port `test/data/day_order_number_test.dart` (PostgreSQL, `integration` tag) with `restaurant_id` → `business_id` and `pos_staff` → `pos_users`; the `till_grants_enforced_test` case.
2. **Schema (SQLite)** — only if 0.2.1 is "mirror". `sqliteUpgrades[69]`: column, table, trigger. Tests: `sqlite_schema_test` and a SQLite case for first order = 1, next day = 1, void keeps its number.
3. **Repository and model.** `submit` / `voidOrder` return the number (on SQLite read it back after the insert, since the trigger runs after); replay returns the stored number; `SubmitOrderResult.dayOrderNumber`, `OrderRecord.dayOrderNumber`, history query. Fakes updated. Tests: the repository group of stage 1's file, fakes.
4. **Screens and paper.** `ReceiptData` (live and reprint), `receipt_document.dart` row «رقم الطلب اليومي» / "Order no.", left off when null; history `#` column ("—"), order detail. One `AppStrings` entry in en and ar. Tests: `receipt_document_test` group, `order_history_test` two cases.
5. **Full checks.** `flutter analyze`; `flutter test` in `shared_module`, `xorder_pos_offline`, `xorder_pos_cloud`; the PostgreSQL suites only with your consent (`scripts/check.sh`, local throwaway databases). Docs: FEATURE section 14, DATABASE, TEST_REPORT, CHANGELOG, tracker row.

### 0.4 Impact and risk
- `xorder-pos` only; no API or sync payload change; `xorder-cloud` untouched.
- Every till of a branch must run the new build **before** migration 69 is applied to their shared database (an older build against a migrated database works; the reverse does not).
- A lost idempotency race spends a number (gap), as for the invoice number.
- The PostgreSQL trigger concurrency (12 simultaneous inserts) is proven only by the PostgreSQL suite; without your consent to run it, AC-2, AC-3 and AC-9 stay unproven and unticked.
- Edits land in files that already carry uncommitted work of others (`migrations.dart`, `app_strings.dart`, `receipt_data.dart`, `local_bootstrap.dart`); none of it is reverted.
- Venue fit: helps cafés and food trucks (call-out number) and multi-till restaurants (shared count); cloud kitchens unaffected; a venue with no open business day just sees "—".

### 0.5 Approvals needed
- Go on this plan (a new migration and a change to what is written on every order).
- Choice 0.2.1 (mirror on SQLite, recommended, or leave empty).
- Consent to run the POS PostgreSQL suites on local throwaway databases.


## 1. Discrepancies found while re-reading (spec adjusted)
1. The spec said counter per `(branch, business day)`. The business day of an order is chosen **by the database**, not the repository: trigger `pos_stamp_business_day` (latest definition `migrations.dart:3361-3393`, migration 36) fills `business_day_id` BEFORE INSERT from the day whose window contains `occurred_at` for that branch. The number must follow the same day, so it is allocated from `NEW.business_day_id`, not from a separate lookup.
2. Two order writers exist (`submit` `postgres_orders_repository.dart:72`, `voidOrder` `:200`). The team's own rule (comment at `migrations.dart:3253-3262`) is to stamp such a column by trigger rather than at each INSERT. I follow it: one trigger covers both, and any future writer.
3. Offline mode queues nothing for the cloud (`queued` false); cloud mode would send the order. To honour "no cloud change now" the **sync payload is not changed** (spec AC-10 becomes: payload unchanged; pinned by a test).
4. No kitchen print was found, so no kitchen slip change.

## 2. Design
**Schema (migration 63, additive, written not run):**
- `pos_order_day_counters (restaurant_id bigint, branch_id bigint, business_day_id bigint, last_value integer NOT NULL DEFAULT 0, PRIMARY KEY (business_day_id))` with FK to `pos_business_days(id)`. One row per business day.
- `ALTER TABLE pos_orders ADD COLUMN IF NOT EXISTS day_order_number integer` (nullable, no default, no backfill; old orders stay null). Adding a nullable column without default is a catalogue-only change on PostgreSQL 11+ (no table rewrite); the table lock is brief. Reviewed by reading only.
- Function `pos_stamp_day_order_number()` and trigger `pos_orders_number` `BEFORE INSERT ON pos_orders FOR EACH ROW`. PostgreSQL fires BEFORE triggers in name order, so `pos_orders_business_day` (b) runs before `pos_orders_number` (n); a test pins this.
- Body: if `NEW.day_order_number IS NULL AND NEW.business_day_id IS NOT NULL`: `INSERT INTO pos_order_day_counters(...) VALUES (...,1) ON CONFLICT (business_day_id) DO UPDATE SET last_value = pos_order_day_counters.last_value + 1 RETURNING last_value INTO NEW.day_order_number`. The upsert takes the row lock, so two tills settling at once are serialised and get consecutive numbers (BR-7). Single-quoted body, as migration 35/36 (no `$` through Dart).
- No business day → stays NULL (BR-6). Voided orders go through the same trigger, so they keep a number (BR-5). The number is written in the order's own INSERT, i.e. at payment (decision).
- Grants: the trigger runs as the till role, which needs `SELECT, INSERT, UPDATE ON pos_order_day_counters` — add to `local_bootstrap.dart` (next to `:785`) and the `pos_migrate.dart` grant list/comment (`:590-600`); no new grant on `pos_orders` (table-wide INSERT exists, `:682`).
- Gap rule (as for invoice numbers): a lost race on `ON CONFLICT DO NOTHING` spends a number. Replays are found by the existing fast-path SELECT first, so this is rare. Stated in the docs.

**Dart:**
- `SubmitOrderResult` gets `int? dayOrderNumber` (`repositories.dart:470`); both inserts `RETURNING id, invoice_number, day_order_number`; the replay/winner SELECTs also return it.
- `OrderRecord` (`order_record.dart:206`) gets `int? dayOrderNumber`; history `_orderColumns` (`postgres_order_history_repository.dart:77`) and its row mapper add `o.day_order_number`; the fakes (`fake_repositories.dart:788,797,832`) assign a counter so UI tests see a value.
- `ReceiptData` (`receipt_data.dart:124,205`, `:302`) gets the number; `receipt_document.dart:285-310` adds a row labelled "Order no." beside the invoice row. **Note:** the existing label `receiptOrderNumber` is used for the *invoice* string, so a new string `receiptDayOrderNumber` (en/ar) is added rather than reusing it (wording to confirm, see 6).
- History list/detail and reprint (`reprint_dialog.dart`) show it; sale screen shows it after payment (via `ReceiptDialog`, `receipt_dialog.dart:73,282`).
- Not touched: invoice formatting, `_nextInvoiceNumber`, outbox payload, cloud.

## 3. Stages (each ends with its tests; rollback = revert the commit; migration 63 is additive and unused by old builds)
| # | Stage | Files | Tests |
|---|---|---|---|
| 1 | Migration 63 + grants | `migrations.dart`, `local_bootstrap.dart`, `bin/pos_migrate.dart` | new `test/data/day_order_number_test.dart` (PostgreSQL): AC-1, 2, 3 (two connections at once), 4, 6, 7, 9; trigger order; grants via `till_grants_enforced_test` probe role |
| 2 | Return value through the repository | `repositories.dart`, `postgres_orders_repository.dart`, fakes | AC-5 replay returns same number, no extra consumed; `order_lifecycle_test` still green |
| 3 | History + record | `order_record.dart`, `postgres_order_history_repository.dart`, `order_history_screen.dart`, order detail pane | history tests: number shown, null shows "—" |
| 4 | Receipt, reprint, sale screen, strings | `receipt_data.dart`, `receipt_document.dart`, `reprint_dialog.dart`, `app_strings.dart` | receipt document tests en/ar, RTL, null case; payload-unchanged test (AC-10) |
| 5 | Docs | FEATURE/TECHNICAL/DATABASE/TEST_PLAN/TEST_REPORT/CHANGELOG; QA file XORD-036 (ticks only for run tests) | `/project-documentation update` |

Commands: `cd apps/xorder-pos && flutter analyze && flutter test <path>`; PostgreSQL suites need `POS_PG_*` pointing at a **throwaway local** server; `scripts/check.sh` for the full run (drops its test databases at the end). If no local PostgreSQL is available the PostgreSQL tests will be reported **not run**, and the money-adjacent claims stay unproven.

## 4. Impact and risk
- Venue models: café and food truck (pay first, one or several tills on a branch server) gain most; restaurant gets a post-payment number only; cloud kitchen unaffected. **Cloud-mode branches with several tills keep one counter per till** (decided: separate later item).
- Rollout: every till on a branch must run the new build before the migration is applied (same constraint as every migration, see the note at migration 62). Old build + migrated database keeps working (new column nullable, trigger invisible). New build + old database fails on `RETURNING day_order_number`, so migrate first through the new binary, as `pos_migrate` does.
- Money/order integrity: this touches the order write path (trigger on `pos_orders`); totals, tax and payments are not changed.
- PostgreSQL-only behaviour (trigger order, row lock, grants) cannot be proven by the cloud suite and is only proven if the POS PostgreSQL tests are run.

## 5. Approvals needed (nothing is built until you say go)
1. Migration 63 (written, **not applied to any real database**).
2. The order-write-path change (trigger on `pos_orders`).
3. Running PostgreSQL tests against a local throwaway database (`POS_PG_*`): please confirm one is available.
No cloud change, nothing reaches `xorder-cloud` `main`, no commit/push without your say.

## 6. Open points
- Label wording: "Order no." / «رقم الطلب» vs. the invoice row now labelled the same (`receiptOrderNumber`). Suggest relabelling nothing and adding "Order no." for the new one; Arabic wording needs your read.
- Digits on the receipt follow the existing numeric style (to verify in `receipt_document.dart`).
