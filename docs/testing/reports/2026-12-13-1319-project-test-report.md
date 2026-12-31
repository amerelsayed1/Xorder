# Project test report: 2026-12-13, 13:19

Regression pass after the UI polish of the landing site, the diner menu and the dashboard on the same day (unslop pass, not committed). Scope: all suites plus the Vue builds. The PostgreSQL suites were not run.

## Date, scope and environment

- Branch `feat/floor-sections-timers`, HEAD `baacf5a6`. The working tree was dirty: 67 changed paths under `apps/xorder-cloud` and 79 under `apps/xorder-pos`. These changes are part of what was tested. They include about 65 UI-polish files: icons, radii, font weights, motion and labels.
- PHP 8.3.19 · Composer 2.8.8 · Node 24.22.0 · pnpm 12.16.1 · Flutter 3.50.1 · Dart 3.14.0.
- `apps/xorder-cloud/apps/api/phpunit.xml` forces `DB_CONNECTION=sqlite` and `DB_DATABASE=:memory:`, checked before the run. No `.env*` file was read.

## Summary

| Suite | Command | Result | Counts | Time |
|---|---|---|---|---|
| Cloud API, first run | `php artisan test` | **Failed (environment)** | 1,081 passed, 276 failed out of 1,400 | 88 s |
| Cloud API, rerun | `APP_KEY=base64:<random, in shell only> php artisan test` | **Passed** | 1,400 passed, 7,784 assertions | 101 s |
| Vue unit tests | `pnpm test` (Vitest 5.1.0) | Passed | 6 files, 55 tests | 1.5 s |
| Vue builds | `pnpm build` (landing, menu, web) | Passed | 3 of 3 tasks | 3.6 s |
| POS analysis | `flutter analyze` | Exit 1, info only | 473 issues, of which 0 are errors and 0 are warnings | 9 s |
| POS `shared_module` | `env -u POS_PG_HOST flutter test` | Passed | 2,721 passed, 79 skipped | 117 s |
| POS `xorder_pos_offline` | same | Passed | 865 passed, 1 skipped | 76 s |
| POS `xorder_pos_cloud` | same | Passed | 185 passed, 10 skipped | 17 s |
| POS `xorder_pos_waiter` | same | Passed | 23 passed | 8 s |
| POS `xorder_waiter_link` | same | Passed | 33 passed | 3 s |
| Harness | `bash scripts/harness/verify.sh` | Structure OK, docs check failed (exit 1) | 422 citation problems, 20 feature folders missing docs, 16 features missing from the inventory | — |

POS total: **3,827 passed, 90 skipped, 0 failed**.

## Failures and triage

- **The first API run failed for an environment reason.**
  - 273 tests failed with `Illuminate\Encryption\MissingAppKeyException: No application encryption key has been specified`.
  - 3 tests in `Tests\Feature\SecurityHardeningTest` failed with a `TypeError` from `Illuminate\Auth\Passwords\Da…` (the password-reset token repository). That repository is built from the app key, so the same missing key causes it: `test_password_reset_failure_is_generic_and_does_not_enumerate`, `test_forgot_password_for_existing_user_does_not_error_or_enumerate` and `test_reset_link_points_at_the_tenant_dashboard`.
  - The cause is that `phpunit.xml` sets no `APP_KEY`, so the suite depends on the developer's local `.env`. That file was not read. Earlier today's report also ran with a temporary key.
  - With a random key given only in the shell, the full suite passed: 1,400 of 1,400. This is **not a product bug**.
  - Proposed follow-up, not done: add a fixed test-only `APP_KEY` to `phpunit.xml` so the suite does not depend on `.env`.
- **No deterministic failures and no flaky tests.**
- `flutter analyze` exits 1 because of info-level findings only: deprecations and style. This matches this morning's run.

## Baseline comparison

| Suite | This morning ([2026-12-13 report](2026-12-13-project-test-report.md)) | Now | Change |
|---|---|---|---|
| Cloud API | 1,400 passed, 7,784 assertions | 1,400 passed, 7,784 assertions | none |
| Vitest | 55 | 55 | none |
| POS shared / offline / cloud / waiter / link | 2,721+79 skipped / 865+1 skipped / 185+10 skipped / 23 / 33 | same | none |
| `flutter analyze` | 473 info | 473 info | none |
| Harness doc problems | 422 | 422 | none |

Against the 2026-10-20 skill baseline (1,024 API tests, 2,670 POS tests passed with 69 skipped), the API has 376 more tests and POS has 1,157 more passing tests and 21 more skips. The trees differ between those runs.

The UI polish introduced **no regressions in any automated suite**. There are no Vue component tests, so this says nothing about how the polished screens look.

## Not run

- POS PostgreSQL suites (`scripts/check.sh`). They need consent and a local PostgreSQL.
- POS `integration_test/`. It needs a desktop device and a database.
- E2E or visual tests of the Vue apps. None exist.
- In the browser, the landing page and the diner menu were checked on the local Docker stack (`localhost:8080`, `mahsoub-restaurnt.localhost:8080/menu/`). The dashboard, the English locale and dark mode were **not** checked visually.

## Coverage gaps (indicative; no coverage tool configured)

- The Vue apps have unit tests for helpers only: money, quantity, dates, safeUrl, digits and the auth store. There are no component tests. The polish changes (the new `Icon` wrapper in the menu, 8 new shared icons, radius and weight changes) are covered only by the builds passing.
- Cloud tests run on SQLite. PostgreSQL-specific behaviour (locks, constraints, migrations) is unverified.
- The POS PostgreSQL and offline-sync paths are covered only when the `pg` run is done.

## Risks and next actions

1. Make the API suite self-contained: add a test-only `APP_KEY` to `phpunit.xml`. Needs approval because it is a test-config change.
2. Check the dashboard and the English menu visually before committing the polish.
3. The P1 findings from this morning's report (XORD-065 line voids, the cloud POS replay and disk-write issues, stale settlement, the menu confirming an order early) remain open. This run does not change them.
4. Nothing is committed or pushed.
