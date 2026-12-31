# Agent H: independent QA, phase 4, final code (29 Dec 2026)

Everything left from phase 3 was run, except the short list below. Every route and test: `MATRIX.md`. Pictures and raw checks: `evidence/phase4/`. No application code changed.

## Passed
| Subject | How it was checked |
|---|---|
| H-11 | All requests of each edit form made to fail (item, role, staff, branch, supplier invoice, purchase order: English 390; plan, restaurant, platform user: Arabic 390). Error, no Save; retry loads the record. If only the plans list fails, the restaurant form still opens with Save; from the code this is harmless, the plan is not sent |
| H-20 | With a 14% test tax: label in the list and in the details, both languages. A pickup order has no label |
| H-16, H-17, H-18, H-09 | Focus: 10 windows Arabic 390, 3 English 1440. Field names in Arabic messages. 8 forms of the expired restaurant: Save off. Payment form: nothing hidden |
| H-24 | Role shows as "Staff" / "موظف" in the audit log, 1440 |
| Refunds | Table below. The same refund sent twice counts once; too large a refund is refused |
| Guest order | Lost answer: "not confirmed", basket kept. Try again: "sending", then "received" with the number, basket emptied only then. One order in the dashboard. Pickup pressed twice: one order. After a lost answer and a reload the guest is told the first order arrived. Sold-out dish: refused with the reason, basket kept |
| Roles at 390 | Manager: 9 pages. Limited staff: Home, Orders, POS orders and Items work; insights, reports and item forms go to Home |
| Record to record | 7 pairs of pages: right record, new forms blank. Orders and invoice filters stay when only the address query changes |
| Licence renewal | New number and dates appear without a reload. Sent to a second QA server that I started with a throwaway key, because the QA server has no licence key |
| Sales chart pop-up, receipt preview | 1440 both languages; receipt in Arabic (ج.م) and English (EGP) at 390 and 1440 |

### Refund figures (EGP), all equal to the hand calculation
Two table bills in Main hall: 148.00 (2 Mixed Grill, 1 Hummus) and 119.00 (1 Mixed Grill, 3 Hummus). No tax. Created through the till's API.

| | Home = Orders = products total | Mixed Grill | Hummus | Main hall |
|---|---|---|---|---|
| Before | 308.75 (3 orders) | 48.31 | 54.00 | 0 |
| After the two sales | 575.75 (5 orders) | 243.31 | 126.00 | 267.00 |
| After a dish refund of 65.00 | 510.75 | 178.31 | 126.00 | 202.00 |
| After an amount refund of 23.80 | 486.95 | 165.31 | 115.20 | 178.20 |

## Open
| ID | P | Where | Expected | Actual | Owner |
|---|---|---|---|---|---|
| H-26, new | P2 | Super Admin, licence, Renew, 1440 | a message when renewal fails | server error 500: the window stays open and says nothing. Old behaviour: `LicenceDetails.vue`, the renewal's `catch` only shows field errors (`h26-failed-renewal-no-message.jpg`) | B |
| H-27, new | P3 | Super Admin audit log, after a renewal | old and new dates | "expires_at: — → —"; the log file does hold both dates. Cause: `AuditLogList.vue` line 45 reads `old`/`new`, a renewal is saved as `from`/`to` (`audit-log-ar-1440.jpg`) | B |
| H-28, new | P3 | Super Admin audit log, after a guest order | readable text | raw code: `items: [{"kind":"item","menu_item_id":2,…` (`fmtVal`, same file) | B |
| H-14 | P3 | Audit log, Arabic | Arabic sentences | English sentences | cloud API |
| H-19 | P3 | Refused links | a message | go to Home with no message; design choice | B |

**After this report (coordinator):** H-26, H-27 and H-28 are fixed (`formLoadFailure.test.js`, `auditChanges.test.js`); not looked at again in the browser.

## To decide or know
- The supplier page returns to the Statement tab when you open another supplier, and when you press Back. Orders returns to "All" after Back. The first follows from B's fix, which rebuilds the page for each record.
- With a tax rule for all orders, the same dish showed 45.60 at the table and 40.00 for pickup. Seen, not judged.
- The guest menu returned to Arabic after English was chosen and the page reloaded.
- Products sold under an Arabic and an English name are two lines in the products report. Old behaviour.

## Not run
- **H-23 and H-25** (till digits, waiter thousands separator): the code has changed, but the pictures in `evidence/pos/` are older than the fix, and I cannot open those apps. Not verified by me.
- Refund on a bill with tax or service.
- The route sweep was not repeated on the final code (phase 3 results stand), except the audit log at 1440.
- Guest windows: "sending", "refused" and "received" in English 1440; "refused" in Arabic; tracking and number pages.
- Paper printing, the installed apps, PostgreSQL: not available to me.

## Test data
The QA database was put back from the copy I made before phase 4: 41 orders, 1 refund, 0 taxes, 2 licences, 2 tills, 7 users. The activity log is a file, so my lines remain there. My two helper servers are stopped and my browser tab is closed.

---

# Agent H: independent QA, phase 3, frozen code (29 Dec 2026)

**Older code. Its "still open" and "not run" lists are replaced by phase 4 above.**

Stopped early at the coordinator's request, after the route sweep. Items below marked "not run" have **no** result on this code. Every route: `MATRIX.md`. Raw checks: `evidence/phase3/checks/`.

## Sweep
55 dashboard and 31 Super Admin addresses, landing and sign-in, Arabic and English, at 390, 768 and 1440; guest table menu with three windows at the same sizes, plus 360 Arabic. No sideways page scroll, wrong direction, reversed number, blank page or request sent twice. The only failures are on the Super Admin audit log. The sweep opens each page once; it does not test filters or tabs after switching records.

## Fixed (I checked)
| ID | How |
|---|---|
| H-04 | Home and Orders both show 308.75 with 3 completed orders, 1440, both languages. The amount matches 358.75 less the 50.00 refund in the test data. I did not add a new refund |
| H-07 | + button whole at 360 Arabic, and 390, 768, 1440 in both |
| H-08 | Stock page fits at 390, both |
| H-10 | Headings sit exactly over their columns at 1440, both |
| H-12 | Nothing covers a field on features and industries, 390, both |
| H-13 | Latin digits on licence pages (390), home and reports (1440); landing says 749 and 1,999 ج.م at three sizes |
| H-15 | Supplier tiles right at 390 Arabic (`evidence/phase3/supplier-tiles-ar-390.jpg`). Other size and other purchasing pages: not looked at |
| H-21 | × is named, both languages, all sizes |
| H-22 | "Menu is not ready yet", 390 Arabic only |

**Half checked, H-09**: stock movements no longer hide anything at 390 Arabic. The payment form with invoices was not run.

## Still open (all P3)
| ID | Where | Actual | Owner |
|---|---|---|---|
| H-14 | Super Admin audit log, Arabic, all sizes | sentences are English, with "1000.00 EGP" | cloud API |
| H-24, new | same page, both languages, all sizes | staff role is shown as `RESTAURANT_STAFF`; its translation is missing | B |
| H-23, new | till, orders screen, Arabic (`evidence/pos/currency/orders-ar-1024.png`) | "آخر ٧ أيام" and "آخر ٣٠ يومًا" use Arabic digits; every other number there is Latin | E |
| H-25, new | waiter app, Arabic pictures | no thousands separator (12345.50), while the till shows 12,345.50 | E |
| H-19 | refused links | go home with no message; a design choice from phase 2, not retested | B |

## Not run
- H-11 (Save on edit forms after failed loading), H-16, H-17, H-18, H-20, and H-09 on the payment form.
- Licence renewal and the chart pop-up.
- Refund path end to end, before and after, including the products and areas reports.
- Manager and limited staff at 390.
- Receipt preview by eye, and at 1440. Measured at 390: it fits and shows ج.م. It also shows ج.م when the dashboard is English. That is right only if the receipt language is set to Arabic; I did not check the setting.
- A real guest order.

## Till and waiter, from pictures
- Start screen matches the brief: logo, name and button are centred; the upper mark, orange line, branch card and help text are gone; no gap without a logo; long names wrap; counters are hidden, warnings stay.
- With every warning at once at 1024x768 the "renew licence" button is partly (Arabic) or fully (English) below the edge, so it needs scrolling. A scroll bar is visible.
- Arabic amounts and receipts at 58 and 80 mm read correctly; the English 58 mm receipt keeps EGP.
- No picture proves: print on paper, an English 80 mm receipt, real icons (they show as empty boxes), the ENTER key, scrolling, the installed Windows and macOS apps, or live syncing.

## Correction to phase 2
`/users/3/edit` in Super Admin is a restaurant account, which that page may not edit. The blank form seen in phase 2 was this refusal. It now shows an error with "try again". The user edit form has never been tested with a user it may edit, because the test data has none.

## Test data
No orders, refunds, taxes or licences were added or changed. Only sign-ins, activity log lines and menu view counts grew.

---

# Agent H: independent QA, phase 2, web side (29 Dec 2026)

Combined code after A, B, C and D stopped. No application code changed. The till and waiter apps were **not** tested: agent E is still editing.
Every route and result: `MATRIX.md`. Pictures: `evidence/final/`. Raw checks: `evidence/after/checks/`.

## Result
- 55 dashboard and 31 Super Admin routes, Arabic and English, at 390, 768 and 1440: opened and measured. One page scrolls sideways (H-08). No wrong direction, reversed number, console error or failed request on any of them.
- EGP is gone from Arabic screens, except the audit log text (H-14) and the receipt preview (printed receipts keep it by decision).
- Two guest orders went from the menu to the dashboard. Pickup totals agree everywhere. A table order with tax and service does not (H-20).
- No P1 found. **6 new P2** (H-08 to H-11, H-16, H-20). H-04 (P1) still waits for the owner.

## Failures
Role is the owner (or Super Admin on admin pages) unless named. Pictures are in `evidence/final/`.

| ID | P | Where, size, language | Expected | Actual | Evidence | Owner |
|---|---|---|---|---|---|---|
| H-08 | P2 | `/admin/inventory/stock`, 390, both | page fits, rows become cards | whole page slides sideways (186px too wide), top bar buttons leave the screen. `StockView.vue` wraps the `stack-table` in `overflow-x-auto`, not `stack-wrap` | `fail-stock-ar-390.jpg` | B |
| H-09 | P2 | `/admin/purchasing/payments/new`, supplier and branch chosen, 390, Arabic; and `/admin/inventory/stock/:id`, 390 and 768, both | the amount box for each invoice, and the movement amounts, in view | a 640 to 957px table inside a 314 to 356px box: the part you must fill in or read is hidden to the side. Same missing `stack-wrap` | `fail-payment-allocation-ar-390.jpg`, `fail-stock-movements-ar-390.jpg` | B |
| H-10 | P2 | Super Admin `/restaurants`, 1440, both | headings above their columns | headings sit up to 166px away, so "End date" is over the item count. Each row is its own grid and the last column is `auto`, so heading and rows differ. The same rule is in the committed file, so it is **not new**; H-01 hid it | `fail-restaurants-headings-en-1440.jpg` | B |
| H-11 | P2 | When loading fails (I made every request fail in my tab), 390, Arabic | "could not load" and "try again" | **Super Admin**: users, plans and leads say there are none; audit log loads forever; settings pages are blank; edit forms for restaurant, user and plan open empty with an active Save. No message on any. **Dashboard**: items, categories, extras, staff, roles, branches, dining areas and four edit forms (item, staff, role, branch) say "could not load the **report**", then show an empty list or an empty form with an active Save. I did not press Save, so whether it can overwrite data is unknown | `fail-load-failed-wrong-words-ar-390.jpg`, `fail-item-edit-load-failed-ar-390.jpg` | B |
| H-16 | P2 | All side sheets and windows, 390, Arabic, keyboard | focus moves into the window and back to the button | focus stays on the page behind. After the confirm window it is lost | dialog tests in `MATRIX.md` | A |
| H-20 | P2, owner | Table order with 14% tax and 12% service, English 1440 | one total | guest cart and checkout 644.78; dashboard list and details 505.00, with no word that tax and service come later. Known limit in XORD-083 (the stored total changes when the till settles) | `order-en-1440-2-cart.jpg`, `order-en-1440-3-dashboard.jpg` | owner, then cloud |
| H-07 | P3 | Item window, 360 and 390, both | whole + button | still open: the last quantity button is cut by 7px and its sign sits off centre | `menu-item-en-390-after.jpg` | C |
| H-12 | P3 | Super Admin settings, features and industries, 390, both | icon field free | the move buttons cover 28 to 41px of it | `fail-settings-icon-covered-ar-390.jpg` | B |
| H-13 | P3 | Arabic: licence pages, day counts on home and reports, landing prices (٧٤٩ ج.م), all sizes | one kind of digits; the decision says 385.00 | Arabic digits here, Latin elsewhere. The landing page is not named in the decision | `fail-licence-digits-ar.jpg` | B, C after an answer |
| H-14 | P3 | Super Admin audit log, Arabic, all sizes | Arabic text, ج.م | English sentence with "1000.00 EGP" | seen in the page text | cloud API |
| H-15 | P3 | Supplier account and other purchasing pages, 390, Arabic | ج.م beside the number | ج.م drops to its own line; Arabic letters break apart in the fixed-width font (مسودة, ج.م); no thousands separator | `fail-supplier-tiles-ar-390.jpg` | B |
| H-17 | P3 | New table, new unit, Arabic | field name in Arabic | "حقل label مطلوب", "حقل code مطلوب" | seen on the page | cloud API |
| H-18 | P3 | `qa-expired`, 1440, Arabic, form opened by link (new order, invoice, payment, user) | no active Save | Save is active, then the API refuses (403) | seen on the page | B |
| H-19 | P3 | `qa-staff`, `qa-manager`, refused link | a short message | goes to the home page silently | seen on the page | B, design choice |
| H-21 | P3 | "Call staff" window, all sizes, both | close button has a name for screen readers | × has none | page check | C |
| H-22 | P3 | Guest menu of a restaurant with no items, 390, Arabic | "menu is not ready yet" | "no results, try another word" | seen on the page | C |

## Earlier defects
| ID | Now |
|---|---|
| H-01 | **Fixed.** List loads with 3 restaurants, both languages, all sizes |
| H-02 | **Fixed** on that page: error with "try again". The same fault remains elsewhere (H-11) |
| H-03 | **Fixed.** Bar is whole at 390 (both languages) and 360 (English) |
| H-05 | **Fixed.** Total, status and actions visible at 1440 |
| H-06 | **Fixed** on orders and leads. 10 unprotected values remain in the audit log and 9 on a customer page; they read correctly |
| H-07 | **Not fixed** |
| H-04 | Waits for the owner |

Also seen working from C's list: price order in Arabic, "− 1 +", close button, item and info windows, call-staff window, tracking page with a real order. From D's: the image window at 768 (item, restaurant logo and cover) and in Arabic on Super Admin. **Not retested**: C's landing retry, D's failed upload, A's loading placeholders.

## Whole order, amounts seen
| Step | Pickup, Arabic, 390 (ORD-42) | Table T6, English, 1440 (ORD-43) |
|---|---|---|
| Item window | 530.00 ج.م (2 × 265) | 505.00 EGP |
| Cart | 530.00 | 505.00 + 60.60 service + 79.18 tax = 644.78 |
| Checkout | 530.00 | 644.78 |
| Success window, tracking page | no amount shown | no amount shown |
| Dashboard list | 530.00 ج.م | **505.00 EGP** |
| Dashboard details | 530.00 ج.م | **505.00 EGP** |

A double click on "send" made one order. An empty phone gave a clear message. Tax and service were set for "all orders", but the pickup order got neither on any screen; I did not check whether that is intended.

## Test data
Added and kept: suppliers, purchase orders, invoices, payments, stock and two licences (`FIXTURES.md`). Removed: both test orders, their customer and table visit, the temporary tax and service. The database is back to 41 orders.

## How it was run
- `source <qa env>; python3 fixtures-purchasing.py` twice: the second run adds nothing. `fixtures-licence.php` through tinker: 2 licences.
- `tools/qa-server.mjs` with `tools/qa-final.js` walked the pages; a planted EGP, "undefined", console error and 404 were all caught first.
- `python3 tools/make-matrix.py` writes `MATRIX.md`.

## Limits
- The browser pane was hidden, so animations were ended by hand and some photos show as empty boxes in pictures. That is not a fault.
- "Before" pictures of the dashboard were taken while A and B were already editing; only the menu ones are true old code.
- `evidence/final` has no landing pair: the hero text stays invisible in a hidden pane.

## Not run
Till and waiter apps; roles at 390 and 768 and in English; licence renew and suspend, void reasons, role move, dynamic QR code, lead details; review window; cart and checkout at 768; loading placeholders; full keyboard use, screen reader, zoom; full test suites.

---

# Agent H: independent QA, phase 1 (29 Dec 2026, 03:01 to 03:20)

Base `e8df7abc` plus the shared uncommitted tree. No application code changed.

## Files (all in this folder)
- `fixtures.php`, `FIXTURES.md`: QA data. **Verified**: run twice after the last change, same row counts both times; API answers checked for owner, manager and limited role.
- `MATRIX.md`: a row for every route, filled where measured, "not run" elsewhere. `tools/make-matrix.py` rebuilds it.
- `tools/layout-check.js` (the check), `tools/layout-check-selftest.html` (known answers), `tools/qa-run.js` and `tools/qa-server.mjs` (helpers that walk pages and save results).
- `evidence/before/*.jpg`: 43 screenshots, about 1.5 MB. `evidence/before/checks/*.json`: raw results.

## How to run the check
Paste `layout-check.js` into the page console, then `xorderCheck({ lang: 'ar' })`. It only reads the page.
**Verified** on the self-test page at 390px in Arabic: it found every planted fault (120px page scroll, a control cut by a box, one over the screen edge, one 10px under the bottom, a 30px button, an LTR dialog, a reversed phone, an unprotected code, an overlap) and did not flag the good ones. The self-test also caught two mistakes in my first version, now fixed.
Limits: it does not see columns hidden inside a table that scrolls, colour, wording or alignment. The "bottom of the screen" test was added last. Results with `"version": 3` include it: the old menu list and item dialog at all widths, and two admin pages. Other JSONs are from earlier versions; the 390px Arabic popup one also over-counts "unprotected" numbers, so do not read a drop there as a fix.

## What "before" is worth
- Guest menu on 8080: true old code, both languages, all five widths. Look only: I opened pages, the popup, an item and the empty cart. This adds to that restaurant's view counter. To photograph the pages in a hidden browser I ended animations and loaded lazy photos in my tab.
- Dashboard, admin, landing, sign-in (03:07 to 03:16): **live tree, already being edited by A and B**. File names carry the time. Screenshots show the first screen only and are reduced (about 280 to 640px wide): use them for layout, not fine detail. Three orders pictures at 03:14 are named `already-changed`: the orders table looked different from 03:10, I assume from B's work.

## Baseline result
In 116 saved page checks: no sideways page scroll, no wrong `lang`/`dir` on the page, no reversed number. The common fault is small controls. On the old guest menu at 390px: add button 40x40, header icons 36x36, language buttons 30x29, social links 31x31, category tabs 41 high.

## Defects
| ID | P | Route, role, size, language | Expected | Actual | Evidence | Owner |
|---|---|---|---|---|---|---|
| H-01 | P2 | Super Admin `/restaurants`, any size, both languages | list of 3 restaurants | `GET /api/admin/restaurants` returns 500 with the 3 QA restaurants (Laravel only refuses this when a list has more than one row, so one restaurant hides it; not tested): `RestaurantResource.php:54` reads `features`, which `Admin/RestaurantController::index` does not load, and lazy loading is forbidden outside production (`AppServiceProvider.php:75`). By reading, production does not fail but runs one extra query per restaurant; not run there. Not from the uncommitted work: those files are unmodified | `admin-restaurants-ar-1440-api500-0312.jpg` | G (backend; blocks QA of this page) |
| H-02 | P2 | same page | an error with retry | "No restaurants yet", all counts 0. `RestaurantsList.vue` `load()` has no `catch` | same | B |
| H-03 | P2 | Guest menu, item with options, 360 and 390, both languages, old code; also the working tree at 360 Arabic | whole "Add to cart" bar visible | bar ends 22px and the button 6px under the screen edge: `.modal-footer { position: sticky; bottom: -22px }` in `app.css`. Fine at 768 and wider | `checks/menu-item-*.json`, `qamenu-item-options-ar-360-footer-cut.jpg` | C |
| H-07 | P3 | Same dialog, 360 and 390, long or short item | whole + button | one quantity button is cut by 7px: the control needs 118px, the footer gives it 112px (`.modal-footer` grid `112px 1fr`) | `checks/menu-item-en-390.json` | C |
| H-04 | P1, needs a decision | Dashboard home and Orders, owner | one figure for "sales today" (مبيعات اليوم) | Home 4,024.25, Orders 358.75. **Cause verified** in code and by database sums: home counts every order that is not cancelled or pending, so unpaid ones too (`StatsController::salesFor`: completed 358.75 + new 3,665.50); Orders counts completed only (`Dashboard/OrderController::summary`). Neither takes off the 50.00 refund. The size of the gap comes from my fixtures; the two rules do not. "New orders" 6 against 3 is a scope difference: Orders leaves out till and waiter orders (owner decision 2026-12-26), home does not | `web-home-ar-390-0309.jpg`, `web-orders-ar-390-0310.jpg` | G, then owner |
| H-05 | P2, looks fixed | Orders, 1440, English, long branch name | all columns visible | total, status and actions pushed out of view | `web-orders-en-1440-0310.jpg`; 03:14 picture shows all columns | B, retest in phase 2 |
| H-06 | P3 | Orders in Arabic | codes isolated | `ORD-27` style codes are plain text in the cell; they read correctly today. Same for dates in admin leads, insights and audit log | `checks/web-orders-ar-390.json`, `checks/admin-leads-ar-1440.json` | B |

I searched `XORDER_QA_FINDINGS.md` for these by keyword and found no matching entry; I did not read the whole file.

## Commands and results
- `source <qa env>; cd apps/xorder-cloud/apps/api; php artisan tinker --execute="require '<report folder>/fixtures.php';"`, twice, both: `restaurants=3 branches=2 dining_tables=18 roles=5 users=7 customers=4 menu_items=22 orders=41 order_items=49 order_payments=7 pos_terminals=2 pos_shifts=2 pos_refunds=1 bill_requests=1 internal_reviews=3 leads=6`
- API with curl on port 8210. Owner: 200 on orders, POS orders, customers, branches, tables, stats, staff, roles, bill requests, reviews, tills. Manager: same, but tills 403. Limited: 200 on orders, POS orders, branches, tables; 403 on the rest. `qa-empty`: read 200, empty category form 422. `qa-expired`: read 200, write 403 `subscription_inactive`.
- Self-test: `scroll 120, clipped cut/edge/low, small 1, wrong-direction dialog 1, reversed 1, unprotected 1, overlap 1`
- `python3 tools/make-matrix.py`: wrote `MATRIX.md`

## Requests
- **G**: load `features` in the admin restaurants list (or propose it), so B and I can test that page with data.
- **A, B**: each save reloads everyone's page. For the final run I need a quiet tree.
- **Coordinator**: one browser sign-in is shared by all agents. Tell me when I may sign in as `qa-manager` and `qa-staff`.

## Not run
Staff roles and the empty and expired restaurants in the browser, most forms and dialogs, checkout and tracking, in-between widths, keyboard, zoom, connection loss, all Flutter apps, and every lint, build and test suite. Full list in `MATRIX.md`.

## Risks
- Guest orders in the fixtures were written directly, so they carry no tax or service and prove nothing about order intake.
- Other agents also write to this database, so counts will move.
- Changing files while measuring means the dashboard "before" can only be compared by time.

## Owner decision
Which orders count as "sales today": completed only, or all accepted ones, and whether refunds are taken off (H-04).
