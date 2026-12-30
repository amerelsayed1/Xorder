# API — menu-offers-dialog
As built 2026-12-28, not deployed, on `456542f0` + working tree. Cloud only; no till contract changes. Source: `routes/api.php`, `SaveMenuPopupCardRequest`, `MenuPopupCardResource`, `Public/MenuPopupCardPublicResource` (under `apps/xorder-cloud/apps/api/`).

## Dashboard (signed-in restaurant user; writes also need `subscription.writable`)
| Method and path (`/api/dashboard/…`) | Right | Body |
|---|---|---|
| `GET menu-popup` | `menu.view` | — |
| `PATCH menu-popup` | `menu.update` | `enabled` |
| `POST menu-popup/cards` | `menu.create` | card |
| `PUT menu-popup/cards/{card}` | `menu.update` | card (replaces its lines) |
| `PATCH menu-popup/cards/{card}/status` | `menu.update` | `is_active` |
| `PATCH menu-popup/cards/reorder` | `menu.update` | `order: [{id, display_order}]` |
| `DELETE menu-popup/cards/{card}` | `menu.delete` | — |

`GET` returns `data: {enabled, timezone, max_active, cards[]}`. Each card carries its own fields, `status` (`live`, `off`, `scheduled`, `ended`, `item_unavailable`) and `lines[]`.

**Card body:** `type`, `title_ar/en`, `text_ar/en`, `benefit_ar/en`, `image_url`, `price`, `is_active`, `starts_at`, `ends_at` (local time of the restaurant, `YYYY-MM-DDTHH:mm`), `lines: [{role, menu_item_id | name_ar/en, quantity}]`.

**Errors:** 422 for an incomplete card, another restaurant's item, an eleventh switched-on card, a 101st card, or a date outside 2000–2099; 403 without the right or with a read-only subscription; 404 for another restaurant's card (422 when it is inside a reorder list).

**Emptied texts:** `text` or `benefit` sent empty in the visible language(s) is emptied in both. Guests fall back to a switched-off language, so the dashboard form shows that text in the visible field.

## Guest
`GET /api/public/restaurants/{slug}/menu-popup`, no login, own rate limit (120 a minute).
- Returns `data: []` when the switch is off, nothing is live, or the menu is not visible. Unknown restaurant: 404.
- Returns only live cards, in the owner's order, with display fields only. It sends no menu item ids.
- Each line of a deal or combo has `role`, `name_ar/en`, `quantity` and `image_url` (the menu item's photo; `null` for a typed name).
- The menu's own response is unchanged, and this call is not counted as a menu view.
