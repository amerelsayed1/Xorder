# item-save-renumbers-sizes — Saving a menu item gives its typed-in sizes and add-ons new ids, so tills and open guest carts are refused
Status: fixed as XORD-196, uncommitted, not deployed · 2026-12-30 · Confidence: confirmed · Verified against: monorepo `d623f585` (before the fix)

## 1. Symptom
The owner reported a problem on the dashboard after "open it from side menu and click on update", then chose the Items page. **That exact symptom was not reproduced** (section 5). This defect was found while trying.

## 2. Reproduction
Local server, restaurant elmenzlawy. Item 14 (Grilled kofta) opened from Items and saved with nothing changed: `PUT /api/dashboard/items/14` 200. Its size ids went from 8, 9, 10 to 32, 33, 34; nothing else changed. Item 27 (no sizes) and item 37 (library size group) saved with no change at all.

Throwaway API test, SQLite in memory, not kept:

```
sale before save: 201
item save: 200
old size ids: 1,2; new: [[3,"Quarter",true],[4,"Half",true]]
same sale after save: 422 VALIDATION_FAILED "Option 1 does not apply to this item."
```
"Half" was sold out before the save and on sale after it.

## 3. Root cause
- `MenuItemController::syncOptionGroups()` deletes every inline group of the item and creates them again on each save.
- `ItemForm.vue` does not keep the group and option ids or `is_available` when it loads, so it cannot send them back; the server then defaults `is_available` to true.
- `PosPricingEngine` refuses an option id that is not on the item. `DinerOrderPricing` refuses it too (`menu_option_unavailable`; read, not run).
- The library's `OptionGroupController::syncOptions()` already updates options in place by id. The item form never got the same treatment. The code dates from `c6b87c28` (2026-07-30).

## 4. Effect
- A till holding the old menu can sell the item, but the cloud refuses that sale. An idle till may wait up to 4 hours before its next pass (`SyncSchedule.idle`). A sale made offline before the save keeps the old ids, so a later menu refresh does not cure it.
- A guest with the item already in the cart is refused at checkout.
- A sold-out inline size goes back on sale. The dashboard has no control for that flag on inline sizes, so this needs an API client to have set it.
- Venues: worst for food trucks and any till that works offline. Items without inline groups are not affected.

## 5. Not explained
The local web log (since the container started, about 23 hours) holds no item save by the owner; the only ones are the three made here. At 01:43 local, minutes before the report, the owner was on Settings → Taxes, then Payment methods, and sent no change. Payment methods was opened here and its edit panel works; saving there was not tried. The same minute shows 404s for three old script files that the current build does not mention; the pages still loaded.

## 6. Fix (2026-12-30, uncommitted)
- **Server:** `PUT /api/dashboard/items/{item}` takes two optional fields, `option_groups.*.id` and `option_groups.*.options.*.id`. A group or option with an id of this item's is updated in place; one without a known id is created; one left out is deleted. An option keeps its availability when none is sent. An id of another item, the library or another restaurant is treated as a new entry and touches nothing there.
- **Shared code:** the library's id-keeping code moved unchanged to `Http/Controllers/Concerns/SyncsOptions.php`, used by both controllers.
- **Form:** `ItemForm.vue` keeps the ids and sends them back. The read-only price now skips a sold-out first size, as the server does.
- No migration, no response change, no till change. Any order works: an old dashboard tab sends no ids and gets the old behaviour; a new form on an old server has its ids ignored.

Tests: API 1,866 passed (SQLite, run in four parts), `vitest` 369 passed, `vite build` completed. New: `ItemSaveKeepsOptionIdsTest` (6), one in `DinerOrderPricingTest`, `itemFormOptionIds.test.js` (3).

Not covered: PostgreSQL; a running server (the local one is an older image without this fix). Sales already refused stay refused. An inline size that is sold out now stays so after a save, and the dashboard has no switch for it: delete and re-add the size to sell it again.

## 7. Side effect of this investigation
Item 14's sizes on the local server have new ids. A local till sale of it can be refused until that till refreshes its menu.
