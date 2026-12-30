# Menu popup — plan and as built (menu-offers-dialog)
Status: **approved by the owner and built 2026-12-28, not deployed** · Replaces the plan of 2026-12-15 · Spec: `FEATURE.md` (D1–D8, BR-1…17, AC-1…14) · Verified against: monorepo `456542f0` + working tree of `feat/floor-sections-timers`. Paths are under `apps/xorder-cloud/`.

**In one line:** two new tables and one switch in the cloud, a "Menu popup" page in the dashboard, and a look-only popup in the diner menu. No price, order, till or contract change.

## 1. What the code check found
| # | Finding | Evidence | Effect on the plan |
|---|---|---|---|
| F1 | The price on a menu card can come from the item's default size, including size groups applied automatically by category. | `MenuItemPublicResource`, `MenuItem::displayPricing()` (`:221`), `PublicMenuService.php` (`withAutoOptionGroups`) | A best seller must load the same relations, or it would show a different price from the menu. A test compares the two. |
| F2 | Deleting a menu item is a soft delete; its row stays. | `MenuItem.php:17` | A card finds a deleted item with `withTrashed()` and hides itself. |
| F3 | "Being served now" already exists, in the restaurant's timezone. | `Category::isAvailableNow()` (`:65`), `Restaurant::localTimezone()` (`:125`) | Reused for BR-10 and BR-11. The app stores times in UTC. |
| F4 | Restaurant changes make tills re-read their setup only for logo, colour and languages. | `PosConfigVersion.php:76-100` | The new switch does not touch the tills. |
| F5 | The review invite is checked asynchronously, and at a table only after the table session opens. | `menu/src/App.vue:108-126`, `useTableSession.js:120-168` | Needs an explicit order between the two popups (P5). |
| F6 | The menu page counts one view per call to its endpoint. | `PublicMenuApiController.php` (`MenuViewDaily::record`) | The popup endpoint must not count views. |
| F7 | Menu writes use `menu.*` rights and `subscription.writable`; lists are reordered through `ReorderRequest`. | `routes/api.php:445-492`, `CategoryController.php:205` | Same gates and same reorder pattern. |
| F8 | A JavaScript test runner exists (`pnpm test`, Vitest, 142 tests passing on 2026-12-28). | `package.json`, `vitest.config.js` | The project skill still says there is none; that text is stale. |

## 2. Choices this plan makes
- **P1** The popup has its own public endpoint, called after the menu has loaded. The menu's own response does not change.
- **P2** The server decides which cards are live and sends only those. The phone does no filtering by date or stock.
- **P3** The existing combo tables are not used. A combo card is display text with a price.
- **P4** "At most 10" counts cards that are switched on, including scheduled and ended ones. It is checked under a lock on the restaurant row, as the category limit is.
- **P5** Order of popups:
  - The popup waits for the review check, when reviews are enabled in the menu data.
  - It never opens over another window. If the guest already opened an item or the cart, it appears when that closes.
  - At a table, the invite can become due after the popup is already open. The invite then waits until the popup closes.
  - The popup waits at most 4 seconds for the review check, so on a very slow connection the invite can also come second.
  - These are the only two cases where the invite comes second; the two windows never overlap.
- **P6** "Every time it opens" means once per page load. Nothing is stored on the phone.
- **P7** If the popup request fails or takes over 8 seconds, nothing is shown and nothing is reported to the guest.

## 3. Stages

### Stage 1 — Cloud API (`apps/api`)
**Migrations (additive, three files)**

| Table | Columns |
|---|---|
| `menu_popup_cards` (new) | `id`, `restaurant_id` (cascade), `type` (`best_seller`, `deal`, `combo`), `title_ar`/`title_en` (150), `text_ar`/`text_en` (500), `benefit_ar`/`benefit_en` (120; empty = free), `image_url`, `price` (10,2; combo only), `is_active` (default false), `starts_at`, `ends_at`, `sort_order`, timestamps. Index `(restaurant_id, sort_order)` |
| `menu_popup_card_lines` (new) | `id`, `restaurant_id` (cascade), `menu_popup_card_id` (cascade), `role` (`item`, `buy`, `get`), `menu_item_id` (nullable, null on delete), `name_ar`/`name_en` (150, typed items), `quantity`, `sort_order`. Indexes on the card and the item |
| `restaurants` | `menu_popup_enabled` boolean, default false |

**Code**
- Models `MenuPopupCard` and `MenuPopupCardLine`, both `BelongsToRestaurant`; the card is `Auditable`.
- `MenuPopupService`: save a card with its lines in one transaction, the limit of 10, card status, and the live cards for guests.
- One status rule used by both dashboard and guests: `live`, `off`, `scheduled`, `ended`, `item_unavailable`.

**Dashboard endpoints** (in the existing menu route group)

| Method and path | Right |
|---|---|
| `GET dashboard/menu-popup` (switch, cards, each card's status) | `menu.view` |
| `PATCH dashboard/menu-popup` (switch) | `menu.update` |
| `POST dashboard/menu-popup/cards` | `menu.create` |
| `PUT …/cards/{card}`, `PATCH …/cards/{card}/status`, `PATCH …/cards/reorder` | `menu.update` |
| `DELETE …/cards/{card}` | `menu.delete` |

**Validation**
- Best seller: exactly one menu item and no other text.
- Deal: a title, at least one "buy" and one "get" line.
- Combo: a title, at least one item, and a price.
- Each line has either a menu item of this restaurant or a typed name, never both. Quantity 1–99.
- End after start. Names follow `ContentLanguages`; updates keep text in switched-off languages.

**Guest endpoint:** `GET public/restaurants/{slug}/menu-popup`
- Its own rate-limit key. Returns live cards in order, or an empty list when the switch is off, nothing is live, or the menu is not visible. Unknown restaurant: 404.
- Sends display fields only. **No menu item ids**, since nothing is tappable.
- Always releases the tenant override in a `finally`, and does not count a menu view.

**Tests:** `tests/Feature/MenuPopupTest.php`

| Proves | Test |
|---|---|
| AC-1, 3 | Order, mixed types, switch off, no live card |
| AC-4 | Card price equals the menu endpoint's price: plain item, discounted item, sized item, automatic size group; and after a price change |
| AC-5 | Start and end moments in a non-UTC timezone |
| AC-6 | Item unavailable, deleted, category hidden, outside serving hours; then back again |
| AC-7 | Same order with popup on and off: equal lines and total |
| AC-9 | Typed name is absent from the menu, the item list and the till's setup data |
| AC-10 | Other restaurant's card 404 on every route; other restaurant's item 422; 403 per right; read-only subscription refused |
| AC-11 | Eleventh active card refused, on create, edit and switch-on |
| Regressions | Menu response unchanged, menu view not counted twice, till setup version unchanged |

**Rollback:** revert the code; the new tables and column can stay unused.

### Stage 2 — Dashboard (`apps/web`)
- `pages/dashboard/MenuPopupView.vue`, route `dashboard.menu_popup`, and a "Menu popup" entry in the Menu section of the side menu.
- Master switch, then the ordered card list: type, title, status in words, on/off, edit, delete, and up/down buttons for order (they also work by keyboard and on phones).
- Form in the shared `Modal`: choose the type first, then only that type's fields; menu item search, or "type a name"; `ImageUploader`; dates labelled with the restaurant's timezone.
- A notice on deals and combos: the cart charges full price, the cashier must apply the offer, and delivery or WhatsApp orders cannot be adjusted here (FEATURE E1).
- Controls hidden without the right. Loading, empty and error states. Arabic and English.
- **Tests:** `nav.config.test.js` (entry and right), Vitest for the form-to-request helper.
- **Rollback:** remove the route and the menu entry.

### Stage 3 — Diner menu (`apps/menu`)
- `components/MenuPopup.vue`, loaded separately from the first screen, plus `composables/useMenuPopup.js` holding the "may it open now?" rule.
- Cards are plain content: no links, no buttons, no pointer cursor, no press effect. A tap anywhere, cards included, and Escape close it; a visually hidden close button serves screen readers (D13).
- Deal and combo cards no longer show "Applied at the cashier" (removed by the owner, D9).
- Focus moves to the popup window, Tab goes to the list, and focus returns afterwards; the list scrolls inside the popup; reduced motion respected.
- `App.vue`: added to `hasOverlay` and `closeTopOverlay`, and to the review-invite ordering (P5).
- **Tests:** Vitest for the opening rule (AC-2, AC-13) and for the failed request (AC-12).
- **Browser check:** AC-2, 8, 12, 13, 14 in Arabic and English at phone width. **A person** repeats AC-14 on a real phone.
- **Rollback:** remove the component from `App.vue`.

## 4. Impact
| Area | Result |
|---|---|
| Money, orders, receipts, reports | None. `DinerOrderPricing` and `PublicOrderController` are not edited. |
| Till, waiter app, POS contract | None |
| Existing responses | None changed; new endpoints only |
| Tenant isolation | Scoped models, item ids checked against the restaurant, guest endpoint by slug |
| PostgreSQL (by reading only; tests use SQLite) | Two new tables. The new `restaurants` column has a constant default, so no table rewrite, but it takes a brief exclusive lock on `restaurants`; the new foreign keys briefly block writes on `restaurants` and `menu_items`. |
| Venue types | Café, food truck and restaurant served. Cloud kitchen: weak fit (E1). |
| Deploy | Cloud only, one deploy. Migrations run first; an older open menu tab simply never asks for the popup. |

## 5. Risks
- **Guests may feel misled** by "free" on the popup and full price in the cart. The cashier note and the dashboard notice reduce this; they do not remove it.
- **Priority:** this is new feature work while the standing priority is cloud stability (2026-12-02).

## 6. Verification commands
- `cd apps/xorder-cloud/apps/api && php artisan test --filter MenuPopup`, then the full suite
- `cd apps/xorder-cloud && npx -y pnpm@9.12.0 test` and `npx -y pnpm@9.12.0 build`

## 7. Approvals
Given 2026-12-28: this plan (P1–P7) and the three additive migrations, written and run on the in-memory test database only.

Committing was approved the same day. Still needed: approval for anything reaching `xorder-cloud` `main` (after `/release-check`).

## 8. Open questions
None that block the build.
