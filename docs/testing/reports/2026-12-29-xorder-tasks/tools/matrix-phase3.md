# Route matrix (agent H): phase 3 route sweep, phase 4 tests

Measured 29 Dec 2026, after all agents stopped editing. Made by `tools/make-matrix.py`.

**passed** = opened in the browser, and the script found no sideways page scroll, wrong direction, reversed number, console error, failed request, request sent twice or blank page. It is **not** an approval by eye. **failed** names the defect in `H.md`. **not run** = not tested on this code, even if it passed in phase 2 (then the text says so). **blocked** = needs something I do not have.
Form routes were opened, not filled in or saved.

**The sweep tables are from phase 3.** They were not repeated after the last fixes (H-23 to H-25, the guest order change), except the audit log at 1440. The tables Roles, Dialogs and states, and Other guest screens are from phase 4, on the final code.

## Restaurant dashboard, qa-owner
{{web}}

## Super Admin
{{admin}}

## Guest menu
`table` = the menu opened from a table link; `bill` = the call-staff window.
{{qamenu}}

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
{{landing}}

## Sign-in
{{login}}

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
