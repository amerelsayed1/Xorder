# Technical plan — dashboard-pos-orders

Status: **built, uncommitted** · plan approved and built 2026-12-27 · Spec: `FEATURE.md` (AC-1…AC-12, BR-1…BR-8) · Verified against: monorepo `3caa61f5` (plus the uncommitted sticky-footer CSS, unrelated)

## Owner answers (2026-12-27), folded into the spec
- **Shift filter covers both** till shifts and waiter shifts: two separate filters.
- Unpaid waiter orders: the till-shift filter offers **"not paid yet"**.
- Waiter filter works **from the release on**; older waiter orders show "waiter unknown". No backfill.
- Export stays **CSV with a BOM**, opening in Excel like the Orders export. No new package.
- Totals above the list (old Q4): not requested, left out.

## Re-checked in source
| Claim | Source |
|---|---|
| Orders are created in exactly three places, with `source` `whatsapp`/`system` (diner), `pos` (till), `waiter` (handheld) | `PublicOrderController.php:148-151`, `PosOrderService.php:198-206`, `WaiterCheckService.php:645-651` |
| A waiter order records the waiter only in `acting_user_id` (`:658`); table settlement overwrites it with the cashier | `PosTableCheckService.php:288` |
| Sending rounds does not require an open waiter shift (no shift reference in `WaiterCheckService`); the open shift is found with `WaiterShiftService::open()` | `WaiterShiftService.php:18-26` |
| The Orders list, its tab counts and its export all go through one `scopedQuery()`, so one exclusion covers BR-6 | `Dashboard/OrderController.php:40-48, 57, 135, 205` |
| Orders routes: `feature:system_ordering|pos|whatsapp_ordering` + `can:orders.read` (= `orders.view`) | `routes/api.php` order group, `AppServiceProvider.php:164` |
| Filter option sources are behind **other** capabilities: tills `pos.provision`, shift detail `analytics.view`, tender types `settings.view` | `routes/api.php:741-800` |
| Indexes on `orders`: `(restaurant_id, status)`, `(restaurant_id, created_at)`, `(pos_terminal_id, received_at)`. **None** on `pos_shift_id`, `source` or the waiter | migrations `2026_07_11_000100`, `2026_12_15_000400` |
| `pos_shift_id` has no foreign key (by design) | `2026_09_02_000600…:42` |

**Discrepancy with FEATURE.md:** none on behavior. The new issue is described below under "Orders page for POS-only plans".

## Design
### Data: one migration, additive (needs approval)
`2026_12_27_000100_add_waiter_attribution_to_orders_table`:
- `orders.waiter_user_id` nullable unsigned bigint, and `orders.pos_waiter_shift_id` nullable unsigned bigint. **No foreign keys**, following `pos_shift_id`: adding a foreign key makes PostgreSQL check every existing row under a lock that blocks order writes. A deleted user leaves a dangling id, which the list shows as "waiter unknown".
- Indexes: `(restaurant_id, source, created_at)` (the page's main query and the Orders-page exclusion), `(restaurant_id, pos_shift_id)`, `(restaurant_id, waiter_user_id)`, `(restaurant_id, pos_waiter_shift_id)`.
- On PostgreSQL, adding nullable columns without a default is instant. **The four index builds lock order writes while they run**, so deploy at a quiet hour, the same rule as the pending `2026_12_15_000400`. They could ship in the same quiet window.
- `down()` drops the indexes, then the columns. No backfill (owner decision).

### Waiter attribution
In `WaiterCheckService`, only when it creates the order (`$order === null`, `:643-658`), set `waiter_user_id = $user->id` and `pos_waiter_shift_id = WaiterShiftService::open($restaurant, $user)?->id`. Later rounds and settlement never write either column.

### API (new, read-only, dashboard)
Inside the existing `feature:pos` group, with `can:orders.read`:
- `GET dashboard/pos/orders`: rows where `source IN ('pos','waiter')`, tenant-scoped (`RestaurantScope`), newest first, 20 per page. Filters:
  - `day=Y-m-d` *or* `month=Y-m`, in the restaurant's local day and month (reusing the Orders page's timezone code);
  - `waiter_id`, `waiter_shift_id`;
  - `shift_id` (till shift) or `shift=unpaid` (`pos_shift_id IS NULL`);
  - `terminal_id`, `branch_id`;
  - `tender_type_id`, matching when any `order_payments` row has it.
  Unknown or foreign ids return no rows (AC-11). Each row: invoice number, time, source, table, till, branch, cashier, waiter, total, status, payment methods. Read-only detail uses the existing `GET dashboard/orders/{order}`.
- `GET dashboard/pos/orders/export`: the same filters, CSV with a BOM, `throttle:10,1`, reusing the Orders export's `CsvSafe` row writer.
- `GET dashboard/pos/orders/filters`: the options for the dropdowns, names and ids only: tills, branches, waiters, tender types, plus till shifts and waiter shifts **for the chosen day or month**. It exists because the option sources need other capabilities (table above); this gives an `orders.view` user only names, nothing more.
- Implementation: a new `Dashboard\PosOrderController` with a small query service, rather than more modes in the 400-line `OrderController`. Shared helpers (local-day bounds, CSV rows) are moved into reusable private or trait code only where it avoids copying.

### Orders page (reverses S2-1, BR-6)
`OrderController::scopedQuery()` adds `whereNotIn('source', ['pos','waiter'])`, which covers the list, tab counts and export together. Remove the comment "No channel filter anywhere here, on purpose" and record the new decision in its place.

### Orders page for POS-only plans (new finding, needs your decision)
The Orders menu item and API are gated on `system_ordering | pos | whatsapp_ordering` (`nav.config.js:40`). Once till and waiter orders move out, a restaurant whose plan has **only POS** would see an Orders page that is always empty. **Proposed:** drop `pos` from the Orders **menu** condition only, so POS-only plans see just "POS orders". The API gate stays as it is, so no access is narrowed.

**UNVERIFIED:** the live "orders" badge in the menu (`badgeKey: 'orders'`) and the order notification bell may still count new waiter orders. The plan checks their source during the build and excludes `pos`/`waiter` there too, or reports it.

### Dashboard (Vue)
- `apps/xorder-cloud/apps/web/src/pages/dashboard/PosOrdersView.vue`, next to `OrdersView.vue` and following its patterns: filters in a toolbar, paginated table, loading, empty and error states, read-only detail, Export button.
- Route `dashboard.pos-orders` (`meta.capability: 'orders.view'`). Menu item next to Orders with `feature: 'pos'`, `capability: 'orders.view'`.
- Strings in `en` and `ar` in `apps/xorder-cloud/packages/ui/src/i18n/index.js`. Logical CSS only, so it works right to left.

## Domain lens
- Restaurants gain the most (waiter, shift, till).
- Cafés and food trucks use day or month plus till shift and payment method.
- Cloud kitchens with a till are served the same way.
- Nothing assumes a table: till sales have none and show "—".

## Stages (each one tested before the next)
| # | Change | Tests (PHPUnit unless noted) | Rollback |
|---|---|---|---|
| 1 | Migration + waiter attribution in `WaiterCheckService` | New `WaiterOrderAttributionTest`: waiter and waiter shift set on the first round; unchanged on the second round and after till settlement; null shift when none is open | `down()`; revert the service |
| 2 | `PosOrderController` list + filters endpoint + routes | New `DashboardPosOrdersTest`: plan without POS → 404; no `orders.view` → 403; only `pos`/`waiter` rows; QR order settled at the till excluded (AC-8); day and month local boundaries; each filter; split payment; `shift=unpaid`; another tenant's ids → empty (AC-11); filter options limited to the tenant and the period | revert files |
| 3 | Export | Same test file: the CSV rows equal the list rows for the same filters; BOM present; throttle | revert |
| 4 | Orders page exclusion (+ badge/bell if they count waiter orders) | Extend `OrderTest`/`OrderBoardSummaryTest`: list, counts and export contain no `pos`/`waiter` rows; existing diner-order tests still pass | revert one `where` |
| 5 | Vue page, route, menu, strings | `pnpm test`, `pnpm build`; browser check of the page in Arabic and English (needs a local sign-in, see below) | revert files |
| 6 | Docs | `/project-documentation update dashboard-pos-orders`, `TEST_PLAN.md`, `TEST_REPORT.md`, inventory row; harness verify | — |

**Full regression at the end:** `cd apps/xorder-cloud/apps/api && php artisan test` (1,623 passing today), plus `pnpm test` and `pnpm build`.

## What tests cannot prove
- **PostgreSQL:** index locking and the instant column add are reviewed by reading, not tested; the cloud suite runs on SQLite.
- **Visual:** Vue has no component tests, and the page in a signed-in dashboard needs a local login I don't have. Either you look, or you give me a local test account from the seed files.

## Approvals needed
1. **The migration on `orders`** (two nullable columns, four indexes, no foreign keys; deploy at a quiet hour).
2. **Reversing S2-1:** till and waiter orders leave the Orders page, its counts and its export.
3. **Hiding the Orders menu item for POS-only plans** (menu only; the API is unchanged).
4. Later and separately: commit, and anything reaching `xorder-cloud` `main` after `/release-check`.

No contract change: the POS apps are untouched, and the waiter wire format is the same.

## As built (2026-12-27): differences from the plan
- **Feature refusal is 403**, not 404: the existing `feature:` middleware. FEATURE.md BR-2/AC-2 were corrected.
- **`payment_status`** (PAID/UNPAID/REFUNDED/PARTIALLY_REFUNDED, from `PosOrderService::settlementStatusFrom` over the loaded payments) replaces a planned `paid` flag. An unpaid ticket rung on a till already has a till shift, so "has a shift" does not mean paid. The `shift_id=unpaid` filter still means "no till shift yet": waiter orders not settled.
- **Customer name and phone** are added to rows and CSV: till sales showed them on the Orders page, and `PosOrdersTest` caught their loss.
- **Badge and notifications:** `new-count` and the Orders summary's `new_orders`/`pending_orders` exclude `pos`/`waiter` (`OrderController::queue()`). The waiter order notification carries `source: waiter` and links to `/admin/pos-orders`; `NotificationBell.vue` routes it to `dashboard.pos-orders`.
- **"View"** opens the order on the Orders page's existing receipt sheet (`?order=ID`), rather than copying that sheet.

## Files
| Area | Path |
|---|---|
| Migration | `apps/xorder-cloud/apps/api/database/migrations/2026_12_27_000100_add_waiter_attribution_to_orders_table.php` |
| Waiter attribution, notification | `apps/xorder-cloud/apps/api/app/Services/WaiterCheckService.php` |
| Relations | `apps/xorder-cloud/apps/api/app/Models/Order.php` (`waiter`, `waiterShift`, `posShift`) |
| List query | `apps/xorder-cloud/apps/api/app/Services/PosOrderListService.php` |
| Controller, row | `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/PosOrderController.php`, `apps/xorder-cloud/apps/api/app/Http/Resources/PosOrderListResource.php` |
| Routes | `apps/xorder-cloud/apps/api/routes/api.php` (feature:pos group) |
| Orders exclusion | `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/OrderController.php` |
| CSV labels | `apps/xorder-cloud/apps/api/lang/{en,ar}/xorder.php` (`pos_orders_export`) |
| Page, route, menu, bell, strings | `apps/xorder-cloud/apps/web/src/pages/dashboard/PosOrdersView.vue`, `apps/xorder-cloud/apps/web/src/router/index.js`, `apps/xorder-cloud/apps/web/src/pages/dashboard/nav.config.js`, `apps/xorder-cloud/apps/web/src/components/NotificationBell.vue`, `apps/xorder-cloud/packages/ui/src/i18n/index.js` |
