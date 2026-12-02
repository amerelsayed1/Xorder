# 2026-12-01 — POS and waiter app: release-readiness baseline and plan

> Superseded in part by the 2026-12-02 review further down this file (section 5 onward).

**Scope:** `apps/xorder-pos` (offline till, cloud till, waiter handheld, `xorder_waiter_link`) and the cloud API they depend on. Working tree on `feat/floor-sections-timers` (HEAD `1977033a`) with 106 uncommitted paths. Read and test only: no code, migration, commit or push was made.

## 1. Baseline (commands actually run, this machine, macOS)

| Command | Result |
|---|---|
| `apps/xorder_pos_waiter`: `flutter analyze` | 13 issues, all `info` `deprecated_member_use` (`material.dart`) |
| `apps/xorder_pos_waiter`: `flutter test` | 21 passed, **2 failed** (`waiter_flow_test.dart`): expect device name `mona · linux`, get `mona · macos`. A test that hard-codes the OS; same failure recorded on 2026-11-29. Not a product defect |
| `packages/xorder_waiter_link`: `flutter test` | 28 passed |
| `apps/xorder_pos_cloud`: `flutter test` | 184 passed, 10 skipped (PostgreSQL suites, no `POS_PG_HOST`) |
| `scripts/check.sh` | **exit 1 at `flutter analyze`: 224 issues, all `info` `deprecated_member_use`.** `check.sh` stops there, so none of its test stages ran. The installed Flutter is newer than the one the project was last green on (`material.dart` is deprecated after 3.47) |
| `packages/shared_module`: `flutter test` (no PostgreSQL) | **2702 passed, 79 skipped** (the skips are the PostgreSQL-tagged suites), `All tests passed!` |
| Cloud API, targeted `WaiterWireTest|PosTableChecksTest|PosOrderTest|PosBootstrap` | 24 of 55 failed with `MissingAppKey` (no `APP_KEY` in the environment, none in `phpunit.xml`): an environment gap, not code |
| Cloud API, whole suite with a throwaway `APP_KEY` | **1374 passed**, 7505 assertions |

Not run: PostgreSQL suites of the till (`POS_PG_HOST` unset in the direct run), any real device or printer, any real LAN pairing, release builds.

## 2. What blocks a client release

### POS (till)
| # | Item | Why it blocks | Evidence |
|---|---|---|---|
| P1 | `scripts/check.sh` cannot go green on this toolchain | The project's own gate fails on 224 infos; either pin the Flutter version the project was verified on, or move off `material.dart`, or pass `--no-fatal-infos`. Owner decision | check run above |
| P2 | Plan-22 queue/void work (XORD-062/063, M1–M4, POS-BE-034 void) is **uncommitted** and the cloud half is **not on production** | The contract is `APPROVED`, not `READY`; the till must not ship before the platform. Rollout order is cloud first (`docs/plan/release.md`) | `POS_TO_BACKEND.md` POS-BE-034 |
| P3 | Open P1 money/order bugs, status "not started" in `XORDER_QA_FINDINGS.md`: **XORD-065** (voiding one sent line voids all same-item lines), **XORD-067** (note edit drops free-option and combo, allowed on sent lines), **XORD-066** (shift closed on the platform before its remaining orders are sent; >25 queued sales), **XORD-064** (hard reset reachable without PIN; partly addressed by the 2026-11-29 pre-release fixes: re-verify and tick), **XORD-068** (waiter PIN lockout reset by another user's sign-in) | Live on every till today (065, 067) or on the cash path (066) | QA findings section 7 |
| P4 | Decided-but-unbuilt P1s: XORD-008 (Back Office entry not permission-gated), XORD-011 (owner-defined roles), XORD-012/013 (deleted menu items and categories keep appearing), XORD-015 stage 2 (payments to accounts), XORD-022 E/F (21 panes ungated) | Security and data-integrity items the owner marked P1 | QA tracker |
| P5 | Several shipped items were never seen on a till or on paper (XORD-024/025/026 receipt, 027 VAT 0, 031 migration 61, 036 migration 63) | Migrations 61/63/64 were written but not applied to any real database | QA tracker |
| P6 | Unverified tests: `excel_export_test` fails when the date changes (XORD-039) | Flaky gate | QA tracker |

### Waiter app
| # | Item | Why it blocks | Evidence |
|---|---|---|---|
| W1 | **Release build is signed with the debug key** (`android/app/build.gradle.kts`, "TODO: Add your own signing config"), version `1.0.0+1` | Cannot be distributed. Needs an Android keystore and an Apple account (owner's) | file read |
| W2 | Never run on a real phone or tablet, nor against a real till/cloud over a real network | Only widget tests exist (`TEST_REPORT.md` "Not run") | waiter-app TEST_REPORT |
| W3 | 2 failing tests (OS hard-coded) | Red suite on any non-Linux machine; fix the test to read the platform | this run |
| W4 | Waiter-app docs are stale: `API.md` documents a `/v1/pair` route the code no longer has; `PIN_WRONG` 401 vs 403; `FEATURE_INVENTORY.md:79` says uncommitted | Docs are leads, they must match | 2026-11-29 review |
| W5 | Open product questions: Q10 devices per plan and price, Q11 per-waiter reports, Q12 late rounds on the kitchen ticket | Commercial/product decisions, not code | `FEATURE.md` |
| W6 | Waiter changes uncommitted in the tree: `lib/mode.dart`, `lib/state.dart`, `android/settings.gradle.kts`, debug manifest, new `test/cloud_target_test.dart` | Needs review and commit before any build | `git status` |
| W7 | Venue fit: waiter app serves restaurants with tables only; cafés without table service, food trucks and cloud kitchens get nothing from it (domain handbook) | Say so on the release notes | `FEATURE.md` |

## 3. Plan, in order

1. **Get a trustworthy gate (no product risk).** Decide P1 (toolchain pin or infos policy). Fix W3 (read the platform in the test). Ensure `APP_KEY` is set for cloud tests (document in the test README or `phpunit.xml`). Re-run `scripts/check.sh` with `POS_PG_*` so the PostgreSQL suites count.
2. **Close the P1 correctness bugs through `/implement`, one at a time, test first:** XORD-065, 067, 066, 068, then verify and tick 064. Each needs a failing test, a fix, and a mutation check (the project's own practice).
3. **Release order:** commit the plan-22 work in coherent commits; `/release-check` on cloud; owner merges cloud to `main` (deploys xorder.io); only then ship the till build; mark POS-BE-034 `READY`. Branch upgrade: run `pos_migrate` (61, 63, 64) on a copy of a real branch database first (needs the owner's go; never touch `db-backups/`).
4. **Real-world tests nobody has run** (needs people and devices): a till on Windows with a real receipt printer in Arabic and English (XORD-024/025/026); a waiter handheld on Android and iOS against a cloud till on real Wi-Fi, including airplane-mode rounds, a killed app mid-send, two waiters on one table, one till and one waiter settling the same table; a full shift: open, sell cash/card, void, refund, close, cash-up, reprint; clock change at midnight and the business-day rollover.
5. **Waiter release mechanics:** keystore, app id, version, store or MDM distribution, privacy text, device licence limit (Q10).
6. **Docs:** fix waiter `API.md`, inventory rows, run `/project-documentation update waiter-app`; add this report's findings to `XORDER_QA_FINDINGS.md` as new XORD numbers once the owner agrees.

## 4. Things I could not check

- Whether the production cloud already has POS-BE-034 (I did not touch production).
- Whether tills in the field are on an older build whose contract this change would break (additive by design, but not tested against an old till here).
- PostgreSQL behaviour of the cloud migrations (cloud tests run on SQLite).

---

# 2026-12-02 — Full production-readiness review (cloud, till, waiter, databases)

**Scope:** everything that would ship from `feat/floor-sections-timers` (HEAD `1977033a`, one commit ahead of local `main` `48b28a6a`, plus about 110 uncommitted paths). Read-only: four reviewers (cloud schema, POS schema, security of the waiter and table-check services, the uncommitted diff), the release gate, the builds and the test suites. Every Blocker and High below was re-read in the source by the main session before it was listed, unless marked PLAUSIBLE or UNVERIFIED. Nothing was committed, pushed, migrated or deployed. No production system was touched, so **what is live on xorder.io is UNVERIFIED** (no git remote is configured; "main" here is the local branch).

**Verdict: NO-GO for a paying client today.** No cross-tenant leak was found and prices are computed on the server, but six items can lose or misstate money, and the upgrade path for an offline branch can stop every till.

## 5. Findings, ranked

### Blockers
| ID | Where | What happens | Smallest fix | Decision needed |
|---|---|---|---|---|
| XORD-073 | Cloud `PosTableCheckService.php:158`, `PublicOrderController.php:~172` | A diner's QR round is added to the table's open order by updating `total` only; `total_minor` and the check version are not touched. Settle compares payments to `total_minor`, so after waiter 10.00 + QR 5.00 the till can only settle 10.00 and the order completes 5.00 short. A QR-only table has `total_minor` null and cannot be settled. | Recompute the total from the lines under the lock in settle; bump the check version in the QR append. Regression test: QR round after a waiter round. | Approve (order-state change) |
| XORD-074 | Cloud `TableVisitService.php:~52` (`expire`), `WaiterCheckService.php:475`, `config/platform.php:60` (240 min) | A table seated longer than 4 hours reads as free; the next op marks its unpaid NEW order COMPLETED with no payment. Settle and void ignore the limit, so a till with the old check gets `CHECK_CHANGED` for ever. | Never expire a visit that has sent rounds or drafts (or expire it to a state that must be settled). | Approve; what should a forgotten table do? |
| XORD-075 | POS `migrations.dart:4764,4968` (62 `pos_staff`→`pos_users`, 64 `pos_restaurants`→`pos_businesses`); no reader of `schema_migrations` in `lib/` | All tills of an offline branch share one PostgreSQL. A till on a different build than the database fails on its first query with a raw SQL error: one till updated mid-service stops the others. | Startup check of the schema version with an "update this till" screen; written rollout (shop closed, database host first, then every till); `SET LOCAL lock_timeout` in the migrator (64 locks nearly every table in one transaction). | Approve |
| XORD-076 | Cloud `PosPricingEngine.php:161`, `PosOrderService.php:140`; till `outbox_drain.dart` `classify` | New feature "per-item prices for library sizes" (POS-BE-037). A till that predates it charges the library price; the platform prices from the item's own row. Item cheaper than library: the sale is refused `VALIDATION_FAILED` and the till holds it for a person. A size switched off for the item: refused. Dearer: accepted, flagged underpaid. Bites the first time an owner uses the feature with an un-updated till. (Traced by the reviewer; not re-read by the main session.) | Ship the till before owners can use the editor (feature flag or till-version gate), or add the warning `TECHNICAL.md:38-41` promises. POS-BE-037 is in neither contract ledger. | Rollout order |
| XORD-065 | POS `ticket_engine.dart` `voidLine` and every `lineKey` lookup | Voiding one sent line voids every same-item line from other rounds. Plan: `2026-12-02-xord-065-line-identity-plan.md`. | Per-line id | Awaiting approval |
| REL-1 | Working tree | The feature is half-tracked: `2026_11_29_000100_create_menu_item_option_prices_table.php`, `app/Models/MenuItemOptionPrice.php`, `Requests/Concerns/ItemOptionPriceValidation.php` and its test are untracked while tracked code uses them. Untracked build output (root `apps/xorder_pos_*`, `packages/`, `.dart_tool/`, `android/build/`) would be swept in by `git add -A`. | Commit by explicit path; add ignores. | — |

### High
| ID | Where | What happens | Smallest fix |
|---|---|---|---|
| XORD-077 | Cloud `BranchController.php:118-139`; cascades in `2026_09_02_000900:26,52`, `2026_09_22_000200:37`, `2026_09_02_000800:23` | Deleting a branch silently deletes its shifts, cash movements, refunds and invoice counter; its orders survive pointing at nothing. Same class as XORD-043 (terminal delete). | A 409 guard in `destroy` when the branch has shifts, cash movements, refunds or orders. No migration. |
| XORD-078 | POS `postgres_catalog_admin_repository.dart:1434` | `t.restaurant_id` survived the rename to `business_id`: reordering tables in the back office fails on a real database. No test covers it. | One word, plus a PostgreSQL test. |
| XORD-079 | POS migration 67 (`migrations.dart:5122`), `postgres_catalog_repository.dart:143` | Every catalogue load now reads `pos_product_modifier_prices`. The grant is in `LocalBootstrap.tillGrants`; **UNVERIFIED** that an in-place upgrade re-applies grants. If not, an upgraded offline till shows no menu. | Test an upgrade on a copy of a branch database; add the GRANT to the migration as `pos_site_licence` did. |
| XORD-072 / 068 | Cloud `PosWaiter/AuthController.php:65-99`; till `xorder_waiter_link/server.dart` | Cloud: lockout per device/IP only, cleared by any sign-in, right PIN without `pos.operate` is told apart. Till (fixed 2026-12-02): now locks per username, which also lets an unregistered phone on the LAN lock a waiter out for up to 15 min. | One owner decision for both: per-username lockout and its cap. |
| XORD-080 | Cloud `PosTableCheckService.php:382-393` (`actor`) | `acting_user_id` is taken from the till with no ACTIVE filter (orders have one, `PosOrderService.php:497`): a dismissed manager's id still authorises a void. (Reviewer CONFIRMED; not re-read.) | Add the ACTIVE filter. |
| XORD-081 | Cloud `PosTableCheckService.php:66,99,119,152` | Idempotency keys are not bound to the table: a settle replay returns any order of the tenant with that key as success; an op key used on another table answers `duplicate`; two ops with one id in a batch roll back but answer `duplicate` (a `send` lost silently). Settle pays only the first NEW order of a visit and completes the others unpaid (PLAUSIBLE). (Reviewer CONFIRMED the first three; not re-read.) | Match `table_visit_id` on replay; `distinct` on `ops.*.client_op_id`; refuse settle with more than one NEW order. |
| XORD-082 | Cloud `routes/api.php:870,924-940` | Bare `throttle:N,1` shares one per-IP bucket: a venue's tills, waiters and diners behind one router can lock waiter sign-in out by polling. (Mechanism confirmed by the reviewer; venue impact PLAUSIBLE.) | Named buckets per group, keyed by device. |
| XORD-066 (platform half) | Cloud `PosOrderService.php:523-533` | Verified by reading: a sale naming a closed shift is accepted with **no** shift. The till fix (2026-12-02) stops new tills doing it; tills already installed still do. | Attribute a late sale to its shift even when closed (owner decision: it changes a closed shift's totals). |

### Medium
- **Cloud:** no unique constraint on `orders.invoice_number` or `pos_refunds.credit_note_number` (uniqueness rests on a row lock); no index leading with `pos_shift_id` on `orders`, `order_payments`, `pos_cash_movements`, nor on `order_items.menu_item_id` (one additive migration, `CREATE INDEX CONCURRENTLY`); restaurant hard delete likely 500s once a refund exists; staff delete removes waiter shift history; table delete drops an open visit that has only a draft; void leaves `PENDING` orders on a cancelled visit; the kitchen push can fire for a round that rolled back.
- **POS schema:** business/branch/terminal deletes cascade into refunds, shifts, cash movements and business days (no code issues those deletes today; make them RESTRICT); `pos_orders` has no foreign key to business, branch or terminal; payments' `tender_type_id` has no foreign key; SQLite tables are not `STRICT` and the "refund tenders must foot" rule is Dart-only there; two cloud tills of one branch mint the same local invoice number before the platform assigns its own; missing `pos_outbox(order_id)` and `pos_orders(business_day_id)` indexes.
- **Cloud till:** the offline table-ops queue file hard-casts three fields; one bad value discards every table's queued rounds without a message (`platform_ops_queue.dart:68-75`). The branch-sales view calls `/api/pos/branch/sales…`, which exists nowhere on the platform (POS-BE-029 is only PROPOSED); it shows "unavailable".
- **Toolchain:** tests run locally on Flutter 3.50.1; the Windows installer workflow builds with 3.47.0. `scripts/check.sh` stops at analyze on 3.50.1. PostgreSQL suites must run with `--concurrency=1`.
- **Contracts:** the two copies of `BACKEND_TO_POS.md` differ (48 diff lines); `/api/pos/floor` and `/tables/{table}/void` are not on `main`, so the till must ship after the cloud.

### Low
Waiter wire is not branch-fenced (every branch's tables); waiter sessions have no absolute expiry and survive a PIN change; the floor poll prices every table on each request; inactive tender types are accepted; the void audit row is written outside the transaction; LAN handheld shows a wrong size-price estimate (the till prices the line); docs for waiter-app, pos-shifts and library-size-item-prices are stale; QA tracker rows that say "migration 63 = order number" no longer match the code (63 is the parked-ticket version; no order-number column exists).

## 6. What is sound (checked)
- Tenant isolation on the reviewed services; tokens stored hashed; prices, tax and totals never taken from the client; settle and void lock table → visit → order.
- Money is integer minor units on the till and `decimal`/bigint on the cloud; no float column in either schema.
- POS idempotency keys all have tenant-scoped unique indexes on the cloud; unique scopes on the till are correct for a shared PostgreSQL.
- The two new cloud migrations only create tables. No shipped migration was modified. No deploy file changed. No new env key.

## 7. Checks run on 2026-12-02 (real output)
| Check | Result |
|---|---|
| Cloud API whole suite (SQLite, throwaway `APP_KEY`) | 1374 passed (run 2026-12-01; cloud code unchanged since) |
| `pnpm build` (web, landing, menu) | 3 of 3 built |
| `pnpm test` (vitest) | 55 passed |
| `shared_module` `flutter test` | 2706 passed, 79 skipped |
| `xorder_pos_offline` `flutter test` | 865 passed, 1 skipped |
| `xorder_pos_cloud` PostgreSQL, `--concurrency=1` | 299 passed (before the last XORD-066 addition; the changed suite re-run: 6 passed on both engines) |
| `xorder_pos_cloud` SQLite | 291 passed, 8 skipped |
| `xorder_waiter_link` / till waiter link / waiter app | 33 / 27 / 23 passed |
| `shared_module` + offline app PostgreSQL suites, `shared_module` SQLite suites | PostgreSQL, `--concurrency=1 --tags integration`: `shared_module` **1149 passed, 1 skipped**; offline app **6 passed**. SQLite, the 27 suites `scripts/check.sh` lists: **419 passed, 16 skipped**. (A first SQLite run of *every* integration suite showed 203 failures: those suites need PostgreSQL roles and migration replays and are not part of the project's SQLite list; not a product result.) The direct runs leave the checkout's test database `xorder_pos_test_d0cb9620` behind (`check.sh` normally drops it) |
| Release gate (`/release-check`) | A database PASS (2 migrations, both `CREATE TABLE`); B PASS in the repo, live env UNVERIFIED; C tests and builds PASS, CI not run (no remote); **D FAIL** (XORD-073, 074, 080, 081); E PASS (en/ar lines match, no RTL violations in the diff); F unchanged. **NO-GO.** One command (reading `deploy.sh`'s backup step) was refused by the permission system; the file is not in the diff. |

## 7a. Corrections and additions (same day, after a second pass)

- **This review was not purely read-only:** `outbox_drain.dart` and `shift_close_drain_test.dart` were edited during it (the XORD-066 follow-up). After that edit the whole cloud-till suite was re-run: PostgreSQL `--concurrency=1` **301 passed**; SQLite **293 passed, 8 skipped**; analyze 0 warnings, 0 errors.
- **Release gate B is WARN, not PASS:** the secrets scan (B2) was in the command the permission system refused and was **not run**. New `env()` keys: none found.
- **Already on local `main` (so possibly live today, not only release blockers):** XORD-077 (branch cascade, no guard), XORD-074 (`expire`), XORD-072 (waiter sign-in), XORD-082 (bare throttles), XORD-075 (renames 62/64), XORD-078 (`t.restaurant_id`), XORD-065 (void by key). **Only on this branch:** XORD-073, 080, 081 (`PosTableCheckService` is new), XORD-076 and 079 (per-item size prices, migration 67).
- **Two fixes the QA tracker calls implemented are not in this tree:** XORD-036 (order number shared by every till: no `pos_stamp_day_order_number`, no `day_order_number_test.dart`) and XORD-038 (identical items from later rounds merged on the receipt: no `receipt_merge_test.dart`). They were recorded as uncommitted on branches (`fix/receipt-merge-rounds`, the 2026-10-28 work) that do not exist in this repository. XORD-037 (PIN keyboard) and XORD-041 (dropdowns) are present. **The owner should assume 036 and 038 are not shipping** until the work is found or redone.
- **XORD-064 verified:** `test/features/force_reset_gate_test.dart` 18 passed, including "unreachable, soft-reset, then the hard reset is refused" and "the wizard's own hard-reset button is refused while held" (uncommitted work of 2026-11-29).
- **XORD-066 cut-off in time:** the till retries every 30 minutes while anything is unsent (`cloud_sync.dart:42`), sooner after a sale. "Refused five times" is therefore up to about 2.5 hours on an idle till before the close goes without the stuck record. Owner decision, like the XORD-068 lockout.
- XORD-062, 063, 069, 070, 071: fixes and tests are in the uncommitted tree (reviewed 2026-11-29, suites green above) but their QA boxes still read "not started"; they need ticking against the named tests in a separate pass.
- The 2026-12-01 half of this file predates these results: its "open P1" list is superseded by section 5.

## 8. Not done
My three fixes of 2026-12-02 (XORD-066, 067, 068) had no independent review (the code reviewer was told to skip them). Feature docs were not updated (`waiter-app/API.md` sign-in codes are now wrong for the till). The Medium findings have no XORD numbers yet. Nothing was run on PostgreSQL for the cloud; no real device, printer, Windows build or LAN; no upgrade of a real branch database; the till's floor, setup and reset screens in the uncommitted diff were not reviewed; `PosPricingEngine` tax maths and `InvoiceSequenceService` were not reviewed in their own right.

## 9. Order of work proposed
1. Decisions: XORD-073, 074 (table money), 075 (upgrade guard), 076 (rollout of size prices), 065 (line id), 072/068 (lockout), 077 (branch delete).
2. Small safe fixes that need no decision: XORD-078, 080, the queue-file casts, REL-1.
3. Cloud first (`/release-check` again, must reach GO), then the till, then the waiter app (signing, real-device test).
