# Menu editor follow-ups from the CO Coffee price update — menu-editor-followups
Status: proposed · 2026-11-27 · Source: the user's request, "Product follow-ups from `ux-notes.md` (needs `/develop-feature`, owner approval first)" in `docs/support/co-coffee/2026-11-27-price-update/plan.md` · Verified against: monorepo `1977033a` (xorder-cloud and xorder-pos are the same repo; this feature touches xorder-cloud only)

Scope chosen by the owner on 2026-11-27: **core slice** = observations 1, 2, 3, 4, 7, 8 of `ux-notes.md`. Observations 5, 6, 9, 10, 11, 12 are out (section 6).

## 1. Summary
A restaurant owner editing the menu hits five avoidable problems: a refused "Add item" shows nothing, the plan's item limit is invisible, the item counts on the dashboard and the items page disagree, changing many prices means one edit form per item, and the list loses the category after each save and cannot search across categories. This feature fixes those six observations without changing how prices, sizes or options are stored.

## 2. Why
CO Coffee (café, counter service, on trial) needed 16 prices changed and 5 items added. It took 16 form round trips, five silent failed creates, and the owner could not tell the limit was the cause. Any restaurant with a plan cap and a menu of more than a few dozen items meets the same friction; cafés and cloud kitchens (large, price-sensitive menus) feel it most.

## 3. Goal and success
- A refused create or edit always says why, in the interface language.
- The owner sees "items used of limit" before reaching the cap, and that number is the one the limit uses.
- Changing N prices does not need N edit forms, and cannot overwrite descriptions, discounts, availability or featured flags.
- Editing a category's items does not require re-selecting the category after every save; a name search finds the item wherever it is.

## 4. Users, roles and permissions
Owner and staff with existing capabilities only; none added or narrowed.
| Action | Existing permission |
|---|---|
| View items list, usage | `menu.view` (`apps/xorder-cloud/apps/api/routes/api.php:404`) |
| Create / edit / import | `menu.create`, `menu.update` (`api.php:418-425`) |
Writes stay behind `subscription.writable` (`api.php:418`).

## 5. Today (verified in source unless marked)
| # | Observation | Verified state |
|---|---|---|
| 1 | Silent failed create | `MenuItemController::store` returns 422 `{"message": ...}` at the limit (`api/app/Http/Controllers/Dashboard/MenuItemController.php:88-92`). `ItemForm.vue` `save()` reads only `err.response.data.errors`, so a message-only 422 shows nothing (`web/src/pages/dashboard/ItemForm.vue:205`). Confirmed cause. Already filed as XORD-061. |
| 2 | No usage vs cap | No usage figure in `ItemsView.vue` or an items endpoint (grep of the page; **UNVERIFIED** for other pages). Cap logic: `PlanLimitService::itemLimitReached` counts `MenuItem::count() >= max` (`api/app/Services/PlanLimitService.php:21-26`). |
| 3 | Counts disagree | The limit counts every tenant item (`MenuItem::count()`, tenant scope via `BelongsToRestaurant`). `GET dashboard/items` hides items of **inactive categories** (`MenuItemController.php:35-37`), and `ItemsView.vue` also drops inactive categories from the rail (`ItemsView.vue:~117`). That plausibly explains 253 vs 149; the dashboard card's source query was **not traced: UNVERIFIED**. |
| 4 | No bulk price edit | `POST dashboard/items/import` exists (`api.php:425`); it matches by `id` (`MenuImportController.php:111`) and overwrites description, discount, availability and featured from the file (support case notes; header list `MenuImportController.php:26-31`). **Whether a blank cell clears or keeps a field: UNVERIFIED in code beyond the case notes; the implementer must read lines 100-150.** |
| 7 | Save loses category | `backToList()` pushes the route with no category (`ItemForm.vue:170`); `ItemsView` defaults to the first category (`ItemsView.vue:119-122`). |
| 8 | Search limited to category | `filtered` narrows `categoryItems` (current category) by name (`ItemsView.vue:44-60`); "All items" exists as a view. |

Existing tests: **UNVERIFIED**, not searched. The implementer lists `apps/xorder-cloud/apps/api/tests` for menu, import and plan-limit tests first.

## 6. Scope
**In:** observations 1, 2, 3, 4, 7, 8. Observation 4 is decided (2026-11-27) as a **CSV round trip that includes the option groups (sizes and flavours) of every item**: export, edit values in the file, import, and the values update. This is larger than a price-only import (see BR-6, risk in section 11).
**Out (listed so they are not lost):** 5 reusable size template; 6 shared flavour library group; 9 empty English-name warning; 10 add-ons as items vs option groups; 11 Frappe flavour prices (data question for the client, not product); 12 `/admin/addons` redirect. Also out: changing plan caps, billing, the POS, and how sizes set an item's price.

## 7. Behavior and business rules
- BR-1 A server 422 with a `message` and no field `errors` is shown to the user on the form, in the Arabic or English interface, using the server's translated text (`xorder.messages.plan_limit_items`, both languages exist: `api/lang/{ar,en}/xorder.php`).
- BR-2 Preserved: the limit check and insert stay serialized per tenant under the row lock (`MenuItemController.php:75-77`); the limit is still enforced server-side only.
- BR-3 The items page shows `used / limit` when the plan has an item cap, and nothing when it has none. "Used" is the exact number `itemLimitReached` compares, from the server, never computed by the client.
- BR-4 Items in inactive categories remain hidden from the list (existing rule) but the page states how many items exist that are not shown, so the owner can reconcile the numbers. Exact wording is a design decision.
- BR-5 The dashboard item count and the items page use one definition, or each is labelled for what it counts.
- BR-6 (decided 2026-11-27) The owner exports the menu to CSV, with each item's option groups and options included, edits values in the file (item prices, size prices, flavour prices) and imports it; matched values update. Items, groups and options are matched by stable id from the export. Today neither `MenuExportController` (`HEADERS` at line 25) nor `MenuImportController` mentions option groups (grep: no match in the importer, none in the export header), so the **file layout for groups is new and UNVERIFIED/undesigned**: one row per option, or extra columns, is an implementation-plan decision. Rules that must hold: a blank cell keeps the stored value (never clears); an id not found in the tenant is reported, never created; the existing columns (description, discount, availability, featured) keep today's import behavior unless the owner changes it; prices are validated like the existing import (`parsePrice`); an unmatched group or option is reported, not created, unless the plan decides otherwise and the owner approves.
- BR-7 (open, awaiting UX expert review) An item priced by a size group takes its price from the first size (`VariantPricingService::syncItem`), so a file that gives both an item price and size prices can contradict itself. Until the UX review decides, the described rule is only: the import never leaves an item whose price disagrees with its first size, and it reports what it did per row.
- BR-8 After saving an edit, the list opens on the category the item belongs to, with the same search and availability filter that were active when edit began.
- BR-9 A search term matches names in either language across all categories, and results show the category of each hit.

## 8. Acceptance criteria
- AC-1 Given a tenant at its item limit, when Save is pressed on a new item, then the form shows the plan-limit message, in Arabic and in English, and nothing is created. (Feature test of the 422 body; component test of the form.)
- AC-2 Given any other 422 or 500 with a message, then the form shows a generic or server message instead of staying silent. (Component test.)
- AC-3 Given a plan with cap 150 and 149 items, when the items page loads, then it shows "149 / 150"; with no cap it shows no limit. (API test for the figure; component test for display.)
- AC-4 Given 253 items of which some sit in inactive categories, then the numbers shown on the dashboard card and the items page agree or are labelled, and the page states how many items are not shown. (API test with inactive categories.)
- AC-5 Given an export that includes option groups, when one item price, one size price and one flavour price are edited in the file and imported, then exactly those values change, every other column and option is unchanged, and a summary lists updated, skipped (with reason) and errors. (Feature test comparing all stored data before and after.)
- AC-6 Given a file where an item price disagrees with its first size price, then the outcome follows the rule chosen after the UX review (BR-7) and is stated per row. **Blocked on that decision.** (Feature test.)
- AC-6b Given an export re-imported with no edits, then nothing changes (round trip is lossless, including Arabic names). (Feature test.)
- AC-7 Given a price-only update in tenant A with an id belonging to tenant B, then nothing in B changes and the row is reported as not found. (Tenant-boundary feature test.)
- AC-8 Given I edit an item in category X and save, then the list shows category X. (Component or router test.)
- AC-9 Given category X selected and a name search for an item in category Y, then the item is found and shows its category. (Component test.)
- AC-10 Arabic and RTL layout of the new usage figure and messages is correct, with digits per the app's existing numeral setting. **Needs a person to look.**

## 9. Edge cases and failure modes
- Tenant boundary: every query goes through the existing tenant scope; AC-7 proves it.
- Concurrency: two creates at 149/150 must still yield one success (existing lock; add a regression test, it is **UNVERIFIED** whether one exists).
- Price-only update at the limit: it creates nothing, so the limit check does not apply.
- Read-only (expired) subscription: updates refused as today by `subscription.writable`; export stays available.
- Retry: re-running the same price file is idempotent (same prices, same result).
- Bad input: negative, non-numeric or huge prices are rejected per row; Arabic-Indic digits in the file: **UNVERIFIED** whether `parsePrice` accepts them.
- Very large menus (253+ rows): the update runs in one request like the import; timeouts **UNVERIFIED**.
- Offline POS: not affected, tills get prices on their normal menu refresh. Whether a till refreshes after a price change is **UNVERIFIED** (open in the case plan, step 10).

## 10. Impact
- Apps: `apps/xorder-cloud/apps/api` and `apps/web` only. No POS code.
- API / contract: AC-3 and AC-4 add fields or an endpoint (additive; shape to be decided in `/implement` plan). AC-5 adds a mode or endpoint on import. No `docs/coordination` item names these; **no READY contract is changed**. Response shapes of existing `dashboard/items` must not change for existing callers (the POS bootstrap and `?resolve=full` consume it).
- Data and migrations: none expected.
- Permissions: none changed.
- Localization: new strings in both language files and the web i18n.
- Docs: `/project-documentation update menu-items`, `menu-import-export`; XORD-061 stays the home of observations 1 and 2 (this feature supersedes its unchecked boxes and must tick them only with a run test).
- Deploy: cloud only; a push to `main` auto-deploys, so `/release-check` first. Additive, no ordering with the POS.

## 11. Dependencies, known gaps, risks
- Observation 4 is now a group-aware import/export, the largest part of this feature and money-adjacent: a bad file could reprice many items and their options, or clear data. Needs a dry-run summary before applying (suggestion, to decide in the plan), AC-5 and AC-6b as guards, and owner approval of the plan. It also changes an export format other tools may read (**UNVERIFIED**; the POS does not use it per the inventory row `menu-import-export`, "no client link found").
- The count mismatch (3) may reveal a deeper difference (for example a branch-scoped item). If so, the cause is a bug and goes through `/bug-investigation`.
- Domain lens: helps cafés (counter, large menus) and cloud kitchens (many channels, frequent price changes); neutral for restaurants and food trucks (tiny menus rarely meet a cap). Assumes no venue type, tables or network. Relies on no known gap (tips, aggregators, KDS, recipes, loyalty, multi-brand).

## 12. How it will be tested
Cloud API Pest/PHPUnit feature tests for AC-1, 3, 4, 5, 6, 7 (SQLite, which cannot prove PostgreSQL locking; the row lock is checked by reading). Vue component tests for AC-2, 8, 9. AC-10 and the end-to-end price flow need a person on the dashboard in both languages. Not run yet.

## 13. Decisions and open questions
Decided:
- 2026-11-27: scope is the core slice (1, 2, 3, 4, 7, 8).
- 2026-11-27: bulk price change = CSV including option groups for every item, edited and re-imported to update values (not a price-only mode, not an inline column).
- 2026-11-27: plan limit keeps counting every item; the page shows how many items exist but are not shown (BR-4).
Open:
1. Size-priced items in the file (BR-7): the owner asked for a UI/UX expert opinion first. Not decided; do not implement AC-6 until answered.
2. File layout for groups (one row per option, or columns per group): to be proposed in the `/implement` plan and reviewed against the UX opinion.
3. Where else does the dashboard show an item count (home card, plan page)? UNVERIFIED.

Next: `/implement menu-editor-followups`. It will need approved: an additive API change (usage figure), a new export/import layout (observation 4, money-adjacent), new strings, and `/release-check` before any push of `xorder-cloud` `main`. Observation 4 should not start before the UX opinion on BR-7.
