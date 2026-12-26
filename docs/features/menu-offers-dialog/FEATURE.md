# Offers and top items dialog on the diner menu — menu-offers-dialog
Status: **proposed** · 2026-12-15 · Source: the owner, 2026-12-15: "plan for allow admin to show dialog with last offer or top ordered items"; answers the same day: dialog on the diner menu when it opens; "Admin create an offer card have two open select from current items or add another items — it can be order 2 and get third for example something like that"; top items: "I need to have two options". · Verified against: monorepo `baacf5a6` + working tree of `feat/floor-sections-timers`.

## 1. Summary
The restaurant admin can switch on a dialog that greets every guest who opens the QR menu. It shows either the **latest offer** the admin made, or the restaurant's **top ordered items**. An offer is a card the admin builds from items already on the menu, or from items added just for the offer, and can describe a deal such as "order 2, get the 3rd free".

## 2. Why
Guests scan, scroll and order the first thing they see; offers and best sellers get no stage. A dialog at the first moment of the visit sells the deal. Helps **cafés, food trucks and restaurants** (all use the QR menu); a **cloud kitchen** benefits only if its menu link is shared with customers.

## 3. Goal and success
- The owner creates an offer in under two minutes and sees it on the menu at once.
- The guest sees the dialog once per visit, can close it in one tap, or tap an item to open it and add it to the cart.
- Measurable later: share of orders that contain an offer or top item (not in scope to report now).

## 4. Users, roles and permissions
| Who | Does | Permission |
|---|---|---|
| Owner / manager | Creates, edits, schedules, switches offers; chooses what the dialog shows | menu-editing capability (existing menu routes' `can:` gate, **UNVERIFIED** exact key) + `subscription.writable` |
| Guest (no login) | Sees the dialog, closes it, taps an item | none |
| Cashier, till | Not involved in v1 (see O1) | — |
Plan: probably a plan feature key (`menu_offers`) so it can be sold by plan — owner to decide (O5).

## 5. Today
- Items have `discounted_price` and `is_featured` (`database/migrations/2026_06_27_002003_create_menu_items_table.php:21,24`). `is_featured` shows a "Popular" badge on the card (`apps/menu/src/components/MenuGrid.vue:191`) and is public (`MenuItemPublicResource.php:35`).
- Top items exist **only on the dashboard**: `InsightsController::topItems()` (`apps/api/app/Http/Controllers/Dashboard/InsightsController.php:269-294`) counts **by item name, over all time**, from `orders.items` JSON, scanning every order. Not suitable for a public page as is (cost, names not item ids).
- The menu already has modals (`ReviewPromptModal.vue`, `ItemModal.vue`, `RestaurantInfoModal.vue`).
- Missing: any offer record, any deal pricing ("buy 2 get 1"), any dialog on opening, any public "top items" endpoint.

## 6. Scope
**In**
- Offers (dashboard): create, edit, delete, switch on/off, start and end date; title and text in Arabic and English; optional image; the offer's items:
  - **pick from current menu items**, or
  - **add an item just for this offer** (not shown in the normal menu).
- Deal description, e.g. "Order 2, get the 3rd free" (see the money rule BR-6 and O2).
- Dialog settings: off / latest offer / top items; top items mode with **two options**: **automatic** (most ordered) or **picked by the admin**.
- Diner menu: the dialog on opening, once per visit; tap an item → its item dialog → add to cart.

**Out**
- Showing it on the till (O1). Push or WhatsApp promotion. Reports on offer performance. Coupons or codes. Loyalty.

## 7. Behavior and business rules
- **BR-1** One setting per restaurant: dialog `off` (default), `latest_offer` or `top_items`.
- **BR-2** "Latest offer" = the most recently created offer that is switched on and inside its dates now (restaurant timezone). None → no dialog.
- **BR-3** Top items, two modes chosen by the admin: **automatic** — the most ordered available items over the last 30 days, QR and till orders, cancelled excluded, counted by item, top 5, recomputed at most hourly; **picked** — up to 5 items the admin orders by hand. Unavailable or hidden items are never shown.
- **BR-4** The dialog shows once per visit (per browser session), has a clear close, and never blocks the menu; it is not shown on the order-number, join, or table-bill pages.
- **BR-5** Offer-only items ("add another item") are real menu items, priced by the server like any other, flagged so they appear only inside offers.
- **BR-6** **Money (D4: option a, display only, in v1):** the server owns prices. A deal ("2 + 1 free") is either (a) **display only** — words on the card, the cart charges normal prices and the cashier applies the deal by hand, or (b) **applied automatically** by the server at checkout on the QR menu and on the till. (b) changes pricing on both apps and needs its own approval (O2).
- **BR-7** Text in the menu's enabled content languages only; Arabic RTL.
- **BR-8** Tenant isolation as everywhere: offers belong to one restaurant; the public endpoint is read by slug.

## 8. Acceptance criteria
- **AC-1** Given an active offer and the setting `latest_offer`, when a guest opens the menu, then the dialog shows that offer's image, title, text and items; closing it keeps it closed for the rest of the visit. *(API feature test for the payload; browser check)*
- **AC-2** Given two active offers, then the newer one is shown; given an expired or switched-off offer, then it is not. *(API feature test)*
- **AC-3** Given `top_items` + automatic, then the dialog lists the 5 most ordered available items of the last 30 days (QR + till), excluding cancelled orders and hidden items. *(API feature test)*
- **AC-4** Given `top_items` + picked, then exactly the admin's items, in the admin's order, skipping any now unavailable. *(API feature test)*
- **AC-5** Given the setting `off`, then no dialog and the public payload says so. *(API feature test)*
- **AC-6** Given an offer-only item, then it is orderable from the dialog at its server price and never appears in the normal menu lists. *(API feature test)*
- **AC-7** Given another restaurant's offer id, then the dashboard returns 404; a user without menu rights gets 403. *(API feature test)*
- **AC-8** Given a deal offer, then the cart total is exactly what BR-6 decided (display only: normal prices). *(API feature test on order creation)*
- **AC-9** Arabic and English, RTL, mobile width: a person checks the dialog. *(person)*

## 9. Edge cases and failure modes
- No orders yet (new restaurant) in automatic mode → fewer than 5 or none → no dialog.
- An offer item deleted or hidden after the offer was made → dropped from the dialog; offer with no items left still shows its text.
- Very large order history → automatic list from a cached hourly job, never a scan per guest.
- Slow network: the dialog loads after the menu; the menu never waits for it.
- Plan downgrade: offers kept but dialog off (O5).
- Images: same upload rules and sizes as item images.

## 10. Impact
- **Cloud API:** new tables (offers, offer items), restaurant setting, dashboard CRUD, public read endpoint, cached top-items job. Migrations are additive.
- **Dashboard (`apps/web`):** an "Offers" page and the dialog setting.
- **Menu (`apps/menu`):** the dialog component, reusing the item dialog and cart.
- **POS:** none in v1. If deals are applied automatically (BR-6 b), the till's pricing and the cloud bundle change: a contract item and a POS release.
- **Localization:** all new strings in en and ar.
- **Deploy order:** cloud then menu and dashboard (one deploy).

## 11. Dependencies, known gaps, risks
- **Risk: deal pricing** (BR-6 b) touches money on two apps; display-only first is the safe path.
- Depends on the cloud-stability priority (owner, 2026-12-02): this is new feature work.
- Known gaps not relied on: loyalty, aggregators.

## 12. How it will be tested
Cloud feature tests for AC-1 to AC-8 (SQLite); Vitest for any pure helper (once-per-visit rule); browser check in both languages and on a phone (AC-9).

## 13. Decisions and open questions
**Decided (2026-12-15, the owner)**
- **D1** The dialog is on the diner menu, when it opens.
- **D2** An offer is a card the admin creates; its items are picked from the current menu or added just for the offer; it can describe a deal like "order 2, get the 3rd".
- **D3** Top items have two options (assumed: automatic, or picked by the admin — confirm, O3).
- **D4** (2026-12-15, "Display only first") Deals are **display only** in v1: the card describes the deal, the cart charges normal server prices, the cashier applies the deal by hand. Automatic deal pricing is a later stage, with its own approval.

**Open**
- **O1** Also on the till? (not in v1)
- ~~O2~~ Decided as D4 (display only first).
- **O3** Confirm "two options" = automatic vs picked by the admin.
- **O4** How often per guest: once per visit (assumed), once per day, or every open?
- **O5** Sold by plan (new feature key) or available to every plan?
- **O6** Several active offers: show only the latest (assumed) or let the guest swipe through them?

Next: `/implement menu-offers-dialog` (O3 assumed as written unless the owner says otherwise). Needs approval for: the new tables and setting (migrations), and any deal pricing (money).
