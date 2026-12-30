# API — dashboard-pos-orders

As built 2026-12-27. Dashboard JWT, `role:` portal group as the other dashboard routes, then `feature:pos` and `can:orders.read` (tenant capability `orders.view`). All read-only. Tenant scope comes from `RestaurantScope` on `Order`: an id from another restaurant matches nothing (empty list, not an error).

## Filters (shared by all three)
| Param | Rule | Meaning |
|---|---|---|
| `day` | `Y-m-d`, prohibits `month` | the restaurant's local calendar day (`restaurants.timezone`), on `orders.created_at` |
| `month` | `Y-m` | the restaurant's local calendar month |
| `waiter_id` | integer | `orders.waiter_user_id` |
| `waiter_shift_id` | integer | `orders.pos_waiter_shift_id` |
| `shift_id` | integer or `unpaid` | `orders.pos_shift_id`; `unpaid` = no till shift yet |
| `terminal_id`, `branch_id` | integer | till, branch |
| `tender_type_id` | integer | any `order_payments` row of the order with that tender |
Bad values → 422.

## `GET api/dashboard/pos/orders`
Only `orders.source IN ('pos','waiter')`, newest first (`created_at`, `id`), 20 per page, Laravel pagination `meta`/`links`. Row (`PosOrderListResource`):
`id, code, invoice_number, source, order_type, status, created_at, branch{id,name_en,name_ar}, table_label, customer_name, customer_phone, terminal{id,name}, cashier_name (null until rung up or settled in a till shift), waiter_name, shift{id,opened_at}, waiter_shift_id, payment_status, total, total_minor, currency, payment_methods[]`.
Full order: the existing `GET api/dashboard/orders/{order}`.

## `GET api/dashboard/pos/orders/export`
`throttle:10,1`. `text/csv; charset=UTF-8` with a UTF-8 BOM, filename `pos-orders-<day|month|today>.csv`, columns: order, invoice, placed at (local), source, branch, till, table, customer, phone, cashier, waiter, status, payment methods, total, currency. Labels in the restaurant's default language (`lang/*/xorder.php` `pos_orders_export`). Same rows and order as the list.

## `GET api/dashboard/pos/orders/filters`
`{data: {terminals[{id,name,branch_id}], branches[{id,name_en,name_ar}], waiters[{id,name}], tender_types[{id,name,kind}], shifts[{id,opened_at,closed_at,terminal_name,opened_by}], waiter_shifts[{id,started_at,ended_at,waiter_name}]}}`. Shifts overlap the chosen day or month (latest 50 without one); waiters are users who appear on POS orders.

## Changed existing endpoints
- `GET api/dashboard/orders`, its `summary.counts`, and `GET api/dashboard/orders/export`: exclude `source` `pos`/`waiter`. `summary.metrics.new_orders`/`pending_orders` and `GET api/dashboard/orders/new-count` too. Day metrics (`orders_today`, `completed_today`, `sales_today`) unchanged. **Response shape unchanged; contents narrowed** (reverses S2-1).
- `GET api/dashboard/stats` `sales_today`, `orders_today`, `sales_change_pct` and `GET api/dashboard/orders` `summary.metrics.sales_today`, `completed_today`: same names and types, one source (`app/Services/DaySales.php`): COMPLETED only, less `refunded_minor`. Before 2026-12-29 Home counted open orders too.
- `GET api/dashboard/pulse` `new_orders`: a number, no longer null, for plans with `whatsapp_ordering` and not `system_ordering` (2026-12-29, XORD-183). Its ETag now covers `pending_orders`.
- Additive, 2026-12-29: `GET api/dashboard/stats` `pending_orders` and `received_today`; `GET api/dashboard/orders` `summary.metrics.received_today`. `received_today` (`DaySales::receivedToday`) is every order created in the restaurant's local day, whatever its status, PENDING included; `orders_today` keeps its meaning on each endpoint. Clients that ignore them are unaffected.
- Additive on every order of the dashboard API: `total_excludes_charges` (bool, `app/Services/OpenTableTotals.php`): true for an open dine-in table order that is not priced yet, where the branch has a service charge or an exclusive tax for dine-in. A rule limited to some items or categories also counts, whether or not the order holds one.
- Waiter `order.created` notification: `data.source = "waiter"` added; `url` now `/admin/pos-orders`.

No POS-facing contract changed.
