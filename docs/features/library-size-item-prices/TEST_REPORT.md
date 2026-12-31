# Test report — library-size-item-prices

Date 2026-11-29 · macOS, PHP CLI, SQLite `:memory:` (phpunit.xml), throwaway `APP_KEY`/`JWT_SECRET` env vars (no `.env`, no Doppler) · Tree: monorepo `1977033a` plus uncommitted changes, including another session's POS-BE-034 work in `WaiterCheckService`, `PosTableCheckService`, `TableCheckController`, `routes/api.php`.

| Command (from `apps/xorder-cloud/apps/api`) | Result |
|---|---|
| `php artisan test --filter LibrarySizeItemPricesTest` (first run) | 11/12 passed: the waiter test failed on test setup (restaurant without currency); fixed in the test |
| same, after fix | `passed`, 12 tests, 88 assertions |
| `php artisan test` (full suite, before the review fixes) | `passed`, 1369 tests, 7452 assertions |
| `php artisan test --filter 'LibrarySizeItemPricesTest\|GlobalExtrasTest\|VariantPricingTest\|DinerOrderPricingTest'` (after review fixes) | `passed`, 49 tests, 239 assertions |
| `php artisan test` (full suite, final code) | `passed`, 1370 tests, 7459 assertions |
| `apps/web`: `vite build` | built, exit 0 (only the existing chunk-size warning) |

Review (independent `code-reviewer`): found that the waiter menu priced shared size groups against the first product's base, and that a size switched off in the library still counted as "on sale". Both fixed and covered by tests (`…waiter_menu…` group delta assertions; `test_a_size_off_in_the_library_cannot_be_the_last_one_on_sale`).

Not run / not covered:
- The item editor screen (AC-8) was not opened in a browser: the local API returns 500 (no local database), and there is no JS test framework. **Needs a person** in Arabic and English.
- PostgreSQL: migration reviewed by reading only.
- POS and waiter Flutter apps: not changed, not tested (stage 7).
- Waiter rounds and cloud-POS table rounds end to end: covered only through the shared `orderedOptionGroups()` path and a direct `PosPricingEngine::unitPrice` call.

## POS (stage 7), 2026-11-29
Commands from `apps/xorder-pos`, all with `--no-pub` (the lockfile is another session's edit):

| Command | Result |
|---|---|
| `packages/shared_module`: `flutter test test/domain/library_size_prices_test.dart` | 4 passed |
| `packages/xorder_waiter_link`: `flutter test test/modifier_overrides_test.dart` | 2 passed |
| `packages/shared_module`: `flutter test test/features/waiter_link/till_waiter_backend_test.dart` | first run 1 failure (my expectation for an unsold size's delta was wrong: it carries the library figure); after fixing the test, 21 passed |
| `apps/xorder_pos_cloud`: `flutter test test/data/library_size_prices_bundle_test.dart` | 3 passed |
| `apps/xorder_pos_cloud`: `POS_TEST_ENGINE=sqlite flutter test test/data/library_size_prices_seed_test.dart` | first run failed (test bundle lacked a terminal, so the seeder skipped it); after fixing, 1 passed — exercises `sqliteUpgrades[67]` |
| same with `POS_PG_HOST=127.0.0.1 POS_PG_USER=$USER` (the fixture's own `xorder_pos_test_<checkout>` database) | 1 passed |
| full unit suites (no database): `xorder_waiter_link` 28 passed; `shared_module` 2696 passed, 79 skipped; `xorder_pos_cloud` 184 passed, 10 skipped; `xorder_pos_offline` 865 passed, 1 skipped; `xorder_pos_waiter` 2 failed | waiter failures expect a device name ending `linux` and get `macos` (`test/waiter_flow_test.dart:53`): host-platform dependent, not this change |
| `flutter analyze` in the five members | no errors or warnings; only existing `deprecated_member_use` infos, none in files this change touched |

**Not verified:** the PostgreSQL grant suites (`till_grants_enforced_test`, `admin_grants_enforced_test`, `grants_cover_usage_test`, `sqlite_schema_test`) gave no clean result: two other sessions' `flutter test` runs (setup/reset suites and a `run_pg.sh`) were resetting the same per-checkout test database at the same time (`tuple concurrently updated`, `relation "pos_businesses" does not exist`). The same failure appeared with this change's grant edit reverted. Re-run `scripts/check.sh` when no other PostgreSQL suite is running. `scripts/check.sh` itself was not run. The handheld's screens and the till's sale sheet were not opened.
