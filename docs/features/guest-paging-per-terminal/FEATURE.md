# Guest paging per till, with the day and shift order numbers — guest-paging-per-terminal
Status: **Stage 1 built (uncommitted), Stages 2–3 planned** · 2026-12-15 · Source: the owner, 2026-12-15: "Receipt number or order number still not show number only, it should be order number per shift, this what we agreed about"; then (answers to two questions) "Per Day as top below it shift" and "It's not per branch it should be per terminal. I was thinking if there is an option to send a request to get the latest order on this terminal … without any user input"; then "Yes, write the spec" for the variant with a confirm step. · Verified against: monorepo `baacf5a6` (`apps/xorder-cloud`, `apps/xorder-pos`) plus the uncommitted working tree of `feat/floor-sections-timers` (about 187 dirty files in cloud and 186 in POS, unrelated to this spec, not reverted).

## 1. Summary
Each till gets its **own counter QR**. A guest who has just paid scans the QR of the till they paid at, and the phone opens on **that till's latest paid order** with nothing to type. The page asks "Is this your order? **17**" and offers the till's one or two previous orders as one-tap alternatives. The order is then followed exactly as today until it is Ready. The number shown, large, is the branch's **day order number** (XORD-036); a smaller **shift order number** for that till is shown below it, on the slip and on the phone.

## 2. Why
- Today the guest types the digits at the end of the invoice number (`MAIN-2026-000042` → "42"). The owner wants the short order number, not the invoice number, and no typing at all.
- The slip shows the day order number only as a small secondary row next to the invoice number (`receipt_document.dart:315-321`), so guests read the wrong number.
- Venue models: **café** and **food truck** (counter, pay first, guest waits nearby) gain most; a quick-service restaurant with counter pickup gains too. A full-service restaurant with table service rarely pages. A **cloud kitchen** has no guests on site: not applicable.

## 3. Goal and success
- A guest scans the till's QR within a few minutes of paying, taps once to confirm, and follows their order: zero digits typed.
- The number they see on the slip, on the phone and called out at the counter is the same short day number.
- Success: in a counter rush (orders paid back-to-back on one till) the guest who scans a little late can still pick their own order from the list; an order is never silently attached to the wrong guest.

## 4. Users, roles and permissions
| Who | Does | Permission |
|---|---|---|
| Guest (no account) | Scans a till's QR, confirms their order, follows it | none (public page, rate-limited) |
| Owner / manager | Sees, downloads and prints each till's counter QR in the QR design | `settings.view` (as the counter QR page today, `routes/api.php:388-392`, router `apps/web/src/router/index.js:206`); printing needs the `qr_menu` plan feature (print page) |
| Cashier | Prints the slip; marks Ready on the till or the dashboard (unchanged) | existing |
| Platform staff | none | — |
Plan feature: guest paging (`guest_paging`) as today; no new permission. **UNVERIFIED:** the exact feature key that gates the counter QR route (read `routes/api.php:385-392` during `/implement`).

## 5. Today
**Cloud**
- Counter QR: one per restaurant, `Restaurant::pagerJoinUrl()` (`apps/api/app/Models/Restaurant.php:341`) → `/menu/p`; dashboard page `PagerQrView.vue`; API `GET dashboard/pager-qr`, `GET dashboard/pager-qr/download` (`PagerQrController.php:22-36`).
- Lookup: `POST public/restaurants/{slug}/pager-lookup` (`routes/api.php:1056-1061`) → `PagerLookupService::find` (`app/Services/PagerLookupService.php:38-70`): matches the typed digits against the **tail of the invoice number** of this restaurant's `channel = pos` orders of the last 12 h (`:73-82`); one match gets a pickup token and `PREPARING` (`:90-111`); `pickup_display_ref` = invoice tail (`:105-106`); the tracking page shows `pickup_display_ref` (`PublicOrderTrackingController.php:139`).
- Every till order already records **its till and its shift**: `orders.pos_terminal_id`, `orders.pos_shift_id` (migration `2026_09_02_000600_add_pos_columns_to_orders_tables.php:41-42`), set from the authenticated device on upload (`PosOrderService.php:254-255`).
- Tills: `pos_terminals` (restaurant, branch, `terminal_id` uuid, `name`, state; `2026_09_02_000500_create_pos_terminals_and_pairing_codes_tables.php:31-49`). Shifts: `pos_shifts` per terminal (`2026_09_02_000900_…:24-37`).
- Missing on the cloud: the day order number and any shift order number (no column; grep finds none), a public per-till token, a per-till lookup.

**POS**
- Day order number (XORD-036): one counter per **branch and business day**, shared by all tills of a branch on PostgreSQL; built as migration 69 on this branch, **uncommitted and not applied to any real database** (`docs/features/shift-order-number/FEATURE.md` status; `docs/qa/XORDER_QA_FINDINGS.md` XORD-036). On a **cloud till (SQLite)** each till counts on its own (`docs/features/shift-order-number/TECHNICAL.md:16`).
- The slip prints it as a secondary row after the invoice number (`packages/shared_module/lib/features/receipt/receipt_document.dart:315-321`).
- The order upload (`POST /api/pos/orders`, `cloud_api.dart:236-241`, body built in `apps/xorder_pos_cloud/lib/data/cloud/outbox_drain.dart:374,466`) carries `shift_client_id` but **not** the day order number ("cloud payload unchanged", XORD-036).
- Shift order number: **does not exist**. Shifts are one open per terminal (`shift-order-number/FEATURE.md` §5).
- **UNVERIFIED:** whether the on-premises (offline) till flavour uploads orders to the cloud at all; the shared-QR feature says paging works only for "orders taken on a till connected to the cloud" (i18n `pagerQr.note`).

## 6. Scope
**In**
- A counter QR per till (active, paired terminals), shown and printed per till on the dashboard counter QR page, in the restaurant's QR design (Brand hero print page).
- The per-till join page: latest paid order of that till plus up to two previous ones, confirm with one tap.
- A shift order number on the till, per till and per shift.
- The till sends the day order number and the shift order number with each order (additive fields); the cloud stores them.
- The slip: day order number large at the top, shift order number small below it; the invoice number stays.
- The tracking page: day number large, shift number below.

**Out**
- Changing the invoice number or its sequence (XORD-036 BR-1).
- Sharing a day counter across several **cloud** tills of one branch (each cloud till counts alone today; see 11).
- A QR printed on each receipt (shared-QR BR-10 stays).
- Kitchen display, push notifications beyond what guest paging already does.
- Reports by order number.

## 7. Behavior and business rules
- **BR-1** Each active paired till has its own counter QR. It encodes a link to the join page with a **random, unguessable per-till token**, never the till's internal id or its pairing `terminal_id`. *(suggestion for /implement: a new `pos_terminals` column; see 13 O1)*
- **BR-2** Scanning opens the join page for that till. The cloud lists that till's **paid, page-eligible** orders (`GuestPagingService::isEligible`) settled in the last **10 minutes** (assumption, configurable; O2), newest first, at most **3**.
- **BR-3** The page shows the newest as "Is this your order? **17**" with a confirm button, and the other one or two as one-tap alternatives ("No, mine is 16 / 15"). Nothing is linked until the guest taps.
- **BR-4** Tapping an order links the phone exactly as today: the order gets its tracking token and `PREPARING` if it has none, an order that has a token keeps it (shared-QR BR-4, `PagerLookupService::page`). Idempotent; several phones may follow one order (shared-QR BR-7).
- **BR-5** No order in the window: "Your order isn't here yet", retrying on its own for a short time (as shared-QR BR-5), with a manual retry.
- **BR-6** The page shows only numbers and status: day number, shift number, state. Never items, names, phone or amounts (shared-QR BR-8).
- **BR-7** **Day order number**: as XORD-036 (branch + business day, starts at 1, never reused, voids keep theirs, none when no business day is open). It is shown large on the slip and on the phone, and is what the cashier calls out.
- **BR-8** **Shift order number**: a counter per till **and** shift, starting at 1 when that till opens a shift, +1 per settled order on that till, never reused, kept by voids, none when the till has no open shift. Allocated by the till, like the day number (no cloud round-trip needed to print).
- **BR-9** The till sends both numbers with the order (`day_order_number`, `shift_order_number`, nullable integers). The cloud stores them as sent; the cloud never computes or changes them. Old tills that don't send them keep working (fields absent → null).
- **BR-10** `pickup_display_ref` becomes the day order number when present, else today's invoice tail (so older tills still page).
- **BR-11** A till that is revoked, unpaired or deleted: its QR opens a plain "This counter QR is no longer active" page (404, `noindex`), like an unknown `/q/` code.
- **BR-12** Lookups and confirms are rate-limited per address, with room for a busy counter's shared Wi-Fi (as shared-QR BR-9).
- **BR-13** Tenant isolation: a till token resolves to exactly one till, hence one restaurant and branch; only that till's orders are ever listed.
- **BR-14** The current restaurant-wide counter QR and typed lookup: kept as is until the owner decides (O3).

## 8. Acceptance criteria
- **AC-1** Given till A with orders 15, 16, 17 paid in the last 10 minutes, when a guest scans A's QR, then the page offers 17 first and 16, 15 as alternatives, each with its shift number. *(cloud feature test for the list; person on a phone for the page)*
- **AC-2** Given the guest taps 17, then the phone follows order 17, which gets a token and `PREPARING` if it had none; tapping again or from a second phone returns the same token. *(cloud feature test)*
- **AC-3** Given till B of the same branch paid order 18 a moment ago, when a guest scans A's QR, then 18 is not offered. *(cloud feature test)*
- **AC-4** Given another restaurant's till token, then none of this restaurant's orders is reachable, and an unknown or revoked token returns the inactive page with 404. *(cloud feature test)*
- **AC-5** Given no paid order on A in the window, then the page says "not here yet" and retries on its own. *(cloud feature test for the empty answer; person for the retry)*
- **AC-6** Given an order uploaded with `day_order_number = 17` and `shift_order_number = 5`, then the cloud stores both and the tracking page shows **17** large and 5 below. Given an upload without them, then both are null and paging shows the invoice tail as today. *(cloud feature test; contract test on the till side)*
- **AC-7** Given a till opens a shift, then its first settled order has shift number 1 and the next 2; a second till's shift counts on its own; a new shift on the same till starts at 1; a void keeps its number; a replayed submit spends none. *(POS repository tests, PostgreSQL and SQLite)*
- **AC-8** Given an order with both numbers, then the slip prints the day number large at the top and the shift number below it, in Arabic and English, and a reprint is identical; without numbers the rows are left out. *(POS `receipt_document_test.dart`; a person on paper)*
- **AC-9** Given the owner opens the counter QR page, then each active till of the restaurant is listed by branch and till name with its QR, a download, and print buttons that print that till's QR in the QR design. *(cloud feature test for the data; browser check)*
- **AC-10** Given a linked order, when it becomes Ready, then the phone shows Ready, rings and vibrates, exactly as today. *(reuses guest paging; person on a phone)*
- **AC-11** Lookups over the limit get 429 and link nothing. *(cloud feature test)*

## 9. Edge cases and failure modes
- **Late scan in a rush:** the guest's order is no longer the newest; it is still in the list of 3 (BR-3). If more than 3 orders were paid on that till before they scan, theirs drops out: the page says so and points to the cashier (O4: offer "show more" or the typed number).
- **Sale not yet on the cloud** (slow or lost connection, outbox): "not here yet" plus retry (BR-5). An offline till cannot page until its order reaches the cloud; nothing is invented.
- **Two guests confirm the same order:** both follow it (BR-4). A guest taps the wrong one: they see the wrong number vs their slip and can go back to the list (`/p/{token}`); low harm (only status shown), same as the shared-QR prankster case.
- **Idempotency:** a replayed upload keeps the numbers already stored; a replayed confirm returns the same token.
- **Concurrency:** two phones confirming at once: row lock as today (`PagerLookupService::page`).
- **No business day open:** no day number; the page shows the shift number alone, or the invoice tail if neither (BR-10).
- **No open shift:** no shift number; the row is left out.
- **Till moved to another branch, renamed (POS-BE-028) or re-paired:** the QR follows the till record; a re-pair that creates a new till record needs a new QR (BR-11).
- **Arabic / RTL / digits:** numbers shown in Latin digits inside `<bdi>`, labels in both languages; confirm buttons large enough for a thumb.
- **Plan and licence:** without guest paging the page and QR are not offered; `max_terminals` limits how many QRs exist.
- **Very large data:** the query is bounded to one till and 10 minutes.
- **Day boundary:** an order paid just before the business day closes keeps its number; the 10-minute window is time-based, not day-based.

## 10. Impact
- **Apps:** `xorder-cloud` (API, `apps/menu` join page, `apps/web` counter QR page and print page), `xorder-pos` (shift counter, upload fields, slip layout).
- **Contract:** a new additive item on `POST /api/pos/orders`: optional `day_order_number`, `shift_order_number` (integers ≥ 1). Must be written as **PROPOSED** in `docs/coordination/BACKEND_TO_POS.md` (cloud-owned) and accepted before either side relies on it. No existing READY item covers it. Response shape unchanged.
- **Data (cloud):** additive nullable columns on `orders` (`day_order_number`, `shift_order_number`) and a per-till public token on `pos_terminals`; an index for "this till's recent paid orders" (`pos_terminal_id`, `created_at`) to be checked against existing indexes. No backfill.
- **Data (POS):** a shift counter (column on the order, counter per shift) on PostgreSQL and SQLite; depends on migration 69 (day number) landing first.
- **Permissions:** none new.
- **Localization:** new strings in `apps/menu` and `packages/ui` (en and ar), POS receipt strings (en and ar).
- **Documentation:** this folder; `guest-paging-shared-qr` (BR-14 / O3), `shift-order-number` (cloud payload line), `dynamic-qr` (counter source per till on the print page), XORD-036 in the QA file.
- **Deploy order:** cloud first (accepts and stores the fields, per-till QR and page; old tills keep paging by invoice tail), then the POS release (sends numbers, new slip). Every till of a branch on the new POS build before POS migrations are applied (XORD-036 rule).

## 11. Dependencies, known gaps, risks
- **Depends on** XORD-036 (migration 69) being committed, tested and released; on guest paging S1–S3 (live).
- **Risk: cloud tills share no day counter.** On SQLite each cloud till numbers its own orders (`shift-order-number/TECHNICAL.md:16`), so two cloud tills in one branch can both print "17". Per-till paging still finds the right order (it is per till), but the called-out number can repeat across tills. Owner to decide (O5).
- **Risk: wrong order in a rush** (mitigated by the confirm step and the list of 3, BR-3).
- **Risk: printed QRs per till** must be reprinted if a till is replaced.
- Known gaps it does not rely on: KDS, aggregators, loyalty, tips.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1, AC-3, AC-4, AC-5, AC-11 | Cloud feature tests on the new per-till lookup (SQLite; PostgreSQL behaviour reviewed by reading) |
| AC-2 | Cloud feature test (idempotent link, two phones) |
| AC-6 | Cloud feature test on `POST /api/pos/orders` with and without the fields; POS `outbox_drain` request-shape test |
| AC-7 | POS repository tests on PostgreSQL and SQLite |
| AC-8 | POS `receipt_document_test.dart`; a person on paper |
| AC-9 | Cloud feature test for the page data; browser check of print in the design |
| AC-10 | A person on a phone (Wi-Fi setup in `dynamic-qr` session notes: `{slug}.<lan-ip>.sslip.io:8080`) |
Needs a person: the join page on a real phone, sound and vibration, the slip on paper in Arabic.

## 13. Decisions and open questions
**Decided (2026-12-15, the owner)**
- **D1** Day order number (XORD-036, per branch and business day) large on top; the till's shift order number below it.
- **D2** Counter QR per till (terminal), not per restaurant or branch.
- **D3** No typing: the QR resolves to that till's latest paid order.
- **D4** With a confirm step: "Is this your order? 17" plus the previous one or two as alternatives.

**Open**
- **O1** Per-till token: a new random column on `pos_terminals` (recommended) vs reuse of an existing identifier. *(suggestion)*
- **O2** Window and list length: 10 minutes and 3 orders are assumptions. Busy cafés may want 15 minutes or 5 orders.
- **O3** Keep the restaurant-wide counter QR with typed number as a fallback, or retire it? Recommended: keep it until per-till QRs are printed everywhere.
- **O4** When the guest's order has dropped out of the list: "show more", the typed number, or "ask the cashier"?
- **O5** Cloud tills: accept a per-till day number (repeats across cloud tills of a branch) or have the cloud allocate a shared one (a contract and online-only change)?
- **O6** "Paid" for a pay-later order: only settled orders are listed; confirm that open table checks are never offered.

Next: `/implement guest-paging-per-terminal`. Needs approval for: cloud migrations (`orders` columns, `pos_terminals` token), the new POS→cloud contract item (PROPOSED → READY), POS migrations (shift counter) and their rollout order, the slip layout change, and anything reaching `xorder-cloud` `main`.
