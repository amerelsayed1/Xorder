# B: Super Admin and restaurant dashboard pages

Date: 2026-12-29. Nothing committed. Page list: `ROUTES.md`.

## What changed

1. **Headers**: list pages use the shared `page-head`. Branches, Dining areas and Units use the same header as the other settings pages.
2. **Orders** (layout only; polling and status logic untouched): fixed column widths, so a long branch or customer name no longer pushes total, status or buttons out of view. Cards when the table has less than 940px. Codes and dates isolated.
3. **POS orders**: the 1000px minimum width is gone. Compact rows on tablets, cards on phones, "View" always there.
4. **Tables that fold into cards**: new `components/stackTable.css`, used by stock, purchasing, users, plans, tills and licence details when the table has 760px or less.
5. **Items**: on tablets the category sits under the name, so edit and delete stay on screen. The star stays on tablets; on phones it is only in the item editor, as before.
6. **Opening hours**: on phones both times are visible. Before, one was off-screen.
7. **Restaurants list (H-02)**: a failed load shows an error with "try again", not "No restaurants yet". Tab counts stay hidden until they load.
8. **Mixed text (H-06)**: codes, phones, emails and dates isolated. Long English names in Arabic pages are cut at their end, not at their first word.
9. **Dates** in Leads and admin Insights follow the page language, not the browser language.
10. **Words**: the audit log filters said "clients" for both restaurants and users. Now Restaurant / User, المطعم / المستخدم. The till and cashier words were already corrected by someone else.
11. **Sizes**: most 38, 40 and 46px page buttons are now 44px.
12. **QR print page**: the bar with Print stays whole on phones. **Insights chart**: long item names are shortened, full name in the tooltip.
13. **Amounts in Arabic** (owner decision, "385.00 ج.م"): plan prices now follow it (they showed the plan's own symbol). They also show two decimals in both languages, like other amounts ("749.00", was "749"). The drawer difference on the Shift page sat in a left-to-right block and is fixed. Display only.

## Coordinator's six points

| Point | State |
|---|---|
| 1 Licence details `<bdi>` | changed but not verified: there is no licence in the test data |
| 2 Categories search icon at the start | verified, 640 English |
| 3 Super Admin settings buttons 44px | verified, Highlights 640 English; the 9 settings pages measured at 390 English |
| 4 Shared header, filter and table classes | header verified on many pages. Filter row now on Tables too, measured only. Table class not seen with rows on stock and purchasing |
| 5 `-24px` save-bar margins removed | verified on Taxes, Terminals and Extras. Categories uses the same rule, sheet not opened |
| 6 Taxes and Terminals sheets | verified: bar reaches both edges, no sideways scroll, controls 44px (Taxes 390 both languages; Terminals 390 Arabic, 640 English) |

## Commands and results

- `npx --no-install vitest run apps/web`, from `apps/xorder-cloud`: **13 files, 142 tests passed**. Run again after the last edit.
- The same tests started from `apps/web` fail (2 files, `localStorage is not defined`), because the test setup is in the cloud root. Not a code fault.
- `git diff --check` on my files and the text file: no output.
- **Not run**: production build, lint, API tests.

## What was checked in the browser

Light theme only. Roles: `qa-owner` and Super Admin. The Super Admin tab was already signed in (shared browser session).

**Measured by script** (page width, direction, redirects, side-scrolling areas, control height; not looked at one by one):

| Pages | 390 | 768 | 1440 |
|---|---|---|---|
| Restaurant dashboard, 43 pages | Arabic; English for 40 | Arabic for 29; English for 40 | English; Arabic for all 43 |
| Super Admin, 16 pages | Arabic | English | Arabic |
| Super Admin settings, 9 pages | English and Arabic | not run | Arabic for 3 |

Result: no page scrolls sideways. Some runs came before the last edits; the last runs were 390 Arabic, 768 Arabic, 1440 English (restaurant) and all Super Admin rows except settings 390 Arabic.

**Seen in screenshots:**
- Orders: 390 Arabic, 640 / 1280 / 1440 English, 1440 Arabic
- POS orders: 390 and 1440 Arabic, 640 English
- Items: 390 English, 768 both, 1440 English
- Customers, Tables: 390 Arabic. Users (team), Categories: 640 English
- Branches: 390 Arabic, 640 English. Branch form (hours part): 390 Arabic
- Insights: 390 Arabic, 640 English. Product report: 390 Arabic. Shift: 390 English. QR print: 390 Arabic
- Super Admin: Leads 390 and 1440 Arabic; Users 390 Arabic, 640 English; Plans 640 English; Audit log 390 Arabic, 620 English; Restaurants 390 Arabic with real rows, 768 English with sample rows; error state 390 Arabic (failure simulated in the browser)

**Amounts in Arabic**: a script measured where the number and ج.م sit. 0 wrong and no "EGP" on any page opened.
- 1440, amounts found: Home 9, Orders 21 (24 with the details sheet open), POS orders 5 (26 with a sale open), Shift 16, Customer details 10, Items 23, new purchase order 3, new supplier payment 1, Plans 2. At 390: Orders, POS orders, Shift, Customer details, Items, Plans.
- No amount on the page to check: customer list, Insights, stock, suppliers, new supplier invoice, taxes, Super Admin restaurant details and Insights.
- Not seen: purchasing and stock rows (no data; they use the same shared function), and a drawer with too much cash (the "+" sign).

**H-05 (Orders)**: verified. 1440 and 1280 in both languages, 768 and 390 in English: 20 rows each, 0 buttons or totals outside the table, 0 overlaps. Item names were allowed a second line after that count; 1280 English was looked at again and is right.

## Defects still open

| Priority | Route, role | Size, language | Expected | Actual | Owner |
|---|---|---|---|---|---|
| P3 | `/admin/reports/areas`, owner | all | fits or folds | table is about 1,700px wide and slides sideways; first column stays in place | B, later |
| P3 | `/admin/reports/products`, `/admin/reports/areas`, owner | all | amounts with a currency | sales shown as a bare number, e.g. 4,370.5 | **fixed in round 2** |
| P3 | `/admin/settings/qr-codes`, owner | all | 44px | small buttons 36px | B, later |
| P3 | `/admin/items/create`, owner | all | 44px | size-library select 41px (kept compact for XORD-041) | B, later |
| P3 | sheets, owner | all | one button order | Extras: Cancel then Save. Settings: Save then Cancel | owner decision |

Fixed by the coordinator during this work: `GET /api/admin/restaurants` answered 500 (`features` not loaded in the list query). Strict mode is off in production, so there it would be slow, not broken. The list loads now.

## Not reached

- Dark theme; roles `qa-manager`, `qa-staff`; the `qa-empty` and `qa-expired` restaurants
- Purchasing, stock and licence tables **with rows** (no test data)
- Edit forms other than restaurant edit, purchasing detail pages, dining-area and menu-popup dialogs, bulk bars, the Lead dialog
- Licences list as cards at 768: measured, no side-scrolling, but there are no licences to show
- Real phones, Safari and Firefox

## Requests

- **H**: add a supplier, a purchase order, an invoice, a stock item and a till licence to the test data, then check those tables at 390.
- **A**: consider moving `stackTable.css` into the shared css.

## Risks

- Many files changed. The purchasing and stock tables are the least proven part.
- `MenuPopupView`: only header and spacing are mine; the earlier uncommitted work is kept. `RoleForm`, `StaffForm`, `LoginView`, `DashboardLayout` and `QrBuilderView` also show as changed, but not by me.

## Owner decisions

1. Which comes first in sheets, Save or Cancel?
2. Super Admin settings pages use a blue theme while the rest is orange. Keep it?

## Changed files

Under `apps/xorder-cloud/apps/web/src/`:
- `components/`: AuditLogList, BusinessHoursEditor, stackTable.css (new)
- `pages/admin/`: AuditLogsView, DashboardView, InsightsView, LeadsView, PlansList, RestaurantDetails, RestaurantsList, UsersList, pos/LicenceDetails, pos/LicencesList, settings/HighlightsSettings, settings/SettingsView
- `pages/dashboard/`: AreasComparisonView, BranchForm, BranchesView, CategoriesView, CustomerDetailView, CustomersView, DiningAreasView, ExtrasView, HomeView, InsightsView, ItemForm, ItemsView, MenuPopupView, OrdersView, PosOrdersView, ProductPerformanceView, ReviewsView, RolesView, ShiftView, StaffView, TablesView, qr/QrPrintView, settings/settings.css
- `pages/dashboard/inventory/`: StockAdjustDialog, StockItemsView, StockMovementsView, StockView, UnitsView
- `pages/dashboard/purchasing/`: PurchaseOrderForm, PurchaseOrderView, PurchaseOrdersView, SupplierAccountView, SupplierInvoiceForm, SupplierInvoiceView, SupplierInvoicesView, SupplierPaymentForm, SupplierPaymentView, SupplierPaymentsView, SuppliersView

Also `apps/xorder-cloud/packages/ui/src/i18n/index.js` (audit log words, both languages).

# Round 2: H's findings, H-04, H-20 and the payment window

## Results
| Item | State | How |
|---|---|---|
| H-11 forms | verified | 14 mounted-form tests (`pages/formLoadFailure.test.js`), all 14 fail on the committed pages; browser with every request failing, error shown and no active Save: Super Admin user, plan, restaurant, new licence, landing settings (SEO, features); dashboard item, branch, staff, role, purchase order, supplier invoice, supplier payment, payment methods, taxes. Retry seen working in the browser on plan, restaurant, landing settings, supplier payment, supplier invoice, stock adjustment; on user in the test |
| H-11 lists | verified | browser: users, plans, leads, audit, restaurants, items, categories, extras, branches, dining areas, roles, reports, staff, customers, stock, payment methods, taxes, licence list and one licence: error with retry, no false "0" count, no "none". A products report that fails while an older one is on screen keeps it and shows the pop-up |
| H-08, H-09 | verified | 390, 768, 1440 Arabic: no `stack-table` without `stack-wrap` on stock, stock movements, purchasing; no sideways scroll |
| Partial failures | verified | stock window: Save is off until the level loads; licence renewal: a failed plan list now says so with retry |
| H-10 | verified | 1440, both languages: heading and rows have the same column edges |
| H-12 | verified | 390 Arabic, features page: move buttons drop to their own line |
| H-13 | verified | no Arabic-Indic digits written by the page (an item name typed with "٤ إلى ٦" stays as typed) on Super Admin overview, insights, licence list and one licence. Dashboard home, insights, report chips and profile too. The branch form still says "٢٤ ساعة" in the opening-hours text (not a day count, left) |
| H-15 | verified | 390 and 1440 Arabic, lists plus one purchase order, supplier, invoice, payment and stock item, and the invoice edit form: no amount split over two lines; Arabic uses Tajawal; separators tested in `format.test.js` |
| H-18 | verified | `qa-expired`, 14 pages opened by link: only "change password" (own account) stays active; 5 forms also tested |
| H-20 label | verified | temporary 14% QA tax rule: list at 390, 768, 1440 in both languages, details at 390 Arabic and 1440 English. Customer page checked with the flag switched on in the browser only |
| H-04 hint | verified | Home and Orders both show 308.75 with 3 completed orders; hint in both languages, no overflow at 390 |
| Payment window focus | verified | A's change applied. Scripted key events at 390 Arabic: focus in, Tab, Shift+Tab, Escape, return. Not tried with a real keyboard |

H-20: one label for two flagged orders is right: the other is a waiter order, which this list leaves out (`OrderController.php:157`). Only Orders and Customer details call the endpoints that carry the flag. The POS orders page uses another API answer, without the flag. `apps/web` has no pickup board page, and the details window has no print or share.

## Could saving the blank form overwrite data?
Pressing Save at once on the blank form was refused by the server for every record form, with one possible exception (branch). The danger was filling in only the required fields and saving. Request files are in `apps/api/app/Http/Requests/`; page lines are the committed version.

| Form | Blank Save | After retyping the required fields |
|---|---|---|
| Plan (`PlanForm.vue:101-143`) | refused, `UpdatePlanRequest:35` | **name alone is enough**: price, features and all limits wiped (`:36-47`) |
| Item (`ItemForm.vue:186-276`) | refused, `UpdateMenuItemRequest:44-48,53,89` | sizes and extras removed (`:60`), description, picture, discount cleared |
| Restaurant (`RestaurantForm.vue:387-422`) | refused, `UpdateRestaurantRequest:28-29` | address, phones, logo, colours, hours cleared (`:34-57`) |
| Role (`RoleForm.vue:132-142`) | refused, `UpdateRoleRequest:25-30` | permissions replaced |
| User (`UserForm.vue:30-50`) | refused, `UpdatePlatformUserRequest:23-29` | role becomes support, status active |
| Staff (`StaffForm.vue:32-42`) | refused, `UpdateStaffRequest:26-35` | email cleared, status active |
| Branch (`BranchForm.vue:119-144,236`) | refused, `UpdateBranchRequest:112,143-147` | only if the stored order-type list is empty: address, phones, hours, map cleared, branch opened |
| Super Admin settings (`SettingsView.vue`) | not possible: Save stayed off, `UpdateLandingContentRequest:39` | not possible |
| Supplier invoice edit | **a silent one**: if only the purchase-order list failed, saving removed the link to the order | fixed |
| Supplier payment (new) | failed invoice list read as "no open invoices", so the money went on account | fixed |
| Stock adjustment | failed level read as "nothing recorded" | fixed |

These answers come from reading the code; no blank form was saved to prove them.

## Commands
- `npx --no-install vitest run apps/web`: 15 files, 164 tests passed. `vitest run packages/ui`: 9 files, 99 passed. `git diff --check`: clean. No production build was run.
- QA database: tax rule `QA-B-TEMP` added and removed (0 rules, 41 orders). Its two activity-log rows may remain.

## Found, not changed
- One record straight to another of the same kind: **now fixed**, see "Later in round 2".
- Customer details adds up order totals in the browser ("total spent"), so it also counts open bills before tax.

## Not checked
English on the purchasing pages; a real phone.

## Request to A (the coordinator lists it)
`--font-mono` in `packages/ui/src/theme.css:4` has no Arabic font after IBM Plex Mono. Adding `var(--font-sans)` there would fix every page; my `mono.css` covers purchasing and inventory only and could then go.

## Files, round 2
New: `pages/formLoadFailure.test.js`, `pages/dashboard/purchasing/format.test.js`, `pages/dashboard/purchasing/mono.css`. Keys added: `common.load_failed`, `orders.sales_basis`, `orders.total_before_charges`.
Shared: `apps/xorder-cloud/packages/ui/src/i18n/index.js`.
Under `apps/xorder-cloud/apps/web/src/`:
- `components/`: ActivityFilesPanel, ReportFilters
- `pages/admin/`: AuditLogsView, DashboardView, InsightsView, LeadsView, PlanForm, PlansList, RestaurantForm, RestaurantsList, UserForm, UsersList, `pos/` LicenceDetails, LicenceForm, LicencesList, `settings/` SettingsView
- `pages/dashboard/`: AreasComparisonView, BranchForm, BranchesView, CategoriesView, CustomerDetailView, CustomersView, DiningAreasView, ExtrasView, HomeView, InsightsView, ItemForm, ItemsView, OrdersView, ProductPerformanceView, ProfileView, RoleForm, RolesView, StaffForm, StaffView, `settings/` PaymentMethodsView, and the pages in `purchasing/` and `inventory/` that show amounts (font include), with real changes in PurchaseOrderForm, PurchaseOrderView, PurchaseOrdersView, ReasonDialog, SupplierAccountView, SupplierInvoiceForm, SupplierPaymentForm, format.js, StockAdjustDialog, StockMovementsView, StockView
Many of these also hold round 1 or the owner's earlier uncommitted work, which was kept.

## Later in round 2

**Reports after refunds: verified** (390 and 1440, both languages, no page overflow). One hint per page: products, under the sales chart's heading, with "quantities still include refunded dishes"; areas, under the table's heading. Every amount on both pages now has its currency through `currencyLabel`; nothing is calculated in the browser. The chart's pop-up also got the currency: changed, not looked at. Amounts keep the reports' own format (4,370.5, not 4,370.50).

**Record to record: verified.**
- Cause: Vue Router keeps a page open when only its id changes, and the pages load their record once. Forms shared by "create" and "edit" had the same problem.
- Fix: `packages/ui/src/recordKey.js`, used as `:key` on `RouterView` in `SakaiLayout.vue` (both dashboards), `SettingsLayout.vue` and `TeamLayout.vue`. It reads only the ids in that level's own path, never the query.
- The 9 edit forms also fix their record id when they open, so a Save already on its way cannot change target.
- `LicenceDetails.vue`: its own reload after a renewal was removed, because the new page now loads itself. The renewal itself was not run.
- Test: item 1 to item 2 shows item 2 and Save sends item 2 to item 2. Without the layout key it fails (still shows item 1). Three more tests: a query change does not reload; the Settings and Team shells stay.
- Browser: items 1, 2, back to 1, then create (blank); purchase orders 5 and 8; customers 1 and 2; branches 1 and 2; plans, restaurants (edit and details) and licences 1 and 2. Nothing was saved.
- Browser, state kept: orders search text with a new query, supplier invoices with a new `state`, activity log with a new page: same page, and no new request on the first two. The settings shell stayed across branches and tabs, the team shell across users, Super Admin settings across tabs.

More files: `packages/ui/src/recordKey.js` (new), `packages/ui/src/SakaiLayout.vue`, `apps/web/src/pages/dashboard/settings/` SettingsLayout, TeamLayout. More keys: `rep.sales_after_refunds`, `rep.qty_with_refunds`.
