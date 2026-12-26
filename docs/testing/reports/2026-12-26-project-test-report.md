# Project test report

## Date, scope and environment
- Date / time: 2026-12-26
- Scope: `all build pg`: cloud API, Vue unit tests and builds, every POS member including the PostgreSQL suites and the SQLite (cloud-till) pass, harness. The owner asked for the full run ("Re-run full tests … cloud and POS suites") and consented to the PostgreSQL suites in this session.
- Repos: one monorepo, branch `feat/floor-sections-timers` @ `baacf5a6` (5 commits ahead of `main`). **Uncommitted changes: yes**, 448 paths in `git status` (292 tracked files changed, +16,314 / −1,263, plus new files incl. 5 cloud migrations dated 2026-12-14/15). The working tree as it stands is what was tested.
- Tool versions: PHP 8.3.19, Composer 2.8.8, Node v24.22.0, pnpm 12.31.0 (shell; repo pins `pnpm@9.12.0`), Flutter 3.50.1, Dart 3.14.0.
- Databases: cloud on SQLite `:memory:` (`phpunit.xml` forces `DB_CONNECTION=sqlite`, `DB_DATABASE=:memory:`, checked before running; random `APP_KEY` in the shell only). POS on local PostgreSQL at `127.0.0.1:5432`, only the fixture's throwaway database `xorder_pos_test_d0cb9620`, dropped by the script at the end ("Dropped 1 of 1"); SQLite pass on encrypted temp files. No `.env*` file read; no production access.

## Summary
| Suite | Command | Result | Passed | Failed | Skipped | Duration |
| --- | --- | --- | --- | --- | --- | --- |
| Cloud API | `APP_KEY=base64:<random> php artisan test` | Passed | 1,623 (9,806 assertions) | 0 | 0 | 136 s |
| Vue unit tests | `pnpm test` (Vitest) | Passed | 120 (16 files) | 0 | 0 | 16 s |
| Vue builds (first try) | `pnpm build --force` (shell pnpm 12.31) | Failed (environment) | 0 of 3 completed | 2 (`web`, `landing`) | `menu` cancelled with the run | 3 s |
| Vue builds (after restoring deps) | `npx pnpm@9.12.0 install --frozen-lockfile` then `npx pnpm@9.12.0 build --force` | **Passed** | 3 of 3 (landing, menu, web) | 0 | — | 5 s (chunk-size warnings in `landing` and `web`, as before) |
| POS analyze | `flutter analyze --no-fatal-infos` per member (in `check.sh`) | Passed | 0 errors, 0 warnings | — | infos: shared 243, offline 219, cloud 17, waiter 13, link 0 | — |
| POS `shared_module` unit | `flutter test --exclude-tags integration` | Passed | 2,931 | 0 | 2 | 2 min 01 s |
| POS `shared_module` PostgreSQL | `flutter test --tags integration --concurrency=1` | Passed | 1,188 | 0 | 1 | 14 min 50 s |
| POS `xorder_pos_offline` | unit / PostgreSQL | Passed | 868 / 6 | 0 | 0 | 55 s / 3 s |
| POS `xorder_pos_cloud` | unit / PostgreSQL | Passed | 235 / 180 | 0 | 0 | 9 s / 1 min 01 s |
| POS `xorder_waiter_link` | unit | Passed | 33 | 0 | 0 | <1 s |
| POS `xorder_pos_waiter` | unit | Passed | 25 | 0 | 0 | 3 s |
| POS on SQLite (cloud till) | `POS_TEST_ENGINE=sqlite flutter test --concurrency=1` (shared suites / cloud `test/data`) | Passed | 422 / 345 | 0 | 16 / 8 | 1 min 26 s / 19 s |
| POS whole script | `scripts/check.sh` | Passed ("All checks passed.", exit 0) | — | — | — | 24 min 31 s |
| Harness | `bash scripts/harness/verify.sh` | Docs check failed (exit 1) | — | 420 citation problems | — | 1 s |

## Failures and triage
| Test | Class | Likely cause | Evidence |
| --- | --- | --- | --- |
| Vue build `@xorder/web`, `@xorder/landing` | environment | `node_modules` missing in `apps/web` and `apps/landing` ("sh: vite: command not found", "Local package.json exists, but node_modules missing"); root `node_modules` has only 4 entries. Not a code failure. Resolved with owner approval: `npx pnpm@9.12.0 install --frozen-lockfile` restored the folders (`pnpm-lock.yaml` unchanged per `git status`) and the re-run built all three apps. | build log, `apps/xorder-cloud/package.json:4` |
| Harness docs check | docs, not code | 420 doc citations to paths that no longer exist, mostly pre-monorepo POS paths (e.g. `docs/modules/shifts-and-cash.md:25` → `apps/xorder-pos/lib/data/cloud/outbox_drain.dart`). Was 422 on 2026-12-14. | `verify.sh` output |

No test failed. Nothing needed a rerun.

## Baseline comparison
Baseline 2026-10-20: cloud 1024 passed / 4966 assertions; POS analyze clean, 2670 passed + 69 skipped.
Previous full run 2026-12-14 (`2026-12-14-project-test-report.md`) is the closer comparison:
- Cloud API: 1,400 → **1,623** tests (+223), 7,784 → 9,806 assertions. New test files in the working tree include `DynamicQrTest`, `JwtIssuerBindingTest`, `TerminalPagerTest`, `PosFreeBillTest`, `WaiterSignInLockoutTest`, `InheritedSizeGroupPriceTest`, `OldTillLibrarySizePriceTest`, `DinerTableQuoteTest`.
- Vue unit: 55 (6 files) → **120 (16 files)**.
- POS `shared_module`: unit 2,750 → **2,931**; PostgreSQL 1,166 → **1,188**. Offline 867/6 → 868/6. Cloud 191/114 → **235/180**. Waiter 23 → 25. SQLite pass 419/246 → **422/345**; skips unchanged (16/8, PostgreSQL-only tests that skip themselves).
- Analyzer infos rose slightly (shared 228 → 243, offline 218 → 219, cloud 15 → 17); still no errors or warnings.
- Regressions: **none**.

## Not run
- POS `integration_test/` (needs a desktop device); not requested.
- Cloud tests against PostgreSQL: none exist; the 5 new migrations (`2026_12_14_000100` … `2026_12_15_000400`) are proven on SQLite only.

## Coverage gaps (indicative; no coverage tool configured)
- Cloud migrations: SQLite-only. PostgreSQL locking, index build time and constraint behaviour of the 5 new migrations need review by reading before any push to `main`.
- Vue: unit tests cover helpers and stores; no component or end-to-end tests.
- POS: cloud-till sync against a real platform is covered only by fakes; no end-to-end run against a local API was part of this pass.

## Risks and next actions
- All of this passes on an **uncommitted** tree; nothing is protected by a commit or a remote.
- Before any release: review the 5 migrations for PostgreSQL safety, then `/release-check`.
- Harness doc citations (420) remain a documentation follow-up.
