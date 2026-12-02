# Changelog — library-size-item-prices

## 2026-12-02 — cloud half committed (`261c5d80`), not deployed
- Cloud API, migration and dashboard committed alone; cloud suite 1363 passed with only this change on top of `1977033a` (SQLite); web build passes. Not merged to `main`: XORD-076 open.

## 2026-11-29 — built, uncommitted, not deployed
- New table `menu_item_option_prices`; `MenuItem::orderedOptionGroups()` applies per-item size prices (clones, no cross-item bleed); `libraryOptionGroups()` keeps library prices.
- Library save keeps option ids (`options[].id`), and keeps an option's availability when not sent; Extras editor sends ids.
- Item API accepts and returns per-item size prices (additive keys).
- POS bootstrap `option_overrides` and waiter menu `modifier_overrides` (additive); POS-BE-037 proposed, not in the ledger yet.
- Item editor: per-size offered switch, item price and sale price for linked library size groups (en/ar).

## 2026-11-29 — POS stage 7, built, uncommitted
- Migration 67 `pos_product_modifier_prices` + SQLite upgrade + grants.
- Bundle parses `option_overrides`; the seeder stores them; the catalogue read carries them on `Product`.
- `priceWithOptions` and `Catalog.groupsFor` charge and show the item's own size prices; unsold sizes hidden.
- Waiter link: `modifier_overrides` on products and applied in `WaiterMenu.groupsOf` (handheld unchanged); the till exports them and refuses unsold sizes.
