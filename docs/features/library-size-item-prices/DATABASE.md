# Database — library-size-item-prices

Migration `apps/xorder-cloud/apps/api/database/migrations/2026_11_29_000100_create_menu_item_option_prices_table.php` (written; run only on the SQLite in-memory test database).

| Column | Type | Notes |
|---|---|---|
| id | bigint pk | |
| restaurant_id | FK restaurants, cascade | stamped by `BelongsToRestaurant` |
| menu_item_id | FK menu_items, cascade | |
| option_id | FK options, cascade | a size of a shared library size group linked to the item |
| price | decimal(10,2) null | null = library price |
| discounted_price | decimal(10,2) null | used only with `price` |
| is_offered | bool default true | |
| timestamps | | |

Unique `(menu_item_id, option_id)`; index `option_id`. Rows exist only where the owner changed something.

PostgreSQL review (by reading; tests run on SQLite): new table only, no backfill, no lock on existing tables; FK cascades from `menu_items` (soft-deleted items keep rows until hard delete) and `options` (library size removed → rows removed). `down()` drops the table. Library option rows now keep their ids across edits (`OptionGroupController::syncOptions`), which is what lets the FK survive.
