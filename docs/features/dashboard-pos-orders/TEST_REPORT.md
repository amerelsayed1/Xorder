# Test report — dashboard-pos-orders

2026-12-27 · Uncommitted on `feat/floor-sections-timers` at `3caa61f5` (the uncommitted sticky-footer CSS is also in the tree) · macOS, PHP tests on SQLite `:memory:` run with `doppler run --` (without it every request 500s with `MissingAppKeyException`), pnpm 9.12.0

## Commands and results
| Command (from `apps/xorder-cloud/apps/api` unless noted) | Result |
|---|---|
| `doppler run -- php artisan test --filter='WaiterOrderAttributionTest\|WaiterWireTest\|PosTableChecksTest\|WaiterShiftTest'` | passed: 93 tests, 795 assertions |
| `doppler run -- php artisan test --filter=DashboardPosOrdersTest` | passed: 16 tests (after one test fix, below) |
| `doppler run -- php artisan test` (full, final) | **passed: 1,644 tests, 10,000 assertions, 145 s** (1,623 on 2026-12-26) |
| `cd apps/xorder-cloud && npx -y pnpm@9.12.0 test` | Test Files 17 passed (17); Tests 124 passed (124) |
| `cd apps/xorder-cloud && npx -y pnpm@9.12.0 build` | landing, menu, web built; Tasks: 3 successful, 3 total |
| `php artisan route:list --path=dashboard/pos/orders` | 3 routes, export throttled |

## Failures met on the way, and what was done
| Failure | Cause | Action |
|---|---|---|
| 46 errors, `MissingAppKeyException` | ran without Doppler | re-ran with `doppler run --` |
| `DashboardPosOrdersTest` filter options | claim seeds default Arabic tenders (نقدي, بطاقة) | the test asserts "contains" |
| `WhatsappTableOrderTest::test_accepting_onto_a_bill…` badge 1 → 0 | the merged bill is `source = waiter`, now off the Orders page (approved rule) | test updated, and now also checks it is on POS orders |
| `PosOrdersTest::test_the_order_carries_its_customers_name…` | till sale's customer was only visible on Orders | customer name and phone added to POS order rows and CSV; test reads POS orders |
| `PosOrdersTest::test_the_dashboard_list_shows_a_till_sale_paid…` | row had no `payment_status`; a planned `paid` = "has till shift" was wrong for unpaid till tickets | `payment_status` from the payments; test reads POS orders |
| `OrderReceiptSheetTest::test_the_list_is_unchanged…` | compared the Orders list with a till sale that is no longer listed | same list-versus-sheet comparison on a diner order |
| `PosOrdersOnDashboardTest` (S2-1 test) | asserted till sales on the Orders page | rewritten to the approved rule (2 tests) |

## Not covered
- **The page in a browser** was not opened. Signing in locally needs the database Doppler points at, which I did not inspect or seed. Strings exist in English and Arabic; layout uses logical CSS. A person should check the page once, in both languages, light and dark.
- **PostgreSQL:** index lock behaviour is reviewed by reading only (`DATABASE.md`).
- **Export throttle:** checked by route list only.
