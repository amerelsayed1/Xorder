# Test report — guest-paging-per-terminal

## Stage 1 — 2026-12-15 (macOS, PHP 8 / SQLite :memory:, Node / Vitest)
Environment: working tree of `feat/floor-sections-timers` (uncommitted, mixed with other dirty files). A throwaway `APP_KEY` was set on the command line (no `.env` read).

| Command | Result |
|---|---|
| `APP_KEY=… php artisan test --filter 'TerminalPagerTest\|PagerLookupTest\|PagerQrTest\|GuestPagingTest\|PosProvisioningTest'` | `{"result":"passed","tests":94,"passed":94,"assertions":979}` |
| `APP_KEY=… php artisan test` (full suite) | `{"result":"passed","tests":1623,"passed":1623,"assertions":9806}` (was 1609 before; +14 new) |
| `vendor/bin/pint --test <changed PHP files>` | failed on `routes/api.php` import order (two imports from the earlier dynamic-qr work); fixed with `pint routes/api.php` (only those two `use` lines moved) |
| `pnpm test` (cloud root, Vitest) | `Tests 120 passed (120)` (was 116; +2 till route, +2 print per till) |
| `pnpm build` | `Tasks: 3 successful, 3 total` |

First run of `TerminalPagerTest`: 13/14; `test_the_dashboard_list_needs_the_plan_feature` got 200 because the test reused a user object that had already loaded its features; fixed in the test (fresh user), not in the code.

### Criteria → tests (`tests/Feature/Pos/TerminalPagerTest.php`)
| AC | Test | Status |
|---|---|---|
| AC-1 | `test_the_till_qr_lists_its_last_paid_orders_newest_first` | passed (API); page on a phone: not yet seen |
| AC-2 | `test_confirming_links_the_phone_and_is_idempotent` | passed |
| AC-3 | `test_another_tills_orders_are_not_offered` | passed |
| AC-4 | `test_unknown_revoked_and_other_restaurants_tokens_are_not_found`, `test_an_order_outside_the_tills_list_cannot_be_confirmed`, `test_another_restaurant_never_sees_these_tills` | passed |
| AC-5 | `test_an_empty_till_lists_nothing` | passed (auto-retry on the page: not seen) |
| AC-9 | `test_the_owner_gets_one_counter_qr_per_active_till`, `test_the_dashboard_list_needs_the_plan_feature`; Vitest `counter codes per till` | passed (API, helpers); browser check below |
| AC-11 | `test_confirming_is_rate_limited` | passed |
| D6 window | `test_the_window_follows_the_time_the_cloud_received_the_sale` | passed |
| F3 paid only | `test_part_paid_and_dine_in_orders_are_not_offered` | passed |
| D7 secret | `test_each_till_gets_a_secret_token_the_till_api_never_returns` | passed |
| noindex | `MenuShellTest` (`/menu/p/{token}`) | passed (in full suite) |
| AC-6, AC-7, AC-8 | Stage 2 / 3 | not built |

Not proven by tests: PostgreSQL index lock and backfill (read only); the guest page on a real phone; printing on paper.
