# Changelog — library-size-item-prices

## 2026-12-15 — XORD-076: a till that predates the feature is accepted at what it charged (uncommitted, not deployed)
- Decision (by reading the code; **needs the owner's confirmation before `261c5d80` merges**): on `POST /api/pos/orders` only, a line is priced at the LIBRARY price when the item has per-item size prices and the till's `unit_price_minor` equals the platform's own library figure for those options (add-ons included; the library default size when none is sent). Marked `price_source: library_price`. Any other figure is priced and refused as before. Waiter and table pricing are unchanged.
- Why not the alternatives: `price_override` needs `pos.price_override`, which a cashier usually lacks, so the sale would still be refused; pricing by the default size would record a size the diner did not get. The money was taken at the library price; the record must say so.
- Code: `PosPricingEngine::resolvedUnitPrice` (opt-in `honourLibraryPrices`), `PosOrderService` (sale and free-bill value). Ledger: §006 amendment 2026-12-15 in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md`.
- Tests: `tests/Feature/Pos/OldTillLibrarySizePriceTest.php` (8, incl. an add-on at quantity 2): the first 7 were run before the change and 4 failed (3 × 422, 1 underpaid); all 8 pass after; full cloud suite 1540 passed serially (SQLite). Old-till behaviour inferred from the till's source (`ticket.dart` `menuUnitPrice`, `outbox_drain.dart` `lineJson`), not run against a real old till. A line with a modifier free allowance (`includedAllowance`) does not match and keeps today's behaviour.
- Stale: `TECHNICAL.md` rollout step 2 ("should not set per-item size prices until the POS release") predates this; POS-BE-037 is still in neither ledger.
- Residual: an owner loses the difference on a dearer size sold by an old till (the till charged less); the line is marked so it can be found. Cloud table ops from an old till are priced by the server (no client price), unchanged.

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
