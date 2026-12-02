# Per-item prices for library sizes — technical plan

Status: **plan, awaiting approval** · 2026-11-29 · Spec: [FEATURE.md](FEATURE.md) · Verified against: monorepo `1977033a` plus the uncommitted working tree (POS-BE-034 files owned by another session are not touched by this plan) · **Update 2026-12-02:** built (CHANGELOG 2026-11-29); cloud and dashboard half committed in `261c5d80` on `feat/floor-sections-timers`, not deployed; release blocked by XORD-076 (release order with the till, POS-BE-037 not in the ledger). The POS half is not committed.

## Key findings behind the design
| Finding | Evidence |
|---|---|
| Every reader of a size price goes through `MenuItem::orderedOptionGroups()`: both resources, `defaultVariantOption()`/`displayPricing()`, `DinerOrderPricing`, `PosPricingEngine`, `WaiterCheckService`, `WaiterMenuService`, `PosBootstrapService` | `app/Models/MenuItem.php:71-90`; `MenuItemResource.php:38`; `MenuItemPublicResource.php:39`; `DinerOrderPricing.php:94`; `PosPricingEngine.php:159-235`; `WaiterMenuService.php:54`; `PosBootstrapService.php:221` |
| Eager-loaded shared options are the **same model instances across items** (nested `HasMany` match shares models), and auto-applied groups are one shared collection, so an override must clone, never mutate | Laravel relation matching; `WaiterMenuService.php:23-26` |
| Library save wipes and recreates options; the Extras editor sends no option ids | `OptionGroupController.php:170-188`; `apps/xorder-cloud/apps/web/src/pages/dashboard/ExtrasView.vue:110-117` |
| POS bootstrap and waiter menu deduplicate groups by id, so one price per option per payload | `PosBootstrapService.php:224`; `WaiterMenuService.php:55` |
| Cloud-till orders are re-priced by the server (`price_source: server`); a till total that differs is accepted and flagged as a mismatch, not refused | `PosOrderService.php:132-160`; `PosPricingEngine.php:95-111` |
| `WaiterCheckService.php` is modified by the POS-BE-034 session; this plan must not edit it | `git status` |

## Design
1. **Table `menu_item_option_prices`** (additive): `id`, `restaurant_id` FK cascade, `menu_item_id` FK cascade, `option_id` FK cascade, `price decimal(10,2) null`, `discounted_price decimal(10,2) null`, `is_offered bool default true`, timestamps, unique `(menu_item_id, option_id)`, index `option_id`. A row exists only when the owner changed something for that item. Model `MenuItemOptionPrice` with `RestaurantScope` like its neighbours; relation `MenuItem::optionPrices()`.
2. **One central override** in `MenuItem::orderedOptionGroups()`: for each **shared variant** group (pivot or auto-applied) with rows for this item, return a cloned group whose `options` are cloned options with the item's `price`/`discounted_price` (BR-1, BR-2: when the item sets a price, its sale price comes from the item row too, null meaning no sale) and without the not-offered ones (BR-3). Inline groups and add-on groups are untouched. Relation loaded via `loadMissing('optionPrices')` inside the method, so callers that do not eager-load (including `WaiterCheckService`) still get correct prices; list endpoints eager-load it to avoid N+1. A second method `libraryOptionGroups()` (the current behavior) is kept for the bootstrap/waiter normalized group index and the dashboard editor.
3. **Stable library option ids**: `OptionGroupController::syncOptions` updates options whose `id` is sent and belongs to the group, creates the rest, deletes the missing ones (FK cascade removes their per-item rows, BR-7). Requests accept `options.*.id` (`nullable|integer`). `ExtrasView.vue` sends `id`. A client that sends no ids behaves as today (all recreated) — documented, not refused.
4. **Dashboard item API** (`GET/POST/PUT api/dashboard/items[/{id}]`): request accepts, on a `ref: shared` entry, additive `option_prices: [{option_id, price|null, discounted_price|null, is_offered}]`; validated that each `option_id` is an option of that very group, which must be a variant group in the item's restaurant (AC-7) and at least one size stays offered (BR-9). `syncOptionGroups` replaces the item's rows for that group; detaching a group deletes its rows. Response (as built): shared size groups list all library options; `price`/`discounted_price`/`is_available` are the item's effective values (identical to today for items without rows), plus additive `library_price`, `library_discounted_price`, `library_is_available`, `item_price`, `item_discounted_price`, `is_offered`. Item `price`/`discounted_price` remain the effective default-size pair (VariantPricingService, BR-5).
5. **Public menu, diner pricing, cloud-POS pricing, waiter check pricing**: no code change beyond eager loading — they read the central override.
6. **POS bootstrap (contract POS-BE-037, PROPOSED)**: groups stay library-priced in `catalog.option_groups.data`; each item row gains additive `option_overrides: [{option_id, price_delta_minor, is_offered}]` (empty array when none). Item `price_minor`/`discounted_price_minor` already reflect the item's default size.
7. **Waiter menu**: same additive per-product `modifier_overrides: [{id, delta_minor, available}]`. Pricing stays server-side (`WaiterCheckService`), so an old waiter app only shows a wrong delta; it never charges it.
8. **Item editor (`ItemForm.vue`)**: a linked library **size** group shows one row per library size: offered switch, price, sale price, placeholders showing the library price ("empty = library price"); ar/en strings in `apps/web` i18n. Add-on library groups stay read-only.

## Stages
| # | Repo / paths | Change | Tests | Rollback |
|---|---|---|---|---|
| 1 | api: migration, `Models/MenuItemOptionPrice.php`, `MenuItem.php` | table, model, relation, central override + `libraryOptionGroups()` | new `tests/Feature/LibrarySizeItemPricesTest.php`: override, fallback, not-offered, auto group, no cross-item bleed | drop the new table (its `down()`), revert model |
| 2 | api: `OptionGroupController.php`, `Store/UpdateOptionGroupRequest.php`; web: `ExtrasView.vue` | stable option ids | same test: rename keeps per-item price (AC-4), new size falls back (AC-5), removed size drops rows; existing `GlobalExtrasTest` green | revert controller |
| 3 | api: `MenuItemController.php`, `Store/UpdateMenuItemRequest.php`, `MenuItemResource.php`, `VariantPricingService.php` | save/read `option_prices`; validation incl. tenant + group ownership; stored price columns | AC-1, AC-3, AC-6, AC-7; `VariantPricingTest`, `CategoryAndItemTest`, `ArabicDigitsInputTest` green | revert files; rows unused |
| 4 | api: `PosBootstrapService.php`, `WaiterMenuService.php` | additive `option_overrides` / `modifier_overrides` | AC-1 (POS catalog + waiter), AC-2 via `PosPricingEngine` + `DinerOrderPricing`; AC-9 old shape keys unchanged; `Pos/PosFoundationsTest` green | revert; additive keys vanish |
| 5 | web: `ItemForm.vue`, i18n | editor rows (AC-8) | `pnpm build`; a person looks in ar + en | revert |
| 6 | docs: this folder (API, DATABASE, TEST_PLAN, TEST_REPORT, CHANGELOG), `BACKEND_TO_POS.md` in both repos (POS-BE-037 PROPOSED) | contract entry, inventory rows | `bash scripts/harness/verify.sh` | revert docs |
| 7 (not in this session) | xorder-pos: `bootstrap_bundle.dart`, `bootstrap_seeder.dart`, `domain/models/catalog.dart`, local catalog schema, waiter app | read and apply overrides | flutter tests | — |

Verification: `cd apps/xorder-cloud/apps/api && APP_KEY=… JWT_SECRET=… php artisan test --filter '…'`, then the full API suite; `cd apps/xorder-cloud && pnpm --filter @xorder/web build`. No JS test framework exists. PostgreSQL locking is reviewed by reading only (new table, no backfill, no lock on existing tables).

## Rollout order
1. Cloud deploy (stages 1-6). Safe for existing data: no rows exist, so every price is unchanged.
2. Until the POS release (stage 7), restaurants using cloud tills should not set per-item size prices: the till would display the library price while the server records the item's price, and the order is flagged as a total mismatch. The editor shows a one-line warning when the restaurant has active POS terminals (UNVERIFIED query; confirm during stage 5).
3. POS release reading `option_overrides`; POS-BE-037 flips to READY after the cloud deploy.

## Domain lens
Helps cafés (one S/M/L group across many drinks) and restaurants/cloud kitchens with portion sizes; food trucks unaffected. No table, address or network assumption. No dependency on known gaps.

## Approvals needed
- The migration (new table, written and run only on the SQLite test database).
- Changing library save to keep option ids.
- New contract item POS-BE-037 (additive) and the rollout above, including deferring the POS stage 7 to its own session.
- Nothing is committed or pushed; `main` deploys to production.

## Open questions (assumptions used if unanswered)
- Q1 sizes only, not add-ons (assumed).
- Q2 empty price = library price (assumed).
- Q3 category-wide / all-items size groups: the central override covers them in pricing, but the item editor only edits groups attached to the item (assumed; auto groups not editable per item now).
- Q4 if a library group stops being a size group, per-item rows are ignored (kept, inactive) (assumed).

## Stage 7 — POS (built 2026-11-29, same session, uncommitted)
| Area | Change |
|---|---|
| Schema | Migration 67 `pos_product_modifier_prices` (`product_id`, `modifier_id`, `price_delta_minor` = charged figure, `is_offered`; PK both ids; cascades from product and modifier) in `apps/xorder-pos/packages/shared_module/lib/data/postgres/migrations.dart`; SQLite twin in `lib/data/sqlite/sqlite_migrator.dart` `sqliteUpgrades[67]`; grants in `lib/data/postgres/local_bootstrap.dart` (till SELECT, cloud-seeding write, offline REVOKE, admin SELECT/INSERT/DELETE). |
| Bundle | `BootstrapProduct.optionOverrides` / `BootstrapOptionOverride` (`apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/bootstrap_bundle.dart`); absent/malformed → none. |
| Seed | `BootstrapSeeder._seedCatalog` inserts the rows after the product's group links; skips sizes the bundle did not carry; no DELETE (cascade from the catalog wipe). |
| Read | `PostgresCatalogRepository.load` puts `sizePrices` / `sizesNotOffered` on `Product`, and does not re-derive the item's price from the LIBRARY default size when the item prices that group itself. |
| Pricing | `priceWithOptions` (the one pricing rule, `domain/models/catalog.dart`) uses `product.sizePrices[size.id]` first, so every caller — sale sheet, ticket line, parked tickets, cloud-table drafts in `platform_parked_store.dart` (not edited) — charges the item's price. `Catalog.groupsFor` returns per-item copies of size groups (item prices, unsold sizes removed). |
| Waiter link | `WaiterProduct.modifierOverrides` (`modifier_overrides`, platform shape) and `WaiterMenu.groupsOf` applying it (`apps/xorder-pos/packages/xorder_waiter_link/lib/src/wire.dart`), so the handheld app needs no edit; the till exports them (`TillWaiterBackend._sizeOverrides`) and validates adds against `groupsFor` (an unsold size → `unknown_option`). |
