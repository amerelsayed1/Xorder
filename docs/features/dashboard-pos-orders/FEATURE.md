# Dashboard: POS orders page — dashboard-pos-orders

Status: built, uncommitted (2026-12-27) · described 2026-12-26 · Source: the user's request, "if client has pos in his plan orders list should have operated page for pos orders, for listing only and it should have deep filter filter by day, month, waiter e shift" · Verified against: monorepo `3caa61f5` (xorder-cloud and xorder-pos read at that revision)

## 1. Summary
When the restaurant's plan includes POS, the dashboard gets its own **POS orders** page: a read-only list of the orders rung up on the tills and sent from the waiter handheld. It filters by day, month, waiter, shift, till or branch and payment method, and exports what is shown. Those orders leave the existing Orders page, which keeps online and QR orders.

## 2. Why
Today the Orders page mixes everything on purpose (`OrderController.php:141-142`, decision S2-1, 16 Oct 2026), and it cannot narrow by shift, waiter, till or payment method. An owner checking last night's shift, one waiter's tables or the card takings has to scroll through QR and WhatsApp orders as well. Restaurants (waiters, shifts, several tills) feel this most; cafés and food trucks want the day's and the month's till sales by shift and payment method.

## 3. Goal and success
- An owner finds any till or waiter order by day, month, waiter, shift, till/branch or payment method, without seeing online orders mixed in.
- The export matches exactly what the filters show.
- The Orders page no longer lists till sales or waiter rounds.

## 4. Users, roles and permissions
- Shown only when the plan includes **`pos`** (the dashboard already gates POS screens with `feature:pos`, `routes/api.php:755`; menu items use `featureAny`, `nav.config.js:40`).
- Readable by whoever may read orders today: gate `orders.read` = tenant capability `orders.view` (`AppServiceProvider.php:164`, `routes/api.php` order group). No new capability.
- **List only**: no status changes, accept, reject or edits from this page (owner's words: "for listing only").

## 5. Today
| Area | What exists (verified) |
|---|---|
| Orders list API | `GET dashboard/orders` behind `feature:system_ordering|pos|whatsapp_ordering` and `can:orders.read`; filters: status, order type, table, search, `from`/`to` dates in the restaurant's time zone; 20 per page (`OrderController.php:31-48`, rules `:119-125`, scope `:137-160`). **No channel filter on purpose** (`:141-142`). |
| Export | `GET dashboard/orders/export`, CSV with a UTF-8 BOM "so Excel reads Arabic correctly", throttled 10/min (`OrderController.php:78-113`). |
| Which orders are POS | `orders.source` is `pos` for a till sale (`PosOrderService.php:206`) and `waiter` for a waiter handheld order (`WaiterCheckService.php:651`). `orders.channel` becomes `pos` for every order **settled** at a till, including a diner's QR order (`PosTableCheckService.php:283`), so `channel` alone would include QR orders the owner did not choose. |
| Shift | `orders.pos_shift_id` set on till sales (`PosOrderService.php:255`) and on table orders when settled at the till (`PosTableCheckService.php:287`). An unsettled waiter order has none. Waiter shifts are a separate table, `pos_waiter_shifts` (migration `2026_11_10_000100`). |
| Till and branch | `orders.pos_terminal_id` (till) and `orders.branch_id`. |
| Payment method | `order_payments.tender_type_id` per payment, with shift and till (`2026_09_02_000700_create_order_payments_table.php:24-40`). An order can have several payments. |
| **Waiter** | **Not kept.** A waiter order sets `acting_user_id` to the waiter (`WaiterCheckService.php:658`), but settling at the till **overwrites** it with the cashier (`PosTableCheckService.php:288`). Rounds record no person (`WaiterCheckService.php:679-686`; `order_rounds` has no user column, migration `2026_08_19_000100`). The audit log records the waiter per round (XORD-132), which is not a basis for a list filter. |
| Menu | One Orders item for `system_ordering`, `pos`, `whatsapp_ordering` (`nav.config.js:40`). |

## 6. Scope
**In:** a POS orders page in the dashboard (menu item, list, filters, export), its read-only API, removing `source` `pos` and `waiter` orders from the Orders page and its export, and recording the waiter on waiter orders so the waiter filter works.
**Out:** changing, voiding or refunding from this page; a new report or totals screen (see Q4); diner QR orders, even when paid at the till (owner chose till sales and waiter rounds only); the offline till's own history screen.

## 7. Behavior and business rules
- **BR-1** The page lists orders whose `source` is `pos` (till sales) or `waiter` (waiter handheld), for the signed-in restaurant only.
- **BR-2** The page and its menu item exist only when the plan includes `pos`; otherwise the API answers **403**, the platform's existing `feature:` middleware response (`CheckFeature`, the same refusal the Orders page gives). *As built 2026-12-27; the first draft said 404.*
- **BR-3** Filters, all combinable: **day** (one calendar day), **month** (one calendar month), **waiter**, **shift** (till shift), **till**, **branch**, **payment method**. Day and month are the restaurant's local day and month, as the Orders page counts them today (`OrderController.php:146-152`).
- **BR-4** Payment method matches an order when **any** of its payments used that method.
- **BR-5** Waiter means the person who sent the order from the handheld. It must be recorded when the waiter sends the first round and never overwritten by settlement. Till sales have no waiter; they show the cashier.
- **BR-6** The Orders page (list, counts on its tabs, export) no longer includes `source` `pos` or `waiter`. **This reverses decision S2-1 (16 Oct 2026)** at the owner's request.
- **BR-7** Read only: no action that changes an order is offered.
- **BR-8** Export downloads exactly the filtered rows, as CSV with BOM like the Orders export, so it opens in Excel with Arabic intact.

## 8. Acceptance criteria
- **AC-1** Given a plan with POS and a user with `orders.view`, when they open the dashboard, then a POS orders menu item is shown and the page lists till sales and waiter orders, newest first.
- **AC-2** Given a plan without POS, then the menu item is hidden and the API answers 403.
- **AC-3** Given a user without `orders.view`, then the API answers 403 and the item is hidden.
- **AC-4** Given orders on several days, when "day" is set, then only that local day's orders appear; same for "month".
- **AC-5** Given a waiter's order later settled by a cashier, when filtering by that waiter, then the order appears; when filtering by the cashier's shift, it also appears.
- **AC-6** Given an order paid part cash and part card, when filtering by card, then it appears.
- **AC-7** Given filters by till and by branch, then only orders from that till or branch appear.
- **AC-8** Given a diner QR order settled at the till, then it is **not** on the POS orders page and **is** on the Orders page.
- **AC-9** Given till and waiter orders exist, then the Orders page list, its tab counts and its export include none of them.
- **AC-10** Given any filters, when exporting, then the file holds exactly the listed rows, and Arabic names read correctly in Excel.
- **AC-11** Given another restaurant's waiter, shift, till or branch id in a filter, then no rows are returned (tenant boundary).
- **AC-12** Given the Arabic interface, then the page, filters and export headers are in Arabic, right to left, with dates and amounts formatted as on the Orders page.

## 9. Edge cases and failure modes
- **Unsettled waiter orders** have no shift yet: shown under "no shift" when filtering by shift? See Q2.
- **Orders from before the waiter is recorded:** old waiter orders have no stored waiter; their waiter filter cannot be filled retroactively from order data (Q3).
- **Free bills (0.00)** and refunded orders appear as they are; how they look is as on the Orders page today.
- **Very large months:** paginated, 20 per page like Orders; export of a busy month is a large file (throttled 10/min today).
- **Tenant:** every filter id is checked against the restaurant; unknown ids return nothing, not an error.
- **Offline:** not applicable (dashboard).

## 10. Impact
| Area | Change |
|---|---|
| Cloud API | New read-only list and export for POS orders (own controller or a mode of the orders controller, decided in `/implement`); Orders list and export exclude `source` `pos`/`waiter`. |
| Data and migration | **One additive migration**: store the waiter on an order (nullable column on `orders`, set at the first waiter round, never changed by settlement), plus indexes the filters need (shift, terminal, received time). Building an index on `orders` blocks order writes while it builds: deploy at a quiet hour, as decided for `2026_12_15_000400`. |
| Waiter flow | `WaiterCheckService` writes the waiter column; settlement leaves it alone. |
| Dashboard | New page, menu item, filters and export; Orders page loses POS orders. Strings in English and Arabic. |
| POS app | None. |
| Contract | None: dashboard only; the waiter wire is unchanged. |
| Docs | `dashboard-orders` (no inventory row found; **UNVERIFIED**), `waiter-app`, FEATURE_INVENTORY. |

## 11. Dependencies, known gaps, risks
- **Risk:** owners used to finding till sales on Orders will look there first. Say so in the release note.
- **Risk:** reverses S2-1; Home stats and reports are **not** changed by this and still count all orders.
- **Gap:** past waiter orders cannot be filtered by waiter.
- **Dependency:** none outside this feature.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1–3, 11 | Cloud feature tests: plan with and without POS, capability, cross-tenant ids. |
| AC-4–8 | Cloud feature tests on the list: local day/month boundaries, waiter kept after settlement, split payments, till/branch, QR order settled at till excluded. |
| AC-9 | Feature test on the Orders list, counts and export. |
| AC-10 | Export test comparing rows to the list; a person opens the CSV in Excel with Arabic names. |
| AC-12 | A person checks the page in Arabic and English, light and dark. |

## 13. Decisions and open questions
**Decided (2026-12-26, owner):**
- D1 Page shows till sales and waiter handheld orders (not diner QR orders paid at the till).
- D2 Filters: day, month, waiter, shift, plus till/branch and payment method; with export.
- D3 Till sales and waiter orders move off the Orders page (reverses S2-1).
- D4 Listing only.

**Decided (2026-12-27, owner):**
- D5 Shift filters for **both** the till shift and the waiter's shift (old Q1).
- D6 The till-shift filter offers "not paid yet" for waiter orders not yet settled (old Q2).
- D7 The waiter filter starts from the release; older waiter orders show "waiter unknown", with no backfill (old Q3).
- D8 Export is CSV with a BOM, opened in Excel (old Q5). Totals above the list (old Q4) were not requested.

- D9 (2026-12-27) A POS-only plan no longer shows the Orders menu item (menu only; the API gate is unchanged).

**As built: behaviour worth knowing (2026-12-27)**
- A table rung up **on the till** is also stored as `source = waiter` (`WaiterCheckService` serves both doors). On those orders the "waiter" is the cashier who sent the first round, and the waiter shift is empty.
- A diner's WhatsApp order **accepted onto a table bill already opened on the till or by a waiter** merges into that bill, so it is listed on POS orders, not Orders, and the Orders badge does not count it.
- The Orders page's **day figures** (orders today, completed today, sales today) still count every order, as Home does; only the list, tab counts, export and the "new"/"pending" counts and badge leave POS orders out.
- **Sales today** (owner, 2026-12-29) is one figure on Home and on Orders: completed orders of the restaurant's day, less what was refunded on them. A refund counts on the day of its sale. Open and pending orders are not sales. The sales reports follow the same rule (owner, 2026-12-29): completed orders, after refunds. In the products report a refunded dish comes off that dish, an amount off the bill is shared by the bill's products, and quantities still include refunded dishes. Product sales hold no tax or service, area sales do, so the two reports' totals differ, as before.
- **Open table orders** (owner, 2026-12-29): until the till prices the table, an order's total holds no tax or service. The dashboard says "before tax and service" beside it, only where the branch really adds either.
- Rows also carry the customer name and phone a till sale was rung up for, as the Orders page used to show.
- A new waiter order's notification now opens POS orders (`data.source = waiter`, additive).

**Open:** none.

Next: `/implement dashboard-pos-orders`. It will need approval for: the additive migration on `orders` (waiter column and indexes; quiet-hour deploy); the change to the Orders page (reverses S2-1); anything reaching `xorder-cloud` `main`.
