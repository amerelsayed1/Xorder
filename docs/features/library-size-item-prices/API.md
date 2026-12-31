# API — library-size-item-prices

As built 2026-11-29 (uncommitted, not deployed). All changes are **additive**; no existing key changed meaning except where noted under "Effective values".

## Dashboard: `POST /api/dashboard/items`, `PUT /api/dashboard/items/{item}` (`menu.create` / `menu.update`)
Request, on an `option_groups[]` entry with `ref: "shared"` whose library group is a size group:
```json
{ "ref": "shared", "option_group_id": 12,
  "option_prices": [
    { "option_id": 40, "price": 30, "discounted_price": 28, "is_offered": true },
    { "option_id": 41, "price": null, "is_offered": false } ] }
```
- `price` null = library price; `discounted_price` needs `price` and must be lower (422 `…option_prices.{i}.discounted_price`).
- `option_id` must be a size of that very group (422 `…option_prices.{i}.option_id`); the group must be a library **size** group of this restaurant (422 `…option_prices`); at least one size stays offered (422 `…option_prices`). Arabic digits accepted.
- Key present: the item's rows for that group are replaced. Key absent: rows kept (old clients). Group detached: rows deleted.
- Source: `StoreMenuItemRequest.php`, `UpdateMenuItemRequest.php`, `Requests/Concerns/ItemOptionPriceValidation.php`, `MenuItemController::syncOptionPrices`.

Response (`MenuItemResource`), options of a shared size group gain `library_price`, `library_discounted_price`, `library_is_available`, `item_price`, `item_discounted_price`, `is_offered`.
**Effective values:** on those options `price`/`discounted_price`/`is_available` are now what this item sells the size at (item price when set; `is_available` false when not offered). Before this change they were always the library values. Identical for every item without per-item rows.

## Library: `PUT /api/dashboard/option-groups/{group}`
`options[].id` (optional) keeps an existing option in place; ids not of this group are ignored; missing options are deleted. An option kept in place keeps its `is_available` when the request omits it (previously reset to true on every save). Clients that send no ids get the old recreate behaviour.

## Public menu, diner orders, cloud-POS pricing, waiter rounds
No shape change. Prices and the size list per item are the effective ones (`MenuItem::orderedOptionGroups()`).

## POS-BE-037 (proposal, PROPOSED) — bootstrap §023 `catalog.items.data[]`
Additive per item: `option_overrides: [{ "option_id": int, "price_delta_minor": int, "is_offered": bool }]`, `[]` when none. `catalog.option_groups.data` stays library-priced and deduplicated. For the listed option on this item only, `price_delta_minor` (the size's replacement price, sale price when set) replaces the group's; `is_offered: false` = not sold on this item. `price_minor`/`discounted_price_minor` already reflect the item's default size. Source: `PosBootstrapService::optionOverrides`.
**Not yet in the ledger:** `BACKEND_TO_POS.md` lives under `apps/*/docs/coordination/` (outside the workspace docs folder this skill may write, and the POS copy is mid-edit by another session). The owner of the cloud ledger must add the POS-BE-037 row and section. POS must not integrate until READY (after cloud deploy).

## Waiter menu (`WaiterMenuService::menu`)
Additive per product: `modifier_overrides: [{ "id": int, "delta_minor": int, "available": bool }]`, listing every size of an item-priced shared size group, delta against the product's own `price_minor`. `groups[]` stays library-priced. Rounds are priced by the server, so an app that ignores the key shows a stale delta but is never charged it.

**POS side built ahead of READY (2026-11-29):** the till and the waiter link read `option_overrides` / `modifier_overrides` (see TECHNICAL stage 7). Both treat a missing key as none, so a POS build with this code is harmless against today's platform. The rule still holds for releases: do not ship a POS release that depends on it until the cloud half is deployed and POS-BE-037 is marked READY in the ledger.
