# Per-item prices for library sizes — library-size-item-prices

Status: **proposed** · 2026-11-29 · Source: the owner's request, "For size, if I added it in library have option to select the size and add the price for this." · Verified against: xorder-cloud `1977033a` (working tree has unrelated uncommitted POS-BE-034 files), xorder-pos `1977033a` · **Update 2026-12-02:** built (CHANGELOG 2026-11-29); cloud and dashboard half committed in `261c5d80` on `feat/floor-sections-timers`, not deployed; release blocked by XORD-076 (release order with the till, POS-BE-037 not in the ledger). The POS half is not committed.

## 1. Summary
A restaurant defines a size group once in the shared extras library (for example Small / Medium / Large). Today attaching it to an item forces the library's one price per size onto every item. This feature lets the owner, in the item editor, choose which of the library's sizes this item is sold in and type this item's own price (and optional sale price) for each, while the group stays linked to the library so renames and new sizes still flow through.

## 2. Why
One "Size" group fits a latte, a juice and a pizza, but they never cost the same. Today the owner must either build a separate library group per price set or type an inline size group on every item, which loses the shared names and makes renames a per-item chore. Hurts cafés (many drinks in S/M/L) and restaurants and cloud kitchens with portion sizes; food trucks with tiny menus are barely affected.

## 3. Goal and success
- An owner attaches the library "Size" group to two items and gives each different prices; the diner menu, the waiter app, the cloud POS and the order totals all charge each item's own prices.
- Renaming a size in the library changes its name on every item without touching their prices.

## 4. Users, roles and permissions
Whoever can edit items today: create needs `menu.create` (`apps/xorder-cloud/apps/api/app/Http/Requests/Dashboard/StoreMenuItemRequest.php:17`), edit `menu.update` (`UpdateMenuItemRequest.php:19`), gated in the UI by `useCaps('menu')` (`apps/xorder-cloud/apps/web/src/pages/dashboard/ItemsView.vue:21`). No new permission. Diners, waiters and cashiers only see the resulting prices.

## 5. Today (verified)
| What | Where |
|---|---|
| Library groups are `option_groups` rows with `is_global = true`, `menu_item_id` null | `database/migrations/2026_07_30_000200_add_global_support_to_option_groups_table.php` |
| Item ↔ library link is `menu_item_option_group` with only `restaurant_id, menu_item_id, option_group_id, sort_order` | `database/migrations/2026_07_30_000300_create_menu_item_option_group_table.php`; `app/Models/MenuItem.php:56-62` |
| One price per size: `options.price`, `options.discounted_price` | `database/migrations/2026_06_29_000500_create_options_table.php`, `…2026_08_15_000100_add_discounted_price_to_options_table.php` |
| A size (variant) option replaces the item price; the first available size is the default and sets the advertised price | `app/Models/MenuItem.php:132-154` (`defaultVariantOption`, `displayPricing`) |
| Stored item price columns follow the default size | `app/Services/VariantPricingService.php` (`syncItem`, `syncGroupItems`) |
| **Editing a library group deletes and recreates all its options (new ids every save)** | `app/Http/Controllers/Dashboard/OptionGroupController.php:170-188` |
| Item editor shows a library group read-only; only `option_group_id` is sent | `apps/xorder-cloud/apps/web/src/pages/dashboard/ItemForm.vue:103-118, 306-321`; `app/Http/Controllers/Dashboard/MenuItemController.php:150-218` |

Every place that reads a size's price (all must use the per-item price):

| Reader | Where |
|---|---|
| Dashboard item resource | `app/Http/Resources/MenuItemResource.php:50` |
| Public diner menu | `app/Http/Resources/Public/MenuItemPublicResource.php:56`; `app/Services/PublicMenuService.php:58,79` |
| Diner order pricing (server-authoritative) | `app/Services/DinerOrderPricing.php:113` |
| Cloud POS pricing engine (tables, POS-BE-034) | `app/Services/PosPricingEngine.php:221` |
| Waiter app menu | `app/Services/WaiterMenuService.php:69` (groups deduplicated by id, line 38) |
| **POS bootstrap catalog** (frozen normalized shape, groups deduplicated by id, one `price_delta_minor` per option) | `app/Services/PosBootstrapService.php:224-245`; contract `docs/coordination/BACKEND_TO_POS.md:177-179` (§023) |
| POS client reading that shape | `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/bootstrap_bundle.dart`, `bootstrap_seeder.dart`; `packages/shared_module/lib/domain/models/catalog.dart` |
| Order sync from tills (accepts client unit price) | `app/Services/PosOrderService.php:271-279, 595-596` |

Missing: no per-item price, no per-item "sold in" subset, no stable option ids for library groups. Existing tests on this path: `tests/Feature/GlobalExtrasTest.php`, `VariantPricingTest.php`, `DinerOrderPricingTest.php`, `Pos/PosFoundationsTest.php`. Inventory rows `menu-items` and `menu-option-groups` are `pending`/UNVERIFIED (`docs/FEATURE_INVENTORY.md:50-51`).

## 6. Scope
**In:** library **size** (variant) groups attached per item; per-item price and sale price per size; per-item "not sold in this size"; every reader in section 5; item editor UI; POS bootstrap additive field and the POS client using it.
**Out:** per-item prices for add-on (non-size) library groups; library groups that auto-apply by category or to all items (`apply_scope` ≠ `items`, they have no per-item row; see open question Q3); combos; the offline till's own locally authored catalog.

## 7. Behavior and business rules
- **BR-1** For an item with a linked library size group, each size's price is the item's own price when one is set, otherwise the library price (so existing items are unchanged).
- **BR-2** The sale price follows the same rule, and both figures always come from one source (a per-item price never pairs with the library's sale price), as `displayPricing()` requires today.
- **BR-3** A size the owner marks "not sold" for this item is hidden from this item everywhere and refused if ordered, like an unavailable option.
- **BR-4** Names, order and availability of sizes still come from the library; library availability off hides the size for every item regardless of per-item settings.
- **BR-5** The default size (first available, offered size) and the stored item price columns follow the per-item prices (`VariantPricingService`).
- **BR-6** A new size added to the library appears on linked items at the library price until the owner sets one (BR-1).
- **BR-7** Removing a size from the library removes its per-item prices.
- **BR-8** The backend computes every charged price; clients never send a size price.
- **BR-9** At least one size must remain offered per linked size group (a size group is always required, `MenuItemController.php:186-190`).

## 8. Acceptance criteria
- **AC-1** Given library "Size" (S 20, M 25) attached to items A and B, when the owner sets A: S 30, M 35, then A's dashboard, public menu, waiter menu and POS catalog show 30/35 and B still shows 20/25. *Feature test.*
- **AC-2** Given AC-1, a diner order, a waiter round and a cloud-POS table round for A in M are each priced 35. *Feature tests on DinerOrderPricing, WaiterCheckService, PosPricingEngine.*
- **AC-3** Given A has M marked not sold, M is absent for A in all menus and ordering A with M returns 422. *Feature test.*
- **AC-4** Given AC-1, renaming S in the library to "Small" keeps A's S price 30. *Feature test (requires stable option ids).*
- **AC-5** Given AC-1, adding size L 40 to the library shows L at 40 on A and B. *Feature test.*
- **AC-6** Given A with a per-item sale price on S, the item's stored `price`/`discounted_price` equal S's per-item pair. *Feature test (VariantPricingService).*
- **AC-7** An item of restaurant X cannot carry a per-item price for an option of restaurant Y's group (422/404). *Feature test.*
- **AC-8** The item editor lists the library sizes with price and sale inputs and an offered switch, pre-filled from the library, in Arabic RTL and English. *Web build + a person looks.*
- **AC-9** A POS build without override support still loads the bootstrap (additive field ignored). *Contract test / POS test.*

## 9. Edge cases and failure modes
- **Library edit wipes options today** (section 5): per-item prices keyed by option id would be lost on every library save. Stable ids are a prerequisite (decision D-2).
- Library group switched from size to add-on: per-item prices stop applying (UNVERIFIED desired behavior, Q4).
- Group detached from the item: its per-item prices are deleted.
- Tenant boundary: per-item rows carry `restaurant_id`; option must belong to a group linked to that item.
- Arabic digits in price inputs: reuse the existing numeric normalization (`StoreMenuItemRequest::numericInputKeys`, `tests/Feature/ArabicDigitsInputTest.php`).
- Offline/old tills: until the POS uses the new field, a till pricing locally shows and charges the library price, and order sync accepts the till's unit price (`PosOrderService.php:595-596`), so cloud and till can disagree. Deploy order in section 10 avoids this.
- Large menus: per-item rows load with the item (eager load alongside `sharedOptionGroups.options`), no N+1.
- Plan and licence limits: none known.

## 10. Impact
| Area | Change |
|---|---|
| Database | New additive table, e.g. `menu_item_option_prices` (`restaurant_id`, `menu_item_id`, `option_id`, `price` nullable, `discounted_price` nullable, `is_offered` bool, unique `(menu_item_id, option_id)`), cascade on item and option delete. **Needs approval.** PostgreSQL behavior reviewed by reading only (tests run on SQLite). |
| Library sync | `OptionGroupController::syncOptions` changes from wipe-and-recreate to update-by-id (options sent with `id` are updated, missing ones deleted, new ones created). Web Extras editor must send option ids. |
| API | `GET/PUT api/dashboard/items/{item}`: shared group entries gain additive per-option fields (e.g. `item_price`, `item_discounted_price`, `is_offered`) in request and response. Public, waiter and dashboard resources return the effective price in the existing `price` field (shape unchanged). |
| POS contract | Bootstrap §023 catalog item rows gain an additive `option_overrides[]` (`option_id`, `price_delta_minor`, `is_offered`), because groups are deduplicated across items. New `POS-BE-0nn` item, PROPOSED → READY; the owner of `BACKEND_TO_POS.md` (cloud side) writes it. POS client must apply it in local pricing. |
| Waiter app | `WaiterMenuService` deduplicates groups too: needs the same per-item override, or per-item group output (UNVERIFIED which the waiter app tolerates). |
| Menu SPA (`apps/menu`) | None expected if the public resource returns effective prices inline. |
| Localization | New ar/en strings in `apps/web` i18n. |
| Docs | This folder, `menu-items` and `menu-option-groups` inventory rows, contract ledger in both repos. |
| Deploy order | 1) cloud (table, stable ids, effective pricing, additive bootstrap field) with the editor UI hidden or warning when the restaurant has cloud tills; 2) POS release that applies `option_overrides`; 3) enable the editor for everyone. |

## 11. Dependencies, known gaps, risks
- **Risk (high):** stable option ids change library save behavior; any code relying on fresh ids must be checked.
- **Risk:** mismatch between till and cloud prices while old POS builds run (section 9).
- **Risk:** order history references options by id; stable ids are an improvement, not a regression (UNVERIFIED).
- No dependency on tips, loyalty, recipes, aggregators or multi-brand.

## 12. How it will be tested
Cloud feature tests for AC-1…AC-7 and AC-9 (bootstrap shape), extended `GlobalExtrasTest`, `VariantPricingTest`, `DinerOrderPricingTest`, `Pos/PosFoundationsTest`; POS unit tests for bootstrap parsing and local pricing with overrides; `apps/web` build; a person checks the editor in Arabic and English (AC-8).

## 13. Decisions and open questions
**Decided**
- D-1 (2026-11-29, owner): per-item price override that keeps the live library link, chosen over "copy the library sizes into the item".
- D-2 (2026-11-29, proposed by spec, needs owner OK with the plan): library option ids become stable on edit; without it the feature cannot keep prices.

**Open**
- Q1 Does the owner want per-item prices for add-on extras too, or only sizes? (Spec assumes sizes only.)
- Q2 Should the editor block a size price lower than zero only, or also require every offered size to have a price? (Spec: empty = library price.)
- Q3 Category-wide / all-items size groups: should they also accept per-item prices? (Out of scope now.)
- Q4 If a library group stops being a size group, keep or drop per-item prices?
- Suggestion: show "custom price" badges on the items list for items that override library sizes.

Next: `/implement library-size-item-prices`. Needs approval for: the migration, the `syncOptions` behavior change, the new POS contract item and its rollout order, and anything reaching `xorder-cloud` `main`.
