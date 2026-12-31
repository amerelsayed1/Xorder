# G · Business review: orders, payments, accounting

Date 2026-12-29. Working tree on `e8df7abc` with other sessions' uncommitted changes. **No application code was changed.** Only this file and `repro/` were added.

How to read "proof": **test** = a test in `repro/` shows it today; **read** = traced in the code only. The repro tests assert today's behaviour, so they pass while the problem exists and must be turned round when it is fixed.
Paths: `API` = `apps/xorder-cloud/apps/api`, `MENU` = `apps/xorder-cloud/apps/menu`, `WEB` = `apps/xorder-cloud/apps/web`, `POS` = `apps/xorder-pos/packages/shared_module/lib`.

## Summary
| # | Priority | Finding | Label | Proof | New? |
|---|---|---|---|---|---|
| G-01 | P1 | A guest order sent twice is two orders, or doubles the table's bill | Confirmed defect | test | new |
| G-02 | P1 | Guest sees "received" before the server answers; a refusal can be missed | Confirmed defect | test | new |
| G-03 | P1 | Table payment retried with another tender after a lost answer: cloud keeps the first, till shows the second | Confirmed defect | test (cloud), read (till) | new |
| G-04 | P1 | Card approved, save fails: card and approval number vanish from the bill, no warning | Missing product decision | test | new |
| G-05 | P1 | Two employees: a stale screen silently reverses the other's decision; the list never refreshes known rows | Confirmed defect | test | new |
| G-06 | P1 | "Sales today" differs between Home and Orders; voided sales still count | Confirmed defect | test | new detail; XORD-125 fixed the reports and left "money-base gaps" open without naming these |
| G-07 | P2 | Off a table, a price raised after the menu loaded is charged without telling the guest | Confirmed defect | test | new |
| G-08 | P2 | The server accepts a delivery with no phone or address, and order types that are off | Confirmed defect | test | new |
| G-09 | P2 | A refund that arrives after the shift closed changes that shift's report but not its expected cash | Confirmed defect | test | new; next to XORD-066 |
| G-10 | P2 | Cash can be refunded on a sale nobody paid | Confirmed defect | test | new (XORD-109 fixed only refunds by amount) |
| G-11 | P2 | A paid till sale can be cancelled through the dashboard API and keeps its money | Confirmed defect | test | new |
| G-12 | P2 | Finishing a table from the dashboard completes an unpaid bill and logs nothing | Confirmed defect | test | new |
| G-13 | P3 | A used payment key answers 200 on another order that stays unpaid | Confirmed defect | test | new |
| G-14 | P3 | The same waste entry sent twice is taken from stock twice | Confirmed defect | test | new |
| T-1..T-4 | – | Trade-offs | Deliberate trade-off | see below | – |
| D-1..D-7 | – | Owner decisions | Missing product decision | see below | – |

## Defects

### G-01 · P1 · A guest order sent twice is two orders
- **Observed:** the public order route has no idempotency key. The same body twice gives two orders off a table, or two rounds and 100.00 instead of 50.00 on a table. An extra key in the body is ignored. `API/app/Http/Controllers/Public/PublicOrderController.php:40`; `MENU/src/App.vue:426-454` sends none.
- **How it happens:** the server saves, the answer is lost, the guest reads "not placed, try again" and sends again. A double tap on the button itself is not the route: the first tap closes and empties the cart at once.
- **Effect:** food made twice, guest charged twice.
- **Reproduce:** `test_g01_*` (2 tests), Vitest "a time-out invites a retry…".
- **Smallest fix:** the menu makes one UUID per basket and keeps it until the server confirms; the server stores it (unique per restaurant) and answers a repeat with the first order. Additive. Needs a migration, so owner approval.
- **Owner:** cloud API + menu.

### G-02 · P1 · "Received" is shown before the server answers
- **Observed** (`MENU/src/App.vue:458-487`): success dialog, empty cart and the `menu_order_submitted` count all happen before any answer. In system mode the text says the restaurant got the order. Then:
  - If the guest closes the dialog before the refusal arrives, no message is shown (the error text is used only by that dialog, line 655). The old basket comes back and **replaces** anything added since.
  - Combined mode ignores a refused record (line 471), so the restaurant has only the WhatsApp message, if the guest sends it. The API offers only `whatsapp` or `system`; combined is reached only when the payload names no mode, so this branch is a leftover.
  - A failed order is still counted in analytics.
  - No time limit is set on the order request (`MENU/src/api.js:32`).
  - Reloading while the request is in flight loses the basket (read).
- **Holds up well:** a refusal while the dialog is open shows the server's reason and restores the basket. A blocked WhatsApp popup falls back to opening in the same tab, with a reopen link (read, not tried in a browser).
- **Effect:** a guest waits for food nobody is making.
- **Reproduce:** Vitest "G-02" (4 tests).
- **Smallest fix:** a third dialog state, "Sending…". Clear the cart, say "received" and count analytics only on 201. Reopen the dialog on refusal. Ship with G-01.
- **Owner:** menu (C's files).

### G-03 · P1 · Table payment retried with a different tender
- **Observed:** settle recognises its key and answers 200 with the stored order, without comparing payments (`API/app/Services/PosTableCheckService.php:194-206`). Counter sales and payments do compare a hash.
- **How it happens:** card settles on the cloud, the answer is lost, the till says "not recorded" and takes the card off. The cashier takes cash. Cloud says card, till says cash. If the till's floor refresh sees the closed table first, the retry fails instead and the till has no sale (next to XORD-106).
- **Effect:** drawer and cloud shift disagree by the whole bill; the guest may pay twice.
- **Reproduce:** `test_g07_*` for the cloud half. Till half read: `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_settling_orders.dart:71-175`, `POS/features/payment/payment_screen.dart:318-330`.
- **Smallest fix:** store a hash of the payments at settle; a different one gets 422 with the recorded payments, and the till shows "already paid by card". Check rollout with older tills.
- **Owner:** cloud API, then till (E).

### G-04 · P1 · Approved card disappears when saving fails
- **Observed:** on any save error the ticket goes back to before the last tender (`payment_screen.dart:318-330`). The approval number is cleared. The message is only "The payment was not recorded. Check the connection and try again." The till may then lock, as no tender is left.
- **Effect:** the guest's card is charged again, or the first charge is never matched. The bank terminal is separate, so the till cannot know.
- **Reproduce:** `repro/repro_g_payment_test.dart`.
- **Why not a defect:** the restore is intended (comment at `:319-321`), and card terminal integration is a stated non-goal (`docs/domain/FOOD_SERVICE_DOMAIN.md:45`). What the till should do about a card it cannot check was never decided.
- **Smallest fix:** for non-cash tenders keep the reference and say "The card may already be charged. Check the terminal before charging again." A durable "payment attempt" record is the full fix (D-3).
- **Owner:** E.

### G-05 · P1 · Two employees on one order
- **Observed:**
  - Server: A cancels with a reason; B's screen still shows New and B presses Complete. Answer 200, the reason and who cancelled are wiped, and it counts as a sale. The reverse works too. `API/app/Enums/OrderStatus.php:30-42` allows the swap so staff can correct a mistake; `API/app/Http/Controllers/Dashboard/OrderController.php:464` cannot tell a correction from a stale screen.
  - Screen (`WEB/src/pages/dashboard/OrdersView.vue:165-189`): polling only adds unseen orders. Status and total of known rows never change, and rows that left the filter stay.
  - A slow answer to the old filter replaces the new filter's rows (`:145-160`).
  - Failed polling shows nothing (`:188`), and after a failed load polling stops until the user acts (`:167`).
- **Effect:** cancelled food is reported as sold; staff act on old facts.
- **Reproduce:** `test_g05_*` (2), Vitest "G-05" (3).
- **Smallest fix:** screen sends the status it saw; server answers 409 if it changed. Poll merges by id and drops rows not returned on page 1; ignore answers older than the last request; show "not updated since …" after a failed poll.
- **Owner:** cloud API + B.

### G-06 · P1 · Sales figures do not agree
- **Observed:** one completed and one new order of 50.00: Orders page says 50.00, Home says 100.00 (`OrderController.php:225-233` counts completed; `StatsController.php:95` counts all but cancelled and pending). A fully refunded sale and a **voided** sale of 100.00 each still show 200.00 on Orders, Home and the product report. The orders CSV has a payment status but no refunded amount.
- **Effect:** the owner cannot match the dashboard to the drawer.
- **Reproduce:** `test_g09_*` (2).
- **Smallest fix:** one shared "sales" rule for both pages; leave out voided sales. Subtracting refunds is D-1.
- **Owner:** cloud API.

### G-07 · P2 · Changed price charged silently
- **Observed:** menu showed 50, price became 80, order saved at 80, answer carries no total. **At a table** the cart asks the server for a fresh quote each time it opens or changes (`MENU/src/App.vue:360-399`), so only a change after that quote is missed. **Pickup and delivery** get no quote and show the old total (read). Pricing on the server is right (XORD-047 holds); telling the guest is missing.
- **Reproduce:** `test_g03_*`. **Smallest fix:** return the total and, if it differs from the `total` already sent, ask the guest to confirm before saving. **Owner:** cloud API + menu.

### G-08 · P2 · Orders the restaurant cannot serve
- **Observed:** with delivery off, the API still takes a delivery order with no name, phone or address; also `dine_in` with no table. The menu app does ask for phone and address, so this needs an old tab or a direct call.
- **Reproduce:** `test_g04_*`. **Smallest fix:** repeat the menu's rules in `StoreOrderRequest`. Keep "no feature rows = pickup and delivery". **Owner:** cloud API.

### G-09 · P2 · Refund into a closed shift
- **Observed:** refunds find the shift in any state (`API/app/Services/PosRefundService.php:358`). The closed shift's report then shows 100.00 cash refunds while its expected cash still says 100.00. Sales need an open shift; a late sale belongs to **no** shift (`PosOrderService.php:778`; the till-side order fix is XORD-066).
- **Reproduce:** `test_g08_*` (2). Not checked: how often the till's queue really sends a refund after its close.
- **Smallest fix:** mark late sales and refunds on the shift ("arrived after close") and show them apart; do not rewrite the counted figure. **Owner:** cloud API.

### G-10 · P2 · Refund of an unpaid sale
- **Observed:** a line refund is limited by the order's total, not by what was paid (`PosRefundService.php:158`). Unpaid 100.00 order, cash refund 100.00 accepted, shift expects −100.00. The by-amount refund checks this correctly (`:142`).
- **Reproduce:** `test_g11_*`. **Smallest fix:** use the same paid limit for both. **Owner:** cloud API.

### G-11 · P2 · Paid till sale cancelled from the dashboard API
- **Observed:** `PATCH dashboard/orders/{id}/status` accepts a completed, paid till sale. It becomes cancelled, payment stays, expected cash still includes it, sales drop to 0. By reading, the screen offers the buttons only on new orders.
- **Reproduce:** `test_g10_*`. **Smallest fix:** refuse orders that have payments; money goes back through a refund. **Owner:** cloud API.

### G-12 · P2 · Table finished from the dashboard
- **Observed:** the bill (100.00, no payment) becomes completed and counts as sales. No activity line is written, because the bulk update skips the model events (`API/app/Services/TableVisitService.php:176`). The order row does keep who and when.
- **Reproduce:** `test_g13_*`. **Smallest fix:** write one activity line with user, table, amount and "no payment". Whether it may close unpaid when a till exists is D-2. **Owner:** cloud API.

### G-13 · P3 · Used payment key on another order
`PosOrderService.php:371-384` compares tender and amount but not the order. Order B gets 200 and stays `UNPAID`. Needs a till bug to happen. `test_g06_*`. Fix: also compare `order_id`, else 422.

### G-14 · P3 · Stock entry sent twice
The waste, opening and adjustment route has no key: two equal posts take 2 kg, not 1. The dialog blocks a double tap; a retry after a lost answer is the risk. `test_g14_*`. Purchase receipts add to the received quantity and have no key either (read, not tested). Fix: a key per dialog opening.

## Deliberate trade-offs
- **T-1 Idle lock during part payment.** Held while a tender is on the bill (`payment_screen.dart:446`, comment above it, "open (ADR-006)"). By reading, "Back to ticket" releases it, and the next person to sign in finds the part-paid bill. Proposal: lock, keep the bill, and allow only the same cashier or a supervisor to resume.
- **T-2 Tax changed mid-shift.** Counter sales keep the shift's settings; open tables use the live ones. Bill of 110.00 becomes 120.00 when VAT goes 10% to 20%, while a counter sale stays 110.00 (`test_g12_*`). Recorded in `docs/features/tax-change-safety/TECHNICAL.md` stage 3(c), because till and cloud must agree (XORD-151). The same file's "Table checks" paragraph still promises the opposite: the doc needs correcting.
- **T-3 Expired subscription** (read). The dashboard becomes read-only; menu, guest orders and tills go on (`config/platform.php:192`).
- **T-4 Forgotten QR table** (read). After its time limit the bill is completed without payment and counts as sales (`TableVisitService.php:98`).

## Owner decisions needed
- **D-1** Are "sales" before or after refunds? Suggest: show gross, refunds and net on every page and export.
- **D-2** May the dashboard close an unpaid table when the restaurant uses a till?
- **D-3** Should the till keep a durable record of a payment attempt? Tenders are saved when a ticket is parked (`parked_ticket_codec.dart:180`), but the ticket on screen is in memory only, so a restart during part payment loses it (read). Would also cover XORD-106.
- **D-4** Separate bills and merging tables: not built (F17, 2026-12-28 cashier report). Only split tenders on one bill work.
- **D-5** Stock: selling never reduces stock (recipes are a stated non-goal) and there is no low-stock level. Do restaurants expect either?
- **D-6** Leads: today only status (new, contacted, demo, proposal, won, lost), one notes box, search, counts and CSV (no notes). Missing: owner, follow-up date, last contact, demo date, lost reason, value, conversion. List stops at 500. Suggest follow-up date, owner and lost reason first.
- **D-7** Renewal reminders go out exactly 7 and 1 days before; if the scheduler misses that day the reminder is lost (`ProcessSubscriptionsCommand.php:30`). There is no "cancelled" state, only expired or suspended.

## Known findings: does the fix hold?
| Item | Checked by | Result |
|---|---|---|
| XORD-073, 081, 084, 152 (cloud half) | `PosTableChecksTest` | 48 passed |
| XORD-119 | `WhatsappTableOrderTest` | 12 passed |
| XORD-109 | `PosRefundByAmountTest`, `cloud_refunds_test` | 19 passed; till run below |
| XORD-125 | `ReportTest` | 20 passed; remainder is G-06 |
| XORD-083 | `DinerTableQuoteTest` | 5 passed |
| XORD-047 | `test_g03` (server price wins) | holds |
| Tax pinned to shift | `PosOrderMoneyRevisionTest` | 13 passed |
| XORD-066 (till order), 069–071, offline replay | cloud till run below | passed; platform totals still not compared |

Still in the code by reading, from the 2026-12-28 cashier report: **F1** (switching order type keeps a sent table's lines, `ticket_engine.dart:630`) and **F16** (no table-move route found in `API/routes/api.php`; the table ops were not checked). F15 and C4 were not re-checked.

## Commands and results
PHPUnit runs in this shell needed a throwaway random `APP_KEY`; without one, 8 of my first 15 tests failed with "No application encryption key". No `.env` was read.
```
php artisan test --filter ReproG                      17 passed, 127 assertions
php artisan test --filter PosTableChecksTest           48 passed
php artisan test --filter WhatsappTableOrderTest       12 passed
php artisan test --filter PosRefundByAmountTest        19 passed
php artisan test --filter ReportTest                   20 passed
php artisan test --filter DinerTableQuoteTest           5 passed
php artisan test --filter PosOrderMoneyRevisionTest    13 passed
php artisan test --filter 'PosShiftsTest|PosRefundsTest|PosOrdersTest'   68 passed
php artisan test --filter 'Stock|Receiving'           63 passed
php artisan test --filter 'Subscription|PlanEntitlement|Provisioning'    88 passed
php artisan test --filter Lead                        10 passed
pnpm exec vitest run <copy of repro/reproG.vue.test.js>                  7 passed
flutter test <copy of repro/repro_g_payment_test.dart>                   1 passed
flutter test idle_lock, payment_check_changed, _removal, _new_sale_id,
  _non_cash_cap, _pending_orders, live_ticket_survives_config            28 passed
flutter test (xorder_pos_cloud/test/data) platform_settling_orders, cloud_refunds,
  outbox_drain, shift_close_drain, platform_parked_store                 115 passed, 3 skipped
```
The Vitest file runs the real function text cut from the `.vue` files with stubs; it does not mount the screens. All temporary copies were removed from the suites.

### Running the repro files again
| File in `repro/` | Copy to (then delete the copy) | Run from |
|---|---|---|
| `ReproGDinerOrderTest.php` | `API/tests/Feature/` | `API`, with a throwaway `APP_KEY` |
| `ReproGPosMoneyTest.php` | `API/tests/Feature/Pos/` | `API`, same |
| `reproG.vue.test.js` | `MENU/src/reproG.test.js` | `apps/xorder-cloud` (its paths are relative to it) |
| `repro_g_payment_test.dart` | `apps/xorder-pos/packages/shared_module/test/features/` | `apps/xorder-pos/packages/shared_module` |

## Where each item lives
| Item | Route or screen | Role |
|---|---|---|
| G-01, 07, 08 | `POST /api/public/restaurants/{slug}/orders` | guest |
| G-02 | guest menu, cart and success dialog | guest |
| G-03 | `POST /api/pos/tables/{table}/settle`; till payment screen | cashier |
| G-04 | till payment screen | cashier |
| G-05, 11 | `PATCH /api/dashboard/orders/{order}/status`; dashboard Orders | staff with `orders.update` |
| G-06 | `GET /api/dashboard/stats`, `/orders`, `/reports/products-by-time` | owner |
| G-09, 10 | `POST /api/pos/refunds` | cashier or supervisor |
| G-12 | `POST /api/dashboard/tables/{table}/visit/finish` | floor staff |
| G-13 | `POST /api/pos/orders/{order}/payments` | till |
| G-14 | `POST /api/dashboard/stock-adjustments` | owner, purchasing staff |

Viewport and language do not apply: nothing here was checked on a screen.

## Risks
- G-01 and G-03 change contracts with menus and tills already in use: add fields, never require them at first, cloud before till.
- G-06 will change figures owners have already seen. Tell them before it ships.
- G-05's 409 needs the dashboard to handle it in the same release.
- The Flutter and Vue code was being edited by other agents during these runs; rerun the repro files after their work lands.

## Files added
`G.md`, `repro/ReproGDinerOrderTest.php`, `repro/ReproGPosMoneyTest.php`, `repro/reproG.vue.test.js`, `repro/repro_g_payment_test.dart`. Nothing else was changed, and nothing was committed.

## Not done
- Nothing was clicked in a browser or on a real till. No Arabic, width or theme checks.
- Known open items in my P0 area, not re-tested: XORD-062, 105, 106, 111, 115, 126, 136, 143, 146, 147, 150.
- Audit: payments taken through `addPayment` (`PosOrderService.php:371`) write no activity line of their own; `OrderPayment` is not `Auditable`. The payment row keeps till, shift and staff. By reading only.
- Search (`Admin/LeadController.php:30-35`, `Dashboard/OrderController.php:162` and others) uses `like`, which is case-sensitive on PostgreSQL and not on SQLite: "cafe" would not find "Cafe" in production. Needs one check on PostgreSQL before it is called a defect.
- PostgreSQL, by reading only: `addPayment` reads the balance outside its transaction with no lock, so two tills paying one order at once could overpay; shift close reads expected cash with no lock; two first-time sales with one key rely on the unique index and may answer 500 once.
- Not covered: receipt versus report rounding, currency, cash drawer events, reopening bills, plan behaviour offline, expiry to reactivation on a live tenant, purchase returns, dashboard occupancy and popular items.
- The other P1 and P2 rows (seating, waiter devices, kitchen, landing page) were not in my part.

## Requests
- **C:** G-02, with G-01 once the API key is agreed. **B:** the list half of G-05. **E:** G-04, and the till half of G-03.
- **Coordinator:** new items need `XORD` numbers. G-01, G-03, G-04, G-05 and G-06 change money or order rules, so they need the owner's approval first.

## After the review (coordinator, 2026-12-29)
G-06 is fixed on the owner's decision: Home and Orders share one rule (completed orders of the day, less refunds) and the reports subtract refunds. On the final code the two `test_g09_*` repro tests therefore fail, as intended: 15 of the 17 server repro tests still pass, so those problems are still there. The rest have numbers in `docs/qa/XORDER_QA_FINDINGS.md` (XORD-155 onward).

## After this report (coordinator, 2026-12-29)
- G-01, G-02 fixed: `docs/features/diner-order-safe-send/`. Their repro tests describe the old behaviour.
- G-03, G-04 fixed in the till: `docs/features/till-payment-not-lost/`. The server already returned the first payment, so no 422 was added; `test_g07_*` still passes by design. `repro_g_payment_test.dart` describes the old behaviour.
