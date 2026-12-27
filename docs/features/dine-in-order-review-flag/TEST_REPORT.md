# Test report: dine-in-order-review-flag

**Date:** 2026-12-28.

**Environment:** macOS developer machine, branch `feat/floor-sections-timers` at base `ac3bdbc4` plus the uncommitted feature. The tree also holds other uncommitted work. The cloud tests ran on SQLite `:memory:` with a throwaway `APP_KEY` exported per run; nothing was written to `.env`. No PostgreSQL was used, for cloud or POS.

## Final run (after the review fixes)

| Command | Result |
|---|---|
| `cd apps/xorder-cloud/apps/api && php artisan test` | 1752 passed, 10731 assertions, 0 failed |
| `… php artisan test --filter 'RoundReviewFlagTest\|PosRoundCheckTest\|WaiterRoundCheckTest'` | 36 passed, 209 assertions (18 + 12 + 6) |
| `cd apps/xorder-cloud && pnpm build` | 3 of 3 tasks successful (web, landing, menu) |
| `cd apps/xorder-pos/packages/shared_module && flutter test` | 3270 passed, 85 skipped (PostgreSQL-tagged, no `POS_PG_HOST`) |
| `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter test` | 325 passed, 14 skipped |
| `cd apps/xorder-pos/apps/xorder_pos_offline && flutter test` | 872 passed, 1 skipped |
| `cd apps/xorder-pos/apps/xorder_pos_waiter && flutter test` | 27 passed |
| `cd apps/xorder-pos/packages/xorder_waiter_link && flutter test` | 37 passed |
| `flutter analyze` in each of the five members | 0 errors and 0 warnings. The infos are repo-wide Flutter deprecations plus older `prefer_initializing_formals`; none are new beyond the standard localization delegates in the new widget test. |

The new POS tests:
- `platform_round_check_test.dart`: 7 tests.
- `round_to_check_test.dart`: 7 tests.
- `till_waiter_backend_test.dart`: 2 tests.
- `waiter_link_test.dart`: 4 tests.
- `waiter_flow_test.dart`: 2 tests.

## Not run or not covered

- **PostgreSQL** (`scripts/check.sh`). The migration and the PostgreSQL-tagged POS suites did not run on PostgreSQL. The migration was reviewed by reading.
- **AC-11.** Nobody has looked at it on a real cloud till, a handheld or a phone, in either language.
- **The menu's location prompt (stage 5)** has no JS test framework. Only the build was checked.
- **The cloud waiter flavor** was not run against a live platform. The platform side is proven by `WaiterRoundCheckTest`, and the client by the wire tests.
- **Nits the review raised, left as they are:**
  - `new_customer` can be defeated by pre-registering a phone through the public customers route, or by an order refused with 422 and then retried.
  - The `checked_by_*` foreign keys have no index.
  - Several banners can squeeze the cart's line list.
  - The LAN wire drops `placed_at`.
  - The English marker "Check" can read as "the bill".
