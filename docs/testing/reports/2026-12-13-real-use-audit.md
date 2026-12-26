# XOrder audit: real-use walk of the cloud apps on the local stack, 2026-12-13

## Verdict

A diner can browse, order and be served, and the owner can see, accept and complete that order. Every dashboard page loads without an API error. Two things are not ready for a restaurant:

- **Local logins are production logins.** Any token minted on a stack that runs with the production `JWT_SECRET` (the documented Doppler `prd` local setup) would also be accepted by production, because the API never checks the issuer (S1).
- **Item prices silently revert.** An owner can type a new price for an item priced by a category-wide size group, see "saved", and have the price silently put back (S2).

## Scope and setup

- **Stack:** the local Docker stack (`xorder-doppler`), `feat/floor-sections-timers` @ `baacf5a6` plus the uncommitted working tree, including today's UI polish.
- **Keys during the test:** the app and scheduler ran with a **throwaway `JWT_SECRET` and `LICENCE_SIGNING_KEY`**, with the owner's approval. The hashes were checked against Doppler: the container held `47a09d…`, production is `e9571c…`. Afterwards both containers were restarted on the Doppler `prd` keys and checked again (match).
- **Sign-in:** local tokens were minted for user 2 (owner, Mahsoub) and user 1 (Super Admin). They were deleted from the browser and from disk afterwards. No password was used.
- **Outbound effects:** the stack has `MAIL_MAILER=log`, `QUEUE_CONNECTION=sync`, and no WhatsApp or storage keys. Nothing left the machine. No licence was issued.
- **Data left behind (local only):** test order **ORD-13** (completed, 55.00), test customer "اختبار تدقيق" (01012345678, fictitious), and two pairs of audit rows from the price edit. The item price ended where it started, at 0.00.
- **Roles walked:** the diner on a 375×812 phone viewport (Arabic, then English), the owner at 1280×800 (Arabic), and Super Admin at 1280×800 (Arabic).

## Baseline

See [2026-12-13-1319-project-test-report.md](2026-12-13-1319-project-test-report.md). The API suite passed 1,400 tests once given an app key. Vitest passed 55, all 3 Vue builds succeeded, and POS passed 3,827 with 90 skipped.

## Findings

### S1-1 Tokens are not bound to the platform that issued them (XORD-086)

- **Who it hurts:** every tenant and the platform operator.
- **Where:** `apps/xorder-cloud/apps/api/app/Providers/AppServiceProvider.php:215-239` and `app/Support/Jwt.php:46-53`.
- **Evidence:**
  - `Jwt::issue` writes `iss = config('app.url')`, but `Jwt::parse` and the guard never check it. The guard only checks the signature, `sub`, active status and `rid`.
  - `docker-compose.doppler.yml` documents running the local stack with the `prd` `JWT_SECRET`.
- **What happens:** a token minted or logged into on a local stack, for example user 1 (Super Admin, `rid` null), would authenticate on xorder.io wherever the same `sub` and `rid` exist there. Anyone holding the secret can mint an admin token. Not exercised against production, by design.
- **Fix (api + config):**
  - Verify `iss` (and ideally `aud`) against `config('app.url')` in the guard.
  - Never pass the `prd` `JWT_SECRET` and `LICENCE_SIGNING_KEY` to a local stack: generate local values in `docker-compose.doppler.yml` or use a Doppler `dev` config.

### S2-1 Owner's price edit is silently reverted for items priced by a category-wide size group (XORD-087)

- **Who it hurts:** the owner, and diners who are charged the wrong price.
- **Where:**
  - `apps/web/src/pages/dashboard/ItemForm.vue:51` only sees item-linked groups.
  - `apps/api/app/Services/VariantPricingService.php:30-46` (`syncItem` with `autoGroups`).
  - `MenuItemController::update`, lines 116-138.
- **Evidence:**
  - Mint Lemonade (item 12) sits in category 4, which is linked through `option_group_category` to the shared size group "حجم المشروب" (sizes صغير 0.00, وسط 5.00, كبير 10.00).
  - The form shows "لا توجد مجموعات خيارات" with an editable price.
  - Setting 15 and saving sent `{"price":15,…}`, got `PUT /api/dashboard/items/12 → 200` and a success toast.
  - The DB price stayed `0.00`. The audit log shows `price: 0.00 → 15` then `15.00 → 0.00` on the same save, both credited to the owner.
- **What happens:** the owner believes the drink costs 15. The menu sells a small one for 0.00 (the public menu exposes the size group with صغير = 0.00).
- **Fix (web):** show inherited category or restaurant size groups on the item form and lock the price field the same way as for linked sizes. Alternatively (api), reject a price that a size group will override with a 422 that says so.
- **Data note:** the 0 / 5 / 10 size prices look like surcharges typed into a field that holds absolute prices.

### S4-1 Dashboard "new orders · needs confirmation" counts orders already accepted (XORD-088)

- **Where:** owner home and Orders page header card.
- **Evidence:** with ORD-13 pending, the card showed 1. After pressing قبول the card rose to **2** ("بحاجة إلى تأكيد"), while the "بانتظار التأكيد" tab showed 0. The card counts the NEW status, which here meant ORD-4 from 24 Nov plus ORD-13.

### S4-2 The diner's confirmation dialog puts the colon on the wrong side of the order number (XORD-089)

- **Where:** `apps/menu`, order success dialog.
- **Evidence:** it reads "ORD-13 :رقم الطلب". The order reference should be isolated (`<bdi dir="ltr">`) after the label.

### S4-3 Checkout gives no message for an invalid phone number (XORD-090)

- **Where:** `apps/menu/src/components/CartDrawer.vue:85-106`.
- **Evidence:** with "0101234" the send button only looks faded and nothing explains why. (`attempted` reveals errors only after a press. Worth checking that the message renders on a phone.)

### S4-4 Arabic audit log shows English categories, descriptions and dates (XORD-091)

- **Where:** Super Admin → سجل النشاط.
- **Evidence:**
  - Filter chips `charge`, `pos_licence`, `pos_shift`, `pos_terminal`, `receipt_profile`, `role`, `staff`, `tax_rule`, `tender_type` are untranslated.
  - Entries read `Menu Item "Mint Lemonade" updated`, dated `Dec 13, 2026, 1:55 PM`.

### S4-5 System orders are labelled as WhatsApp orders (XORD-092)

- **Evidence:** ORD-13 was placed through system ordering ("سيصل طلبك مباشرةً إلى المطعم"), yet it is stored with `source: "whatsapp"` and audited as "WhatsApp order ORD-13 accepted".

### S4-6 Order durations shown in raw minutes (XORD-093)

- **Evidence:** the orders list shows "Mahsoub Owner · 10560 د" and "Sara Hassan · 1173 د". Above an hour this should read in hours or days.

### S5-1 Dashboard tables overflow at 1280 px in RTL (XORD-094)

- **Evidence:**
  - Orders: the row actions are cut off at the left edge ("راسل عبر و…") after accepting.
  - Items: the availability column is cut ("ما").

### S5-2 Menu category tabs highlight the wrong section (XORD-095)

- **Evidence:** on mobile, two tabs ("Mezze" and "Sweets") were highlighted while "From the Grill" was on screen. In Arabic, "الحلويات" stayed active while the drinks section was in view.

### S5-3 Restaurant name truncated in the mobile menu header (XORD-096)

- **Evidence:** "محسو…" and "Mahso…" on a 375 px viewport, although there is room.

### S5-4 Public menu fetched twice on load (XORD-097)

- **Evidence:** `GET /api/public/restaurants/mahsoub-restaurnt/menu` was requested twice at page open.

### Data (tenant entry, not code)

- Both drinks show 0.00 (see S2-1). Their photos show a salmon dish and a soup.
- The Arabic menu carries English descriptions (`description_ar` empty).
- Shift #1 has been open since 24 Nov, and ORD-4 has been "جديد" since 24 Nov.

## Worked well

- The diner flow: add, quantity, cart total, two-step checkout, and `POST …/orders → 201`. The server repriced every line (`price_source: server`) and the total (55.00).
- The order lifecycle on the dashboard: accept, then complete. "Today's sales" moved to 55.00, and every change was audited with the actor.
- 39 owner-dashboard routes and 24 Super Admin routes loaded with **no failed API call** and no visible error text.
- Tenant isolation spot checks: the owner's token got **404** on another restaurant's item and **403** on `/api/admin/restaurants`.
- English locale mirrors correctly, and the discounted price shows struck-through.
- Today's UI polish (line icons in the menu, radii, weights) rendered without breakage on every page visited.

## Not covered

- The desktop till and the waiter app (needs a running Flutter build): installer, cashier day, shift close, sync seams. The known failure modes O2-O21 were not re-checked.
- Delivery and dine-in-at-table ordering from the menu, WhatsApp checkout mode, review prompt, order tracking page interaction (only `200` checked), pager QR.
- Writes in purchasing, inventory, staff, roles, branches, taxes, receipt, plans and tenants. Those pages were only loaded.
- Licence issue, renew and rotate (deliberately not done: the licence key is production on this stack).
- Dark mode, and the English dashboard.

## Suggested order of work

1. S1-1: check `iss` in the JWT guard, and stop passing `prd` signing keys to local stacks. Small change, large risk removed.
2. S2-1: show inherited size groups on the item form and lock the price (or 422).
3. S4-1, S4-5: fix the "needs confirmation" count and the source label for system orders.
4. S4-2 to S4-4, S4-6: wording, direction and localisation fixes.
5. S5 items, alongside the open UI polish.
6. Add these findings to `docs/qa/XORDER_QA_FINDINGS.md` as XORD-nnn entries after the owner reviews them.
