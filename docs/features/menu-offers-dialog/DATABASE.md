# Database — menu-offers-dialog
Three additive migrations, written 2026-12-28 and run **only** on the in-memory SQLite test database.

| Migration (`apps/xorder-cloud/apps/api/database/migrations/`) | Does |
|---|---|
| `2026_12_28_000200_create_menu_popup_cards_table` | New table: type, texts (ar/en), photo, combo price, on/off, start/end (UTC), order. Index `(restaurant_id, sort_order)` |
| `2026_12_28_000300_create_menu_popup_card_lines_table` | New table: role, menu item **or** typed name, quantity, order. Indexes on restaurant, card and item |
| `2026_12_28_000400_add_menu_popup_enabled_to_restaurants_table` | `restaurants.menu_popup_enabled`, boolean, default false |

- **Ownership:** both tables carry `restaurant_id` and are tenant-scoped. Deleting a restaurant or card removes its rows.
- **Deleted items:** menu items are soft-deleted, so a line keeps its item and the card hides. A hard delete would set `menu_item_id` to null.
- **Limit of 10:** checked in a transaction that locks the restaurant row; there is no database constraint for it. Every save re-reads the card under that lock. At most 100 cards are kept per restaurant.
- **PostgreSQL (by reading, not run):** two new empty tables; the new column has a constant default, so `restaurants` is not rewritten but is locked briefly. The new foreign keys also briefly block writes on `restaurants` and `menu_items`. No `lock_timeout` is set, so deploy at a quiet time.
- **Rollback:** reverting the code is enough; the tables and column can stay unused.
