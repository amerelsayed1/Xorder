# Project test report

## Date, scope and environment
- Date / time: 2026-12-14
- Scope: `all build pg` — cloud API, Vue unit tests and builds, every POS member including the PostgreSQL suites and the SQLite (cloud-till) pass, harness. The owner asked for the full run ("run full test … cloud pos"); the PostgreSQL suites were consented to the same day.
- Repos (one monorepo): branch `feat/floor-sections-timers` at `baacf5a6`, **with uncommitted changes**: 67 paths under `apps/xorder-cloud`, 101 under `apps/xorder-pos`. They are part of what was tested, including this session's XORD-036 (daily order number, migration 69), XORD-037/038/040 (brought in from old branches), the `check.sh` analyze change and the waiter Gradle upgrade.
- Tools: PHP 8.3.19, Composer 2.8.8, Node v24.22.0, pnpm 12.16.1, Flutter 3.50.1 (stable), Dart 3.14.0.
- Databases: cloud on SQLite `:memory:` (`phpunit.xml` forces `DB_CONNECTION=sqlite`, `DB_DATABASE=:memory:`, checked before running). POS on local PostgreSQL 16 at `127.0.0.1:5432`, only the fixture's own throwaway database `xorder_pos_test_d0cb9620`, dropped by the script at the end (1 of 1); SQLite pass on encrypted temp files. No `.env*` file was read; no production access.

## Summary
| Suite | Command | Result | Passed | Failed | Skipped | Duration |
| --- | --- | --- | --- | --- | --- | --- |
| Cloud API | `APP_KEY=base64:<random, shell only> php artisan test` | Passed | 1,400 (7,784 assertions) | 0 | 0 | 138 s |
| Vue unit tests | `pnpm test` (Vitest) | Passed | 55 (6 files) | 0 | 0 | 1.4 s |
| Vue builds | `pnpm build --force` (landing, menu, web) | Passed | 3 of 3 | 0 | — | 4.5 s |
| POS analyze | `flutter analyze --no-fatal-infos` per member (in `scripts/check.sh`) | Passed | 0 errors, 0 warnings | — | infos: shared 228, offline 218, cloud 15, waiter 13, link 0 | — |
| POS `shared_module` unit | `flutter test --exclude-tags integration` (in `check.sh`) | Passed | 2,750 | 0 | 2 | 2 min 19 s |
| POS `shared_module` PostgreSQL | `flutter test --tags integration --concurrency=1` | Passed | 1,166 | 0 | 1 | 17 min 15 s |
| POS `xorder_pos_offline` | unit / PostgreSQL | Passed | 867 / 6 | 0 | 0 | 1 min 16 s / 4 s |
| POS `xorder_pos_cloud` | unit / PostgreSQL | Passed | 191 / 114 | 0 | 0 | 7 s / 54 s |
| POS `xorder_waiter_link` | unit | Passed | 33 | 0 | 0 | <1 s |
| POS `xorder_pos_waiter` | unit | Passed | 23 | 0 | 0 | 3 s |
| POS on SQLite (cloud till) | `POS_TEST_ENGINE=sqlite flutter test --concurrency=1` (shared suites / cloud `test/data`) | Passed | 419 / 246 | 0 | 16 / 8 | 1 min 49 s / 22 s |
| POS whole | `bash scripts/check.sh` | **"All checks passed."**, exit 0 | 5,815 | 0 | 27 | 27 min 44 s |
| Harness | `bash scripts/harness/verify.sh` | Structure OK, docs check failed (exit 1) | — | 422 citation problems | — | — |

## Failures and triage
No test failed.

- **Harness (docs, not code):** 422 citations point at paths that no longer exist, mostly pre-monorepo POS paths such as `apps/xorder-pos/lib/...` now under `packages/shared_module/` (example: `docs/modules/shifts-and-cash.md:25` → `apps/xorder-pos/lib/data/cloud/outbox_drain.dart`). Several feature folders are not in `docs/FEATURE_INVENTORY.md`, among them `shift-order-number`, `pos-pin-keyboard` and `receipt-merge-rounds` from this session. Same count as 2026-12-13.
- **Cloud API needs an `APP_KEY`:** `phpunit.xml` sets none, so without one 273+ tests fail with `MissingAppKeyException` (2026-12-13 report). Given a random key in the shell only; not a product bug.
- **Vue build warnings:** landing and web each emit a chunk over 500 kB after minification. A warning, not a failure.

## Baseline comparison
Baseline 2026-10-20: cloud 1,024 passed / 4,966 assertions; POS analyze clean, 2,670 passed + 69 skipped.
- Deltas: cloud +376 tests (1,400 / 7,784; same as 2026-12-13). POS `shared_module` unit 2,750 (2,721 on 2026-12-13 without a database: +23 from XORD-037/038/040, +6 from XORD-036). POS PostgreSQL 1,166 passed, 0 failed (the XORD-029 shared-database failures, 505 on 2026-11-07, did not recur here or in the earlier run today).
- POS analyze is **not** clean in the baseline's sense: 0 errors and 0 warnings, but 474 info notes across members (Flutter 3.50.1 deprecations and lints). `check.sh` now tolerates infos (`--no-fatal-infos`, changed today, uncommitted).
- Regressions: none.

## Not run
- POS `apps/xorder_pos_cloud/integration_test/` — needs a desktop device and a database; not asked for.
- Real devices: no till, printer, keyboard, handheld or browser session was driven; nothing seen on screen or paper.
- Cloud PostgreSQL behaviour — the API suite runs on SQLite only; migrations were not run on PostgreSQL.
- Waiter APKs — built earlier today (debug, both flavors) but not installed; not part of this run.

## Coverage gaps (indicative; no coverage tool configured)
- Vue: 55 unit tests on helpers only (money, quantity, dates, safeUrl, digits, auth); no component or page tests.
- Cloud: PostgreSQL-specific behaviour (constraints, locks, JSON operators) unproven by the SQLite suite.
- POS: report suites (`reports_test`, `finance_reports_test`, `tax_lines_schema_test`) use PostgreSQL-only SQL and are not in the SQLite pass; they fail if forced onto SQLite (checked today), so a cloud till cannot run those reports through the same code unless that is intended.
- Contract between cloud and POS: no end-to-end test across both.

## Risks and next actions
1. Commit decision: everything tested is uncommitted on `feat/floor-sections-timers`, mixed with others' work; nothing reaches `main` without `/release-check`.
2. Give the API suite a fixed test-only `APP_KEY` in `phpunit.xml` (needs approval).
3. Repoint the 422 stale doc citations and add the missing features to `docs/FEATURE_INVENTORY.md` (`/project-documentation`).
4. A person checks XORD-036/037/038/040 on a real till and printed receipt, in Arabic.
