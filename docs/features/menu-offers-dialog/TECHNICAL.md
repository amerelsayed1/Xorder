# Offers and top items dialog — implementation plan
Status: **plan, awaiting approval** · 2026-12-15 · Spec: `FEATURE.md` (D1–D4; O3 assumed: top items = automatic or picked) · Verified against: monorepo `baacf5a6` + working tree of `feat/floor-sections-timers`. Paths below are under `apps/xorder-cloud/`.

## 0. What the re-check found
| # | Finding | Evidence | Effect |
|---|---|---|---|
| F1 | Menu items have `is_available`, `is_featured`, `discounted_price`, soft deletes, and a **required** `category_id`. | `apps/api/app/Models/MenuItem.php:17-39`; migration `2026_06_27_002003…:15` | An offer-only item still belongs to a category. |
| F2 | The public menu lists items through `PublicMenuService::loadMenu()` (categories → items, plus the featured rail). | `app/Services/PublicMenuService.php:49-100` | Offer-only items must be filtered out in both queries there. |
| F3 | A diner order can buy any available item that is being served, by id; it does not need the item in the menu lists. | `app/Services/DinerOrderPricing.php:57, 90` | An offer-only item can be ordered from the dialog at its server price with no pricing change (D4). |
| F4 | Lines keep the item id: till orders and waiter rounds in `order_items.menu_item_id` (`PosOrderService.php:299`), diner orders in `orders.items[].menu_item_id` (`DinerOrderPricing.php:192`). Table-round lines from the QR menu (`PublicOrderController.php:382`) set no `menu_item_id` (**UNVERIFIED** whether it is filled later). | code | Automatic top items count by item id from both places; lines without an id are skipped, not matched by name. |
| F5 | Today's dashboard "top items" counts by name over all time, scanning every order. | `InsightsController.php:269-294` | Not reused; a new bounded query (30 days) with a cache. |
| F6 | Menu permissions: `menu.view` / `menu.create` / `menu.update` / `menu.delete`, inside the dashboard group with `subscription.writable` on writes. | `routes/api.php:442-488` | Offers use the same gates. |
| F7 | Images go through `POST uploads/image` and are stored as a URL. | `routes/api.php:996` | The offer image reuses it. |
| F8 | The scheduler exists (`routes/console.php:12-25`). | code | Not needed: top items use a 1-hour cache filled on first request. |
| F9 | The till receives menu items through the bundle (`PosBootstrapService.php:216`). | code | Offer-only items still go to the till (the cashier can ring them up and apply the deal by hand, D4). |

## 1. Decisions taken by this plan (change any before approval)
- **P1** Dialog data comes from its own public endpoint, loaded after the menu, so the menu payload is unchanged and never waits.
- **P2** Offer-only item = a normal menu item with a new flag `offer_only`; created from the offer form (name, price, image, category). Hidden from the diner menu lists and the featured rail; visible on the dashboard items list with an "Offer only" badge; sent to the till like any item.
- **P3** Settings live in one JSON column `restaurants.menu_dialog`: `{mode: off|latest_offer|top_items, top_items_mode: auto|picked, picked_item_ids: [..≤5]}`. Default `off`.
- **P4** Automatic top items: last 30 days, orders not `CANCELLED`/`PENDING`, by item id (F4), available + served now + not offer-only, top 5, cached 1 hour per restaurant.
- **P5** Once per visit = `sessionStorage` on the phone, keyed by restaurant and by what is shown (a new offer shows again).
- **P6** No new plan feature key in v1 (O5 open): available to every restaurant with the menu.

## 2. Stages
### Stage 1 — Cloud API: offers, settings, public read
- **Migrations** (additive):
  - `create_menu_offers_table`: `id, restaurant_id (fk, cascade), title_ar, title_en, body_ar, body_en (text, nullable), deal_ar, deal_en (string 120, nullable — e.g. "Order 2, get the 3rd free"), image_url, is_active (bool), starts_at, ends_at (nullable), timestamps`; index `(restaurant_id, is_active, created_at)`.
  - `create_menu_offer_items_table`: `id, menu_offer_id (fk, cascade), menu_item_id (fk, cascade), sort_order`; unique `(menu_offer_id, menu_item_id)`.
  - `add_offer_only_to_menu_items`: `offer_only` bool default false.
  - `add_menu_dialog_to_restaurants`: `menu_dialog` json nullable.
- **Models**: `MenuOffer` (`BelongsToRestaurant`, `Auditable`), items relation; `MenuItem` gets `offer_only` (fillable through the offer service only).
- **Dashboard API** (inside the menu group, `routes/api.php:442`):
  - `GET offers`, `GET offers/{offer}` — `menu.view`.
  - `POST offers` — `menu.create`; `PUT offers/{offer}`, `PATCH offers/{offer}/active` — `menu.update`; `DELETE offers/{offer}` — `menu.delete`. Writes also `subscription.writable`.
  - Body: texts, dates, image, `item_ids` (this restaurant's items only, validated through the tenant scope), `new_items[]` (name ar/en, price, category_id, image) created as `offer_only` items in the same transaction.
  - `GET/PUT menu-dialog` — the settings (P3); `picked_item_ids` validated as this restaurant's items, max 5.
- **Service** `MenuDialogService`: `forDiner(Restaurant)` → `{mode: 'off'}` | `{mode: 'offer', offer: {...texts, image_url, deal, items: [MenuItemPublicResource]}}` | `{mode: 'top_items', items: [...]}`; latest offer rule (spec BR-2, restaurant timezone); top items (P4) with `Cache::remember` 1 h; drops unavailable, not-served and deleted items.
- **Public**: `GET public/restaurants/{slug}/menu-dialog` (throttle like the menu), restaurant must be publicly visible; `Cache-Control: no-store` (the top-items cache is server-side).
- `PublicMenuService::loadMenu()`: exclude `offer_only` items from categories and the featured rail.
- **Tests (PHPUnit)**: AC-1/2/5 latest offer, dates, switched off, setting off; AC-3 automatic top items (30-day window, cancelled excluded, hidden/unavailable/off-hours excluded, till + diner lines, cache); AC-4 picked order and skipping; AC-6 offer-only item hidden from the menu payload and featured rail, orderable at its server price (diner order test); AC-7 cross-tenant 404 on every offer route, 403 without `menu.*`, foreign `item_ids` rejected (422), read-only plan refused; AC-8 cart total with an offer item = normal price (D4).
- **Rollback**: routes off; migrations additive (down drops tables/columns).

### Stage 2 — Dashboard (`apps/web`)
- New page **Menu › Offers**: list (active, scheduled, ended), create/edit form: titles and text (enabled content languages only), deal line, image upload, dates, items — "Choose from menu" (search picker) or "Add a new item for this offer" (name, price, category, image).
- **Dialog setting** on the same page: Off / Latest offer / Top items; for top items: Automatic (most ordered, last 30 days) or Picked (choose up to 5, drag order).
- Items list: "Offer only" badge.
- Strings en + ar; RTL; loading/empty/error states; controls hidden without `menu.*` (server is the boundary).
- **Tests**: Vitest for pure helpers (status of an offer by dates, picked-list ordering); `pnpm build`; browser check in both languages.

### Stage 3 — Diner menu (`apps/menu`)
- `MenuDialog.vue`: after the menu has loaded, fetch `menu-dialog`; if not `off` and not yet seen this visit (P5), show a bottom-sheet/dialog: offer image, title, text, deal line, items as cards; or "Most ordered" items. Tap an item → existing `ItemModal` → add to cart. Close button, Esc and backdrop close; focus trapped; reduced-motion respected.
- Not shown on `/menu/o/…`, `/menu/p…`, table-bill views.
- **Tests**: Vitest for the once-per-visit key; `pnpm build`; browser and phone check (AC-9).

### Later (not in this build)
Automatic deal pricing (D4 later stage), showing on the till (O1), several offers swiped (O6), plan key (O5).

## 3. Impact
- **Money**: none — prices stay server prices (F3, D4). An offer-only item is priced like any item.
- **Tenant isolation**: every dashboard route through `BelongsToRestaurant`; item ids validated against the tenant scope; public endpoint by slug.
- **Contract**: no POS contract change. The till bundle carries one more column only if the bundle serialises all item fields (**UNVERIFIED**; if it lists fields explicitly, nothing changes). Old tills ignore unknown fields.
- **Response shapes**: public menu payload unchanged except offer-only items no longer appear (new items only). New endpoints only.
- **PostgreSQL (read only)**: two new tables, two nullable/default columns — `ADD COLUMN … DEFAULT false` is metadata-only on PostgreSQL 11+, no table rewrite.
- **Venue models**: café, restaurant, food truck (QR menu); cloud kitchen only via a shared menu link.
- **Priority**: this is new feature work against the owner's "cloud stability first" (2026-12-02).

## 4. Verification commands
- `cd apps/xorder-cloud/apps/api && APP_KEY=… php artisan test --filter 'MenuOffer|MenuDialog|PublicMenu|DinerOrder'`, then the full suite; `vendor/bin/pint --test <changed files>`.
- `cd apps/xorder-cloud && pnpm test && pnpm build`.
- Browser: dashboard offers page and the diner menu, Arabic and English, phone width (needs Docker, i.e. free disk space).

## 5. Approvals needed
1. This plan and decisions P1–P6.
2. Four additive migrations (two tables, `menu_items.offer_only`, `restaurants.menu_dialog`).
3. Hiding `offer_only` items from the public menu lists (a change to what the menu payload contains).
Nothing is committed or pushed.
