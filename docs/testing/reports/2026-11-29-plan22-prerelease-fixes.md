# 2026-11-29 — Plan 22 pre-release fixes (A security, B void): test report

**Scope:** working tree on `feat/floor-sections-timers` (HEAD `1977033a`), uncommitted. Plan: `plans/22-cloud-shared-tables.md` §9, approved by the owner 2026-11-29. Nothing committed, pushed or deployed.

## What changed

| Item | Files |
|---|---|
| A1: a pasted link repoints the platform only in a debug build | `apps/xorder-pos/packages/shared_module/lib/features/setup/application/setup_controller.dart` |
| A2: private host = four numeric octets, one helper | `.../core/config/deployment.dart`, `setup_controller.dart` (`baseUrlFrom`) |
| A3: hard reset refused (with reason) when no PIN was checked, a shift is open, sales are unsent, or that is unknown | `.../features/setup/presentation/force_reset_dialog.dart`, `.../core/l10n/app_strings.dart` (4 strings, en + ar) |
| Removed unused `suffix` parameter (analyzer warning) | `.../features/setup/presentation/setup_panes.dart` |
| B1: `POST /api/pos/tables/{table}/void` | `apps/xorder-cloud/apps/api/app/Services/PosTableCheckService.php`, `app/Http/Controllers/Pos/TableCheckController.php`, `routes/api.php` |
| B2/B3: till voids on the platform first; queued round dropped; waste only for rounds the platform had | `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`, `platform_settling_orders.dart`, `lib/wiring.dart`; `packages/shared_module/lib/data/cloud/cloud_api.dart` (`voidTable`) |
| Tests | `PosTableChecksTest.php` (+6), `platform_parked_store_test.dart` (+4), `platform_settling_orders_test.dart` (+5), `force_reset_gate_test.dart` (+1, 2 changed), `setup_wizard_test.dart` (+1, +2 asserts), `deployment_transport_test.dart` (+1) |

## Commands run and their real output

| Command | Result |
|---|---|
| `cd apps/xorder-cloud/apps/api && APP_KEY=<throwaway> JWT_SECRET=<throwaway> php artisan test --filter PosTableChecksTest` | `passed 19, failed 0` |
| same, full suite `php artisan test` (final code, after review fixes) | `passed 1357, failed 0` |
| `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter test` | `+161 ~9: All tests passed!` |
| `flutter analyze` (cloud app) | 0 errors, 0 warnings (15 infos, all pre-existing kinds) |
| `cd packages/shared_module && flutter test` | `+2687 ~79: All tests passed!` |
| `flutter analyze` (shared_module) | 0 errors, 0 warnings |
| `POS_TEST_ENGINE=sqlite flutter test test/features/force_reset_gate_test.dart test/features/setup_wizard_test.dart test/core/deployment_transport_test.dart` | `+81: All tests passed!` |
| `cd apps/xorder_pos_offline && flutter test` | `+865 ~1: All tests passed!`; analyze 0 errors/warnings |
| `cd apps/xorder_pos_waiter && flutter test` | `+21 -2: Some tests failed.` Both failures are in `waiter_flow_test.dart` and expect `mona · linux` but get `mona · macos`. They fail the same way with the branch's waiter `lib` changes stashed, so they are **pre-existing and depend on the machine**, not caused by this work. |

The cloud tests ran with a random key generated for the run. The Doppler config on this machine is scoped `prd` and was deliberately **not** used.

## Review and fixes after review

Read-only `security-reviewer` and `database-reviewer` on the void diff found no blocker. Applied after their reports:
- The idempotency check is repeated under the table lock, and a unique-key race is answered `duplicate`.
- A key reused on another table is refused with 422 (new test).
- Orders are locked in id order.
- One audit row per void at table level, carrying terminal and shift.
- `WaiterCheckService::apply` refuses to write into a visit that closed while it waited.

The advisor separately found:
- A supervisor-approved void sent the cashier's id, which the server would refuse with 403. Fixed: the approver's id is sent (new till test).
- Lines that were only queued were kept in the waste total as drafts. Fixed: they are removed (test asserts a lower total).
- A retry after the platform void landed but the local write failed threw "not known". Fixed with the in-memory `_voided` memo (new test).

After the fixes: `php artisan test --filter "PosTableChecksTest|WaiterWire|TableVisit"` gave `passed 51`; `flutter test test/data/` in the cloud app gave `+112 ~9: All tests passed!`.

**Reported, not changed:**
- The platform trusts the till's `acting_user_id` with no PIN proof. That is the existing design for orders, ops and settle.
- The cashier behind an approved void is not on the platform record.
- `finish()` leaves `PENDING` orders on a cancelled visit. UNVERIFIED whether any attach to a visit.
- `settle` has the same check-before-the-lock retry race.
- A3 closes the one-step hard reset only. The wizard's own hard-reset button (soft reset, then wizard) existed before and is not gated by shift state.

## Not run / not verified

- **C, the real-UI run with the network cut, was not run.** Docker is not running and `apps/xorder-cloud/apps/api/.env.docker` is not in this checkout, so the local platform cannot start. The script is in plan 22 §10.
- `scripts/check.sh` (PostgreSQL suites) was not run.
- SQLite tests cannot prove the void transaction's PostgreSQL locking (`lockForUpdate` on the table and visit, nested `DB::transaction` in `TableVisitService::finish`). This was reviewed by reading only.
- Reason text on the platform: the cashier's note, else `reason <id>`, else `void`. Whether the owner wants the reason label instead is UNVERIFIED.

## QA findings

No `XORD-nnn` item covers these changes; nothing in `docs/qa/XORDER_QA_FINDINGS.md` was ticked.

## Review fixes (H1, H2, H3, M1–M4), later on 2026-11-29

Scope: the fixes the owner asked for after `docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`; what was built is listed in `plans/22-cloud-shared-tables.md` §9, "Review fixes". Uncommitted, not deployed. The contract amendment (`visit_id`, `VISIT_CLOSED`, ops and keys in one transaction) is in `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md`.

**Changed files:**
- Cloud: `apps/xorder-cloud/apps/api/app/Services/WaiterCheckService.php`, `app/Services/PosTableCheckService.php`, `app/Http/Controllers/Pos/TableCheckController.php`, `tests/Feature/Pos/PosTableChecksTest.php` (+4 tests).
- Till, cloud app: `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`, `platform_ops_queue.dart`, `test/data/platform_parked_store_test.dart` (+20 tests).
- Shared code: `lib/data/cloud/cloud_api.dart` (`CloudReply.maybeDelivered`), `lib/domain/models/table_sync_status.dart` (`conflictTables`), `lib/features/floor/floor_screen.dart`, `lib/core/l10n/app_strings.dart` (`tablesConflictsAt`, `forceResetHardHeld`, en + ar), `lib/data/config/reset_hold_store.dart` (new), `lib/app/providers.dart`, `lib/features/setup/application/setup_controller.dart`, `lib/features/setup/presentation/force_reset_dialog.dart`, `hard_reset_dialog.dart`.
- Shared test support: `packages/xorder_pos_test_support/lib/fakes.dart` (override).
- Shared tests: `test/data/cloud_reply_delivery_test.dart` (new, 4), `test/features/force_reset_gate_test.dart` (+3), `hard_reset_test.dart` (+1), `setup_persistence_test.dart` (+1).

The following was run on the final code:

| Command | Result |
|---|---|
| `php artisan test` (full, throwaway `APP_KEY`/`JWT_SECRET`) | `passed 1374, failed 0` |
| `php artisan test --filter "PosTableChecksTest\|WaiterWire\|TableVisit\|Waiter"` | `passed 70` |
| `packages/shared_module`: `flutter analyze` / `flutter test` | 0 errors, 0 warnings (224 infos, deprecations) / `+2702 ~79: All tests passed!` |
| `apps/xorder_pos_cloud`: `flutter analyze` / `flutter test` | 0 errors, 0 warnings / `+184 ~10: All tests passed!` |
| `apps/xorder_pos_offline`: `flutter analyze` / `flutter test` | 0 errors, 0 warnings / `+865 ~1: All tests passed!` |
| `apps/xorder_pos_waiter`: `flutter test` | the same 2 failures as before this work (`mona · linux` vs `macos`), no others |
| `POS_TEST_ENGINE=sqlite flutter test` on the six touched shared suites | `+136: All tests passed!` |
| `POS_TEST_ENGINE=sqlite flutter test test/data` (cloud app) | `+239 ~8: All tests passed!` |

**Not verified:**
- PostgreSQL behaviour of the new outer transaction around `apply()` + the `pos_table_ops` insert (nested transaction becomes a savepoint; a unique violation aborts and is answered as a replay). Read, not run: the tests are SQLite.
- The real-UI run (plan 22 §10) is still not done.
- `scripts/check.sh` was not run (it stops at `flutter analyze` on Flutter 3.50.1, see the review report).
