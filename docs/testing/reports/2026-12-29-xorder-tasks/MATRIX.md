# Route matrix (agent H): phase 3 route sweep, phase 4 tests

Measured 29 Dec 2026, after all agents stopped editing. Made by `tools/make-matrix.py`.

**passed** = opened in the browser, and the script found no sideways page scroll, wrong direction, reversed number, console error, failed request, request sent twice or blank page. It is **not** an approval by eye. **failed** names the defect in `H.md`. **not run** = not tested on this code, even if it passed in phase 2 (then the text says so). **blocked** = needs something I do not have.
Form routes were opened, not filled in or saved.

**The sweep tables are from phase 3.** They were not repeated after the last fixes (H-23 to H-25, the guest order change), except the audit log at 1440. The tables Roles, Dialogs and states, and Other guest screens are from phase 4, on the final code.

## Restaurant dashboard, qa-owner
| Screen | Lang | 390 | 768 | 1440 |
|---|---|---|---|---|
| `categories` | ar | passed | passed | passed |
| `categories` | en | passed | passed | passed |
| `customers` | ar | passed | passed | passed |
| `customers` | en | passed | passed | passed |
| `customers/3` | ar | passed | passed | passed |
| `customers/3` | en | passed | passed | passed |
| `extras` | ar | passed | passed | passed |
| `extras` | en | passed | passed | passed |
| `home` | ar | passed | passed | passed |
| `home` | en | passed | passed | passed |
| `insights` | ar | passed | passed | passed |
| `insights` | en | passed | passed | passed |
| `inventory/items` | ar | passed | passed | passed |
| `inventory/items` | en | passed | passed | passed |
| `inventory/stock` | ar | passed | passed | passed |
| `inventory/stock` | en | passed | passed | passed |
| `inventory/stock/4` | ar | passed | passed | passed |
| `inventory/stock/4` | en | passed | passed | passed |
| `items` | ar | passed | passed | passed |
| `items` | en | passed | passed | passed |
| `items/1/edit` | ar | passed | passed | passed |
| `items/1/edit` | en | passed | passed | passed |
| `items/create` | ar | passed | passed | passed |
| `items/create` | en | passed | passed | passed |
| `menu-popup` | ar | passed | passed | passed |
| `menu-popup` | en | passed | passed | passed |
| `orders` | ar | passed | passed | passed |
| `orders` | en | passed | passed | passed |
| `pos-orders` | ar | passed | passed | passed |
| `pos-orders` | en | passed | passed | passed |
| `print/qr` | ar | passed | passed | passed |
| `print/qr` | en | passed | passed | passed |
| `purchasing/invoices` | ar | passed | passed | passed |
| `purchasing/invoices` | en | passed | passed | passed |
| `purchasing/invoices/1` | ar | passed | passed | passed |
| `purchasing/invoices/1` | en | passed | passed | passed |
| `purchasing/invoices/2/edit` | ar | passed | passed | passed |
| `purchasing/invoices/2/edit` | en | passed | passed | passed |
| `purchasing/invoices/new` | ar | passed | passed | passed |
| `purchasing/invoices/new` | en | passed | passed | passed |
| `purchasing/orders` | ar | passed | passed | passed |
| `purchasing/orders` | en | passed | passed | passed |
| `purchasing/orders/6` | ar | passed | passed | passed |
| `purchasing/orders/6` | en | passed | passed | passed |
| `purchasing/orders/7/edit` | ar | passed | passed | passed |
| `purchasing/orders/7/edit` | en | passed | passed | passed |
| `purchasing/orders/new` | ar | passed | passed | passed |
| `purchasing/orders/new` | en | passed | passed | passed |
| `purchasing/payments` | ar | passed | passed | passed |
| `purchasing/payments` | en | passed | passed | passed |
| `purchasing/payments/1` | ar | passed | passed | passed |
| `purchasing/payments/1` | en | passed | passed | passed |
| `purchasing/payments/new` | ar | passed | passed | passed |
| `purchasing/payments/new` | en | passed | passed | passed |
| `purchasing/suppliers` | ar | passed | passed | passed |
| `purchasing/suppliers` | en | passed | passed | passed |
| `purchasing/suppliers/4` | ar | passed | passed | passed |
| `purchasing/suppliers/4` | en | passed | passed | passed |
| `reports/areas` | ar | passed | passed | passed |
| `reports/areas` | en | passed | passed | passed |
| `reports/products` | ar | passed | passed | passed |
| `reports/products` | en | passed | passed | passed |
| `reviews` | ar | passed | passed | passed |
| `reviews` | en | passed | passed | passed |
| `settings` | ar | passed | passed | passed |
| `settings` | en | passed | passed | passed |
| `settings/branches` | ar | passed | passed | passed |
| `settings/branches` | en | passed | passed | passed |
| `settings/branches/2/edit` | ar | passed | passed | passed |
| `settings/branches/2/edit` | en | passed | passed | passed |
| `settings/branches/create` | ar | passed | passed | passed |
| `settings/branches/create` | en | passed | passed | passed |
| `settings/counter-qr` | ar | passed | passed | passed |
| `settings/counter-qr` | en | passed | passed | passed |
| `settings/devices` | ar | passed | passed | passed |
| `settings/devices` | en | passed | passed | passed |
| `settings/dining-areas` | ar | passed | passed | passed |
| `settings/dining-areas` | en | passed | passed | passed |
| `settings/password` | ar | passed | passed | passed |
| `settings/password` | en | passed | passed | passed |
| `settings/payment-methods` | ar | passed | passed | passed |
| `settings/payment-methods` | en | passed | passed | passed |
| `settings/qr-codes` | ar | passed | passed | passed |
| `settings/qr-codes` | en | passed | passed | passed |
| `settings/receipt` | ar | passed | passed | passed |
| `settings/receipt` | en | passed | passed | passed |
| `settings/taxes` | ar | passed | passed | passed |
| `settings/taxes` | en | passed | passed | passed |
| `settings/units` | ar | passed | passed | passed |
| `settings/units` | en | passed | passed | passed |
| `shifts/1` | ar | passed | passed | passed |
| `shifts/1` | en | passed | passed | passed |
| `tables` | ar | passed | passed | passed |
| `tables` | en | passed | passed | passed |
| `team/roles` | ar | passed | passed | passed |
| `team/roles` | en | passed | passed | passed |
| `team/roles/3/edit` | ar | passed | passed | passed |
| `team/roles/3/edit` | en | passed | passed | passed |
| `team/roles/create` | ar | passed | passed | passed |
| `team/roles/create` | en | passed | passed | passed |
| `team/users` | ar | passed | passed | passed |
| `team/users` | en | passed | passed | passed |
| `team/users/4/edit` | ar | passed | passed | passed |
| `team/users/4/edit` | en | passed | passed | passed |
| `team/users/create` | ar | passed | passed | passed |
| `team/users/create` | en | passed | passed | passed |
| `team/waiter-shifts` | ar | passed | passed | passed |
| `team/waiter-shifts` | en | passed | passed | passed |

## Super Admin
| Screen | Lang | 390 | 768 | 1440 |
|---|---|---|---|---|
| `audit-logs` | ar | **failed** H-14 (H-24 fixed, checked at 1440) | **failed** H-14 (H-24 fixed, checked at 1440) | **failed** H-14 (H-24 fixed, checked at 1440) |
| `audit-logs` | en | not run since the H-24 fix | not run since the H-24 fix | passed (phase 4) |
| `home` | ar | passed | passed | passed |
| `home` | en | passed | passed | passed |
| `insights` | ar | passed | passed | passed |
| `insights` | en | passed | passed | passed |
| `leads` | ar | passed | passed | passed |
| `leads` | en | passed | passed | passed |
| `no-such-page` | ar | passed | passed | passed |
| `no-such-page` | en | passed | passed | passed |
| `plans` | ar | passed | passed | passed |
| `plans` | en | passed | passed | passed |
| `plans/4/edit` | ar | passed | passed | passed |
| `plans/4/edit` | en | passed | passed | passed |
| `plans/create` | ar | passed | passed | passed |
| `plans/create` | en | passed | passed | passed |
| `pos/licences` | ar | passed | passed | passed |
| `pos/licences` | en | passed | passed | passed |
| `pos/licences/1` | ar | passed | passed | passed |
| `pos/licences/1` | en | passed | passed | passed |
| `pos/licences/2` | ar | passed | passed | passed |
| `pos/licences/2` | en | passed | passed | passed |
| `pos/licences/create` | ar | passed | passed | passed |
| `pos/licences/create` | en | passed | passed | passed |
| `pos/licences/new` | ar | passed | passed | passed |
| `pos/licences/new` | en | passed | passed | passed |
| `pos/licences/offline` | ar | passed | passed | passed |
| `pos/licences/offline` | en | passed | passed | passed |
| `restaurants` | ar | passed | passed | passed |
| `restaurants` | en | passed | passed | passed |
| `restaurants/1` | ar | passed | passed | passed |
| `restaurants/1` | en | passed | passed | passed |
| `restaurants/1/edit` | ar | passed | passed | passed |
| `restaurants/1/edit` | en | passed | passed | passed |
| `restaurants/create` | ar | passed | passed | passed |
| `restaurants/create` | en | passed | passed | passed |
| `settings/demo` | ar | passed | passed | passed |
| `settings/demo` | en | passed | passed | passed |
| `settings/faq` | ar | passed | passed | passed |
| `settings/faq` | en | passed | passed | passed |
| `settings/features` | ar | passed | passed | passed |
| `settings/features` | en | passed | passed | passed |
| `settings/hero` | ar | passed | passed | passed |
| `settings/hero` | en | passed | passed | passed |
| `settings/highlights` | ar | passed | passed | passed |
| `settings/highlights` | en | passed | passed | passed |
| `settings/industries` | ar | passed | passed | passed |
| `settings/industries` | en | passed | passed | passed |
| `settings/lead-cta` | ar | passed | passed | passed |
| `settings/lead-cta` | en | passed | passed | passed |
| `settings/seo` | ar | passed | passed | passed |
| `settings/seo` | en | passed | passed | passed |
| `settings/whatsapp` | ar | passed | passed | passed |
| `settings/whatsapp` | en | passed | passed | passed |
| `users` | ar | passed | passed | passed |
| `users` | en | passed | passed | passed |
| `users/3/edit` | ar | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 |
| `users/3/edit` | en | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 | not run (may not edit this user; error shown correctly). Edit form passed in phase 4 with user 8, Arabic 390 |
| `users/create` | ar | passed | passed | passed |
| `users/create` | en | passed | passed | passed |

## Guest menu
`table` = the menu opened from a table link; `bill` = the call-staff window.
| Screen | Lang | 390 | 768 | 1440 |
|---|---|---|---|---|
| `bill` | ar | passed | passed | passed |
| `bill` | en | passed | passed | passed |
| `info` | ar | passed | passed | passed |
| `info` | en | passed | passed | passed |
| `item-options` | ar | passed | passed | passed |
| `item-options` | en | passed | passed | passed |
| `table` | ar | passed | passed | passed |
| `table` | en | passed | passed | passed |

| Other guest screens | Result on this code |
|---|---|
| Item window and call-staff window, 360, Arabic | passed |
| Menu of a restaurant without items, Arabic 390 | passed (H-22 fixed) |
| Order from a table QR, Arabic 390: sending, not confirmed, try again, received | passed: one order, basket emptied only at the end |
| Pickup order, Arabic 390, pressed twice | passed: one order |
| Answer lost, page reloaded, basket changed | passed: guest is told the first order arrived, basket kept |
| Sold-out dish, English 390 | passed: refused with the reason, basket kept |
| Order windows by eye: Arabic 390 and 1440, English 390 and 1440 | passed, except "sending", "refused" and "received" in English 1440, and "refused" in Arabic: not run |
| Tracking, number page | not run (phase 2 passed) |
| Menu list without a table, expired restaurant | not run (phase 2 passed) |
| Review window, till counter QR, branches page, popup | not run |

## Landing
| Screen | Lang | 390 | 768 | 1440 |
|---|---|---|---|---|
| `home` | ar | passed | passed | passed |
| `home` | en | passed | passed | passed |

## Sign-in
| Screen | Lang | 390 | 768 | 1440 |
|---|---|---|---|---|
| `/` | ar | passed | passed | passed |
| `/` | en | passed | passed | passed |

## Roles
| Role | Result on the final code |
|---|---|
| Manager at 390, both languages: Home, insights, Orders, POS orders, Items, item forms, products and areas reports | passed |
| Limited staff at 390, both languages: Home, Orders, POS orders, Items | passed; insights, item forms and reports send them to Home |
| qa-expired: 8 forms opened by link (H-18), Arabic 1440 and English 390 | passed: Save is off in all 8 |
| All four roles at 1440, Arabic | not run (phase 2 passed, except H-18) |

## Dialogs and states
| Test | Result on the final code |
|---|---|
| Failed loading on edit forms (H-11): item, restaurant role, staff, branch, supplier invoice, purchase order (English 390); plan, restaurant, platform user (Arabic 390) | passed: error, no Save; retry loads the record |
| Focus in and out of windows (H-16) | passed: 10 windows at Arabic 390, 3 at English 1440 |
| Field names in messages (H-17) | passed on the table window, Arabic |
| Payment form with invoices (H-09) | passed: Arabic 390, English 768 |
| Record to record: items, staff, role to new role, branches, invoice to new invoice, suppliers | passed: right record, new forms blank, nothing requested twice |
| Filters kept: Orders and supplier invoices after a new address query; Orders after closing details | passed |
| Tab kept from one supplier to another, or after Back; Orders filter after Back | starts again (by design, see H.md) |
| Refunds, before and after, in Home, Orders, products and areas reports | passed: all equal to the hand calculation |
| Refund on a bill with tax | not run |
| Label "before tax and service" (H-20) | passed: list at 390 Arabic and 1440 both; details at 1440 both |
| Sales chart pop-up, 1440, both | passed |
| Receipt preview by eye, receipt language Arabic and English, 390 and 1440 | passed |
| Licence renewal, 1440 | passed; a failed renewal shows no message: **failed** H-26 |

## Till and waiter app
Judged from agent E's pictures only. **blocked** = needs the real app or a printer.

| Subject | Result |
|---|---|
| Start screen: 1024 Arabic and English, 1366, 1920, dark and light, no logo, long name, all warnings | passed by picture |
| Arabic amounts: tables, orders, split payment, refund, sale (1024) | passed by picture |
| Waiter, Arabic, 320 with large text: bill lines, item window | passed by picture |
| Receipts: Arabic 58 and 80 mm, English 58 mm | passed by picture |
| Other pictures in `evidence/pos/` (English sale, orders 1920, receipt screen, open cash-out, other waiter screens, `review-*`) | not run (not looked at) |
| English receipt at 80 mm | not run (no picture) |
| Payment not saved, and bill changed on another till (Arabic 1024, English 1440) | passed by picture |
| H-23 digits, H-25 thousands separator | not run: code changed, but the pictures are older than the fix |
| Paper, real icons, ENTER key, scrolling, the installed Windows and macOS apps, live syncing | blocked |


---

# Phase 1 matrix ("before", kept as it was)

Made by `tools/make-matrix.py` from `ROUTES.md` and the saved checks. "Before" was measured on 29 Dec 2026; each JSON holds its own time (UTC).

How to read a cell: **ok** = no sideways page scroll, no cut control, right language and direction, no reversed number. **small** = visible controls under 44px (dashboard row actions may be 36px on desktop by A's contract). **unprotected** = a code, date or phone that reads right today but has no isolation. "ok" is the script's verdict, not a visual approval; it does not see columns hidden inside a table that scrolls.

Theme: I found no dark theme switch in the dashboard, landing or guest menu code, so each cell is the one light theme. Light and dark apply to the desktop POS (agent E).

**Only the guest menu on port 8080 is the true old code.** The rest is the live tree, already being edited by A and B.

## Guest menu, old code (port 8080), guest
| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| menu list | ar | ok; 41 small | ok; 41 small | ok; 41 small | ok; 16 small | ok; 16 small |
| menu list | en | ok; 41 small | ok; 41 small | ok; 41 small | ok; 16 small | ok; 16 small |
| menu popup | ar | ok; 41 small | ok; 41 small; 26 unprotected | not run | not run | ok; 16 small |
| menu popup | en | not run | not run | not run | not run | not run |
| item dialog | ar | 4 cut; 44 small | 4 cut; 44 small | ok; 44 small | ok; 19 small | ok; 19 small |
| item dialog | en | 4 cut; 44 small | 4 cut; 44 small | ok; 44 small | ok; 19 small | ok; 19 small |
| empty cart | ar | not run | not run | not run | not run | not run |
| empty cart | en | not run | ok; 42 small | not run | not run | not run |

## Guest menu, working tree (port 5275), guest
| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| menu list | ar | ok; 32 small | not run | not run | not run | not run |
| menu list | en | not run | not run | not run | not run | not run |
| item dialog, short | ar | 1 cut; 35 small | not run | not run | not run | not run |
| item dialog, short | en | not run | not run | not run | not run | not run |
| item dialog with options | ar | 4 cut; 36 small | not run | not run | not run | not run |
| item dialog with options | en | not run | not run | not run | not run | not run |
| checkout, order success, tracking | ar | not run | not run | not run | not run | not run |
| checkout, order success, tracking | en | not run | not run | not run | not run | not run |
| table page, bill request, pager | ar | not run | not run | not run | not run | not run |
| table page, bill request, pager | en | not run | not run | not run | not run | not run |

## Sign-in (admin host)
| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| `/login` | ar | not run | ok; 0 small | not run | not run | ok; 0 small |
| `/login` | en | not run | ok; 0 small | not run | not run | not run |

## Landing
| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| `/` | ar | not run | ok; 7 small | ok; 7 small | not run | ok; 13 small |
| `/` | en | not run | ok; 7 small | not run | not run | ok; 13 small |

## Restaurant dashboard, role qa-owner
Where a row names several routes, only the first was opened.

| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| (index) | ar | not run | ok; 8 small | not run | not run | ok; 16 small |
| (index) | en | not run | ok; 8 small | not run | not run | ok; 16 small |
| `insights` | ar | not run | ok; 6 small | not run | not run | ok; 17 small |
| `insights` | en | not run | not run | not run | not run | not run |
| `shifts/:id` | ar | not run | not run | not run | not run | not run |
| `shifts/:id` | en | not run | not run | not run | not run | not run |
| `orders`, `?order=ID` | ar | ok; 25 small; 20 unprotected | ok; 25 small; 20 unprotected | ok; 31 small; 20 unprotected | ok; 41 small; 20 unprotected | not run |
| `orders`, `?order=ID` | en | not run | ok; 25 small | not run | not run | ok; 36 small |
| `pos-orders` | ar | ok; 6 small | ok; 6 small | ok; 7 small | ok; 22 small | ok; 22 small |
| `pos-orders` | en | not run | ok; 6 small | not run | not run | ok; 22 small |
| `tables` | ar | not run | ok; 43 small | not run | not run | ok; 108 small |
| `tables` | en | not run | ok; 43 small | not run | not run | ok; 108 small |
| `items` | ar | ok; 31 small | ok; 30 small | ok; 52 small | ok; 50 small | ok; 105 small |
| `items` | en | not run | ok; 30 small | not run | not run | ok; 105 small |
| `items/create`, `items/:id/edit` | ar | not run | not run | not run | not run | not run |
| `items/create`, `items/:id/edit` | en | not run | not run | not run | not run | not run |
| `categories` | ar | not run | ok; 23 small | not run | not run | ok; 40 small |
| `categories` | en | not run | not run | not run | not run | not run |
| `extras` | ar | not run | not run | not run | not run | not run |
| `extras` | en | not run | not run | not run | not run | not run |
| `menu-popup` | ar | not run | not run | not run | not run | not run |
| `menu-popup` | en | not run | not run | not run | not run | not run |
| `customers` | ar | ok; 3 small | ok; 3 small | ok; 4 small | ok; 13 small | ok; 13 small |
| `customers` | en | not run | ok; 3 small | not run | not run | ok; 13 small |
| `customers/:id` | ar | not run | not run | not run | not run | not run |
| `customers/:id` | en | not run | not run | not run | not run | not run |
| `reviews` | ar | not run | ok; 9 small | not run | not run | ok; 19 small |
| `reviews` | en | not run | not run | not run | not run | not run |
| `reports/products` | ar | not run | not run | not run | not run | not run |
| `reports/products` | en | not run | not run | not run | not run | not run |
| `reports/areas` | ar | not run | not run | not run | not run | not run |
| `reports/areas` | en | not run | not run | not run | not run | not run |
| `inventory/stock` | ar | not run | not run | not run | not run | not run |
| `inventory/stock` | en | not run | not run | not run | not run | not run |
| `inventory/stock/:itemId` | ar | not run | not run | not run | not run | not run |
| `inventory/stock/:itemId` | en | not run | not run | not run | not run | not run |
| `inventory/items` | ar | not run | not run | not run | not run | not run |
| `inventory/items` | en | not run | not run | not run | not run | not run |
| `purchasing/suppliers` | ar | not run | not run | not run | not run | not run |
| `purchasing/suppliers` | en | not run | not run | not run | not run | not run |
| `purchasing/suppliers/:id` | ar | not run | not run | not run | not run | not run |
| `purchasing/suppliers/:id` | en | not run | not run | not run | not run | not run |
| `purchasing/orders` | ar | not run | not run | not run | not run | not run |
| `purchasing/orders` | en | not run | not run | not run | not run | not run |
| `purchasing/orders/new`, `…/:id/edit` | ar | not run | not run | not run | not run | not run |
| `purchasing/orders/new`, `…/:id/edit` | en | not run | not run | not run | not run | not run |
| `purchasing/orders/:id` | ar | not run | not run | not run | not run | not run |
| `purchasing/orders/:id` | en | not run | not run | not run | not run | not run |
| `purchasing/invoices` | ar | not run | not run | not run | not run | not run |
| `purchasing/invoices` | en | not run | not run | not run | not run | not run |
| `purchasing/invoices/new`, `…/:id/edit` | ar | not run | not run | not run | not run | not run |
| `purchasing/invoices/new`, `…/:id/edit` | en | not run | not run | not run | not run | not run |
| `purchasing/invoices/:id` | ar | not run | not run | not run | not run | not run |
| `purchasing/invoices/:id` | en | not run | not run | not run | not run | not run |
| `purchasing/payments` | ar | not run | not run | not run | not run | not run |
| `purchasing/payments` | en | not run | not run | not run | not run | not run |
| `purchasing/payments/new` | ar | not run | not run | not run | not run | not run |
| `purchasing/payments/new` | en | not run | not run | not run | not run | not run |
| `purchasing/payments/:id` | ar | not run | not run | not run | not run | not run |
| `purchasing/payments/:id` | en | not run | not run | not run | not run | not run |
| `team/users` | ar | not run | ok; 3 small | not run | not run | ok; 22 small |
| `team/users` | en | not run | not run | not run | not run | not run |
| `team/users/create`, `…/:id/edit` | ar | not run | not run | not run | not run | not run |
| `team/users/create`, `…/:id/edit` | en | not run | not run | not run | not run | not run |
| `team/roles` | ar | not run | ok; 6 small | not run | not run | ok; 27 small |
| `team/roles` | en | not run | not run | not run | not run | not run |
| `team/roles/create`, `…/:id/edit` | ar | not run | not run | not run | not run | not run |
| `team/roles/create`, `…/:id/edit` | en | not run | not run | not run | not run | not run |
| `team/waiter-shifts` | ar | not run | not run | not run | not run | not run |
| `team/waiter-shifts` | en | not run | not run | not run | not run | not run |
| `settings` | ar | ok; 16 small | ok; 16 small | ok; 17 small | ok; 25 small | ok; 25 small |
| `settings` | en | not run | ok; 16 small | not run | not run | not run |
| `settings/password` | ar | not run | not run | not run | not run | not run |
| `settings/password` | en | not run | not run | not run | not run | not run |
| `settings/branches` | ar | not run | ok; 5 small | not run | not run | ok; 18 small |
| `settings/branches` | en | not run | ok; 5 small | not run | not run | not run |
| `settings/branches/create`, `…/:id/edit` | ar | not run | not run | not run | not run | not run |
| `settings/branches/create`, `…/:id/edit` | en | not run | not run | not run | not run | not run |
| `settings/dining-areas` | ar | not run | not run | not run | not run | not run |
| `settings/dining-areas` | en | not run | not run | not run | not run | not run |
| `settings/qr-codes` | ar | not run | not run | not run | not run | not run |
| `settings/qr-codes` | en | not run | not run | not run | not run | not run |
| `settings/counter-qr` | ar | not run | not run | not run | not run | not run |
| `settings/counter-qr` | en | not run | not run | not run | not run | not run |
| `settings/devices` | ar | not run | ok; 3 small | not run | not run | ok; 14 small |
| `settings/devices` | en | not run | not run | not run | not run | not run |
| `settings/taxes` | ar | not run | ok; 3 small | not run | not run | ok; 14 small |
| `settings/taxes` | en | not run | not run | not run | not run | not run |
| `settings/payment-methods` | ar | not run | not run | not run | not run | not run |
| `settings/payment-methods` | en | not run | not run | not run | not run | not run |
| `settings/receipt` | ar | not run | not run | not run | not run | not run |
| `settings/receipt` | en | not run | not run | not run | not run | not run |
| `settings/units` | ar | not run | not run | not run | not run | not run |
| `settings/units` | en | not run | not run | not run | not run | not run |
| `print/qr` (no menu around it) | ar | not run | not run | not run | not run | not run |
| `print/qr` (no menu around it) | en | not run | not run | not run | not run | not run |

## Restaurant dashboard, other roles
The browser shares one sign-in between all agents, so changing user would sign the others out. API access was checked instead (see H.md).

| Role | Routes | Before | After |
|---|---|---|---|
| `qa-manager` | all dashboard routes above | not run in the browser | |
| `qa-staff` | all dashboard routes above | not run in the browser | |
| `qa-empty` owner | all dashboard routes, and the empty guest menu | not run in the browser | |
| `qa-expired` owner | all dashboard routes (read-only), and the guest menu | not run in the browser | |

## Super Admin
`restaurants` shows a wrong empty state because its API returns 500 (H-01, H-02). `restaurants/:id` was opened, the edit form was not. For the settings row only `hero` was opened.

| Screen | Lang | 360 | 390 | 768 | 1024 | 1440 |
|---|---|---|---|---|---|---|
| `/` | ar | not run | ok; 2 small | not run | not run | ok; 3 small |
| `/` | en | not run | not run | not run | not run | not run |
| `insights` | ar | not run | ok; 4 small; 3 unprotected | not run | not run | ok; 4 small; 3 unprotected |
| `insights` | en | not run | not run | not run | not run | not run |
| `restaurants` | ar | not run | ok; 6 small | not run | not run | not run |
| `restaurants` | en | not run | not run | not run | not run | ok; 7 small |
| `restaurants/create`, `restaurants/:id/edit` | ar | not run | ok; 9 small | not run | not run | ok; 3 small |
| `restaurants/create`, `restaurants/:id/edit` | en | not run | not run | not run | not run | not run |
| `restaurants/:id` | ar | not run | ok; 7 small; 1 unprotected | not run | not run | ok; 7 small; 1 unprotected |
| `restaurants/:id` | en | not run | not run | not run | not run | not run |
| `users`, `users/create`, `users/:id/edit` | ar | not run | ok; 2 small; 1 unprotected | not run | not run | ok; 2 small; 1 unprotected |
| `users`, `users/create`, `users/:id/edit` | en | not run | not run | not run | not run | not run |
| `plans`, `plans/create`, `plans/:id/edit` | ar | not run | ok; 2 small | not run | not run | ok; 10 small |
| `plans`, `plans/create`, `plans/:id/edit` | en | not run | not run | not run | not run | not run |
| `pos/licences` | ar | not run | ok; 2 small | not run | not run | ok; 3 small |
| `pos/licences` | en | not run | not run | not run | not run | not run |
| `pos/licences/new` | ar | not run | not run | not run | not run | not run |
| `pos/licences/new` | en | not run | not run | not run | not run | not run |
| `pos/licences/offline`, `pos/licences/create` | ar | not run | not run | not run | not run | not run |
| `pos/licences/offline`, `pos/licences/create` | en | not run | not run | not run | not run | not run |
| `pos/licences/:id` | ar | not run | not run | not run | not run | not run |
| `pos/licences/:id` | en | not run | not run | not run | not run | not run |
| `leads` | ar | not run | ok; 8 small; 6 unprotected | not run | not run | ok; 8 small; 6 unprotected |
| `leads` | en | not run | not run | not run | not run | ok; 8 small |
| `audit-logs` | ar | not run | ok; 4 small; 5 unprotected | not run | not run | ok; 4 small; 5 unprotected |
| `audit-logs` | en | not run | not run | not run | not run | not run |
| `settings/{seo,hero,whatsapp,highlights,features,industries,demo,faq,lead-cta}` | ar | not run | ok; 2 small | not run | not run | ok; 11 small |
| `settings/{seo,hero,whatsapp,highlights,features,industries,demo,faq,lead-cta}` | en | not run | not run | not run | not run | not run |
| anything else | ar | not run | not run | not run | not run | not run |
| anything else | en | not run | not run | not run | not run | not run |

## Not reached in phase 1
- Every dialog, drawer, confirm, toast and skeleton except the guest popup, item dialog and empty cart.
- Widths 560/561, 760/761, 900/901 and 1023; keyboard only; screen reader order; zoom; text scaling; connection loss.
- Desktop POS, waiter app, kitchen and printed receipts: not reachable with my tools (agents E and F).
