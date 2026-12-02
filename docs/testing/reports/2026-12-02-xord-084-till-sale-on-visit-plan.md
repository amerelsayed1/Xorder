# XORD-084: a till sale is not a table's running bill — plan for approval

**Status:** owner approved option 1 on 2026-12-02; **implemented the same day, uncommitted** (see "As built"). Order-state change on the cloud (CLAUDE.md: approval required). Cloud only: no till or handheld change, no migration, no response shape change.

**Venue models:** restaurants and cafés with tables that use a till together with QR ordering or a waiter handheld. Counter cafés, food trucks and cloud kitchens have no table visits and are not touched.

## What is wrong (verified by reading; not reproduced through a till)

- `POST /api/pos/orders` with a `table_id` links the sale to the table's open visit (`PosOrderService.php:217-221`). **This line is on `main`, so it is live today.**
- The sale is created `NEW` and becomes `COMPLETED` only when its payments cover the server's total (`completeIfSettled`, `:386`). An unpaid ticket staying `NEW` is intended (contract §006, settle later through §006-P `POST /api/pos/orders/{id}/payments`; `PosOrdersTest::test_an_unpaid_ticket_stays_open`).
- Every table-check path treats "the visit's `NEW` orders" as the one running bill:

| Reader | What it does with a stray till sale |
|---|---|
| `WaiterCheckService::currentOrder` (`:513`) | lowest id wins: the check may show and re-price the till sale instead of the waiter's bill; the next round is appended to it |
| `PublicOrderController::store` (`:133`) | a diner's QR round is appended to whichever `NEW` order comes first (no ordering) |
| `PosTableCheckService::settle` | since XORD-081: refuses the table (`multiple_open_orders`). Before: paid one, completed the other unpaid |
| `PosTableCheckService::void`, `TableVisitService::finish` | cancels or completes **every** `NEW` order of the visit, a partly paid till sale included |
| `TableVisitService::expire` | completes it unpaid at the 4-hour limit |
| `Dashboard\OrderController` (`:346`) | refuses to complete or cancel an order by hand while its visit is open ("close the table instead") |

`PublicBillRequestController` reads the visit through diner sessions, not orders, and is not affected.

- **How it can happen with today's tills (read, not run):** the server prices every line whose item still exists (`PosPricingEngine.php:95-107`, `price_source: server`); the till's own price is used only for an item deleted meanwhile. A sale is `PAID` only when payments reach the server's total (`settlementStatusFrom`, `:433`), otherwise `UNPAID` and it stays `NEW`. So a till that sold at an older, lower price than the server now holds reports a sale the server keeps open. If that sale names a table whose visit a diner's QR scan or a waiter opened, it becomes a second open order there.
- **UNVERIFIED:** how often that happens. No till in this repository posts a table sale without payments or calls §006-P (searched `apps/xorder-pos`); the underpaid case needs a price mismatch. Whether production holds such rows is unknown; I can write a read-only count for you to run.

## Options

| Option | Change | Trade-off |
|---|---|---|
| **1 (recommended)** | **Only a sale that is fully paid is linked to the visit.** In `PosOrderService::store`, set `table_visit_id` after payments are stored and only when the order completed. An unpaid or underpaid till sale keeps its `table_id` (the dashboard's seated-table marker reads `table_id`, not the visit) but is never one of the visit's `NEW` orders. | One writer changes. Two reader effects: (a) the dashboard's "close the table instead" guard no longer covers an unpaid till sale, so staff can complete or cancel it by hand, which is the only way to clear it today (no till calls §006-P); (b) closing or voiding the table no longer completes or cancels it, so it stays `NEW` on the dashboard until someone does. Does not repair rows already linked: the XORD-081 refusal catches those only when the visit has two open orders. To cover a visit whose **only** open order is a linked till sale, option 1 also adds one check in settle: an order that already carries a till key is not a table bill and is refused (`nothing_to_settle`), instead of being re-priced and having its key and invoice number overwritten. A bill settled later through §006-P stays unlinked from the visit. |
| 2 | **Readers ignore till sales.** One shared rule, "the running bill is the visit's `NEW` order with no `client_transaction_id`", used by all six readers above. | Also covers rows that already exist. Touches settle, void, close, expiry, the check and the QR append in one change: the largest risk in the most sensitive code. An unpaid till sale then outlives the table's visit as `NEW`, which is correct but new. |
| 3 | Leave as is. | Settle refuses such a table; the cashier must void it. Safe for money, bad at service. |

Recommendation: **1 now**. If the count query shows linked strays in production, add option 2's rule to settle only, as a follow-up.

## Tests (written first; each must fail on today's code unless marked)

`PosOrdersTest` / `PosTableChecksTest`, SQLite as the suite runs:
- A table with a sent waiter round; a till sale for the same table, underpaid → the sale has no `table_visit_id`; the check still shows only the waiter's lines; settle succeeds for the waiter's total; the till sale is still `NEW` with its payment, not completed or cancelled.
- The same with an unpaid ticket (`payments: []`), then void of the table → the ticket is not cancelled.
- A fully paid till sale at a seated table → linked to the visit and `COMPLETED`, as today (regression guard; passes today).
- A visit whose only open order is a till sale linked before this change (seeded directly) → settle is refused; the sale keeps its key, invoice number and payments.
- An unpaid till sale at a seated table can be completed from the dashboard.
- A diner's QR round after an unpaid till sale → lands on the visit's own order, not the till's.
- Existing: `test_an_unpaid_ticket_stays_open`, `test_settling_an_open_bill_later_recomputes_settlement`, `test_the_tills_later_order_report_of_a_settled_table_is_a_replay`, and the full cloud suite (1386 today) stay green.

Not provable here: PostgreSQL lock behaviour (the visit row is still locked while the sale is stored; reviewed by reading).

## Impact and rollout

- **Contract:** none. `table_visit_id` is not in the POS order response (to confirm while building); `OrderResource` (dashboard) shows it and will show `null` for an unpaid till sale at a seated table.
- **Data:** no migration, nothing rewritten. Existing rows untouched.
- **Release:** cloud only, through `/release-check`, with the rest of the table-check work.
- **Help / break:** helps table-service venues that mix a till with QR or handhelds. Breaks nothing for a venue whose till owns its tables alone.

## Seen on the way (not in this plan)

`Dashboard\TableController` (`:88-91`) still drops a visit older than the 4-hour limit, while since XORD-074 the till and handheld keep it open. A table with a sent round still shows as occupied there (it also counts `NEW` orders by table, `:95-98`, `:113`), only without its "since" time. A table with a staff draft and nothing sent shows as free. Cosmetic; not filed.

## Decisions needed

1. Option 1, 2 or 3.
2. Do you want the read-only count of till sales still `NEW` on a visit (and of orders the clock closed unpaid, offered under XORD-074)? I write it; you run it.

## As built (2026-12-02)

- `PosOrderService::store`: the open visit is still locked when the sale names a seated table, but `table_visit_id` is set only after payments are stored and only if the order completed.
- `PosTableCheckService::settle`: after the single-open-order check, an order that carries a `client_transaction_id` is refused with `nothing_to_settle`.
- Tests: 6 new in `PosTableChecksTest` (42 in the file), as listed above; the five bug tests failed first, the regression guard passed before and after. Mutations caught: linking regardless of payment (4 tests fail), dropping the settle check (1 test fails). Full cloud suite 1392 passed on SQLite. PostgreSQL and a real till not run.
- `table_visit_id` is not in `PosOrderResource`; no till-facing change.
- Rows linked before the fix: where such a sale is a visit's only open order, settle (`nothing_to_settle`) and the dashboard ("close the table instead") both refuse it; the table can only be voided (the sale is cancelled with its payment) or closed (completed unpaid). The count query would show whether any exist.
- The dashboard test covers both complete and cancel of an unpaid till sale at a seated table.
- Count query: Read-only count query written 2026-12-02: `docs/testing/reports/2026-12-02-xord-074-084-production-count.sql` (Q1 open till sales on a visit, Q2 till sales finished unpaid with their visit, Q3 orders the clock closed unpaid); logic checked on SQLite with seeded rows in a temporary test (removed), not run on PostgreSQL or production. The owner runs it.
- Contract notes written 2026-12-02: POS-BE-034 amendment in `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md`; `docs/features/waiter-app/API.md`.
