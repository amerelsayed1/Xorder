# Test plan — dashboard-pos-orders

| AC / rule | Test |
|---|---|
| AC-1 list, newest first, 20/page | `DashboardPosOrdersTest::test_it_lists_till_sales_and_waiter_orders_only`, `test_newest_first_and_twenty_per_page` |
| AC-2 no POS → refused | `test_a_plan_without_pos_is_refused`; menu: `nav.config.test.js` |
| AC-3 orders.view | `test_it_needs_orders_view`; menu: `nav.config.test.js` |
| AC-4 day/month local | `test_day_and_month_are_the_restaurants_local_calendar` |
| AC-5 waiter kept after settlement, shift filter | `WaiterOrderAttributionTest` (4 tests), `test_waiter_and_waiter_shift_filters`, `test_till_shift_filter_and_not_paid_yet` |
| AC-6 split payment | `test_payment_method_matches_any_part_of_a_split_bill` |
| AC-7 till/branch | `test_till_and_branch_filters` |
| AC-8 QR order settled at till excluded | `test_it_lists_till_sales_and_waiter_orders_only`; stays on Orders: `PosOrdersOnDashboardTest::test_a_new_waiter_order_is_not_counted_in_the_orders_badge_but_a_diner_order_is` |
| AC-9 Orders list/counts/export/badge exclude | `PosOrdersOnDashboardTest` (both new tests), `WhatsappTableOrderTest::test_accepting_onto_a_bill_counts_one_order_like_a_system_mode_round` |
| AC-10 export = list, BOM, Arabic | `test_export_holds_exactly_the_filtered_rows`, `test_export_speaks_the_restaurants_language` |
| AC-11 tenant boundary | `test_another_restaurants_orders_and_ids_never_show` |
| AC-12 Arabic/RTL page | **person** (strings exist in both languages; no component tests) |
| Validation | `test_bad_filters_are_validation_errors` |
| Filter options | `test_filter_options_name_the_tenants_tills_waiters_tenders_and_the_periods_shifts` |
| Regressions | full `php artisan test`, `pnpm test`, `pnpm build` |

Gaps: the export throttle is asserted only by `route:list`; the page itself is not rendered in any test; PostgreSQL index locking is reviewed by reading.
