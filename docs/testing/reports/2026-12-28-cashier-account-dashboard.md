# Cashier account: dashboard and API permissions — 2026-12-28

Scope: create a cashier in the real dashboard, then test what the account can and cannot do. Throwaway local copy: real API and dashboard, temporary SQLite file, two seeded test restaurants. Source: `feat/floor-sections-timers` at `e8df7abc` plus other sessions' uncommitted work (the "Quick roles" block in `RoleForm.vue`, and `PosOrderService.php`). Production was not touched. No application code was changed.

Complements `2026-12-28-cashier-simulation.md`, which drove the real till but signed in as the owner. The findings below came from scripted requests; C1 was then **repeated on the real till** the same day (see "C1 on the real till").

Role used: Quick role "Cashier" = `menu.view`, `customers.view`, `customers.create`, `pos.operate`, `pos.shift_open`, `pos.shift_close`, `pos.reprint`.

## Findings
| ID | Severity | Finding | Evidence |
|---|---|---|---|
| C1 | High (money) | A counter sale with a manager-approved discount or price change, and any manager-approved refund or cash movement, is refused by the cloud when the cashier's role lacks the permission. The till treats that refusal as "try later", so the record is never accepted, and a shift close waits for its sales. | Run: discount, price override, refund, cash movement → 403 `POS_CAPABILITY_MISSING`; the refund was refused even with the owner in `authorized_by_user_id`. **Confirmed on the real till for the discount and the refund** (below). Read in the code: the till sends `served_by` / `refunded_by` / `user_id` as the acting person (`outbox_drain.dart:631,1355,1329`) and defers this code (`:327-339`). Tables already work: the approver is sent as the actor (`platform_parked_store.dart:1303-1312`), and that call returned 200. Closes and cash movements were already noted in `docs/features/pos-shifts/BEHAVIORAL_ANALYSIS.md` D; sales and refunds are new here. |
| C2 | High (access) | "Add user" preselects **Admin** (full access). Someone adding a cashier who does not change the role gives them everything. **Fixed later the same day, uncommitted.** | Seen on screen. `StaffForm.vue` takes `roles[0]`; `RoleController::index` sorts system roles first, and every provisioned restaurant has the system Admin role. |
| C3 | Medium | At the plan's staff limit, pressing "Add user" shows nothing. **Fixed later the same day, uncommitted.** | Seen on screen; the API answers 422 "Your plan allows up to 1 staff accounts…", but `StaffForm.vue` `submit()` shows only field errors. |
| C4 | Medium (money) | A cashier can close another person's shift, the owner's included, with any count, once that till is revoked. | Direct API call as the cashier: 200, counted 0, variance −500.00. The dashboard offers no way there (the shift page needs `analytics.view`). The route is gated only by `pos.shift_close` (`routes/api.php:799`); a till still in service is refused. |
| C5 | Low (privacy) | The customer page shows recent orders and total spent without `orders.view`. | Seen on screen; `CustomerController::show`. |
| C6 | Low | The API's "role in use" message is raw text: `{1} 1 staff member…\|[2,*]…`. Whether the dashboard ever displays it was not checked. | `RoleController.php:106` uses `__()` instead of `trans_choice()`. |
| C7 | Low | "Restaurant settings" is offered to a cashier but opens only Change password. | Seen on screen. |

## C1 on the real till
Real till app (elmenzlawy, one till, local Docker server and PostgreSQL), signed in as a test cashier with the seven permissions above, 28 Dec 2026, 18:05-18:11 local. The till was already running from an earlier `flutter run`, so its build may not match the current tree exactly.

| Step | Till | Cloud (web server log) |
|---|---|---|
| Open shift, float 500 | Opened | `POST /shifts` 201 |
| Takeaway sale, 60, cash | Paid, numbered MAIN-2026-000019 | `POST /orders` 201 |
| Takeaway sale, 50 less 10% = 45, cash | Asked for a supervisor; approved ("both names are recorded"); paid; receipt says provisional, waiting to be sent | `POST /orders` 403, five times in nine minutes |
| Refund of the 60 sale, cash | Asked for a supervisor; approved; sale shows fully refunded | `POST /refunds` 403, three times in eight minutes |

Afterwards the cloud held one new order (60, COMPLETED), no refund and the open shift. The till showed 45 of sales; the cloud had 60. Nothing on the till said that a permission was the cause. The log gives the status, not the error code; `POS_CAPABILITY_MISSING` is taken from the scripted run and the code. A plain sale on the same route was accepted a minute earlier.

**Cause confirmed, 18:22 local.** The test cashier's account was given a role holding both permissions and the till synced: the same sale and refund were accepted at once (201 each), the sale as MAIN-2026-000020 and the refund naming both people. The account was then put back on the Cashier role. Fix plan: `docs/features/pos-supervisor-approvals/`.

**Clean-up, 18:27 local.** The shift was closed on the till with 545 counted against 545 expected; the cloud accepted the close (200, variance 0). Both test accounts were then suspended. The two test sales, the refund and the closed shift remain in the local elmenzlawy data.

- Unexplained: the till's counter said 1 waiting while two records were being refused.
- Not shown: that the records would wait for ever (only these retries were seen). Not run on the till: price change, cash movement, and closing the shift while the records were still waiting.
- Suspending the cashier or the supervisor before the records are accepted should turn the answer into 422 `VALIDATION_FAILED` ("Unknown user"), which the till holds instead of retrying. Read in the code, not run.

## Passed
| Area | Result |
|---|---|
| Creating the role and user | 7 permissions saved; empty, invalid and taken usernames refused with a message; missing role and another restaurant's role refused; password shown once |
| Dashboard API | All 176 calls outside the role → 403, no table changed (stand-in records were added so that "not found" could not hide a missing check) |
| Dashboard pages | Only Menu, Customers and Settings in the sidebar; 45 forbidden addresses return to home; no add or edit buttons on the item list; popup switch disabled |
| Own account | Cannot change own role or permissions, or the owner's PIN; can set own 4-digit PIN |
| Other restaurant | Customer, item, category and PIN → 404; sign-in there → 401; its branch, customer and staff refused on a sale |
| Selling | Sale, new customer, open and close own shift, table round and settle: accepted. Item discount, order discount, price override, refund, void, cash movement, table discount, table void: 403. A lower price sent by the client was ignored |
| Lifecycle | Role change applies to an open session; suspend and delete end access at once; reset kills the old session and password; expired subscription is read-only |
| Language and size | Arabic right-to-left at 375 px: home and item list, no sideways scroll |

## Notes
- Reactivating a suspended person revives their old session unless the password is reset.
- With no named person, the API skips personal permission checks (documented v1 relaxation): a refund sent that way was accepted.
- A custom item at any price was accepted from the cashier on a counter sale. The till asks for `price.override` first (`open_item_dialog.dart`), but the API does not repeat the check there.

## Not tested
On the real till: price change, cash movement and shift close for C1; PostgreSQL beyond the C1 till run; a real phone; dark theme; the waiter handheld; reprint; changing the password from the cashier's own page; the custom item on a table (the calls failed for other reasons). No automated tests were run or added.
