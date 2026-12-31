# QA data (agent H, 2026-12-29, ready 03:04)

Only in the QA SQLite file. Script: `fixtures.php` (its header shows how to run it). Safe to run again: verified by a second run with identical row counts. It refuses any other database. A copy of the database from before is in `/private/tmp/claude-501/s/490000546273/scratchpad/qa-before-fixtures.sqlite`.

## Users (password: `QA_PASSWORD` in `qa/env.sh`)
| Username | Host (port 5280) | What |
|---|---|---|
| `qa-owner` | mahsoub-restaurnt.localhost | owner, everything |
| `qa-manager` | mahsoub-restaurnt.localhost | role "QA Manager": most things; may read staff, not change it; no tills page |
| `qa-staff` | mahsoub-restaurnt.localhost | role "QA Limited": orders, menu (read), tables (read), till |
| `qa-empty` | qa-empty.localhost | owner, trial, empty menu, no branch |
| `qa-expired` | qa-expired.localhost | owner, subscription ended 10 days ago (reads work; a write is refused with 403 `subscription_inactive`: verified) |
| Super Admin | admin.localhost | as seeded |

Checked over the API: owner reads all lists (200); manager is refused tills (403); limited is refused customers, stats, staff, roles, bills, reviews, tills (403).

## Restaurant `mahsoub-restaurnt`
- Plan "QA All Features" (all 15 features, including till, purchasing and guest paging). `ordering_mode` changed from `whatsapp` to `system` on the first run only; change it back in the dashboard if you need WhatsApp.
- Branches: 1 QAMAIN (Maadi); 2 QALONG (Fifth Settlement التجمع الخامس – Cairo Festival City Mall, Ground Floor, Gate 7 beside the Food Court).
- 3 areas, 18 tables, one inactive, one with a long mixed label. Guest table page: `http://mahsoub-restaurnt.localhost:5275/menu/` with the table's token. T1 (free when made; found occupied at 03:09, not by the fixtures) = `L9JXDRG6L2`, T2 (open bill) = `9BE7D4FXWH`.
- 4 customers (one very long mixed name), 3 with an address.
- Category "QA Edge cases": long name with photo, discounted, no photo, unavailable, discounted + no photo + unavailable, price 0, and "Kofta by weight" with 3 required sizes and 5 optional extras (tall item dialog).
- 41 orders. Guest orders: 2 PENDING (WhatsApp), 4 NEW (delivery, pickup, dine-in T2, waiter T5), completed and cancelled ones going back 24 days (enough for page 2). Search their note: `QA-…`.
- Till "QA Till 1" (claimed), shift 1 closed 10.00 short, shift 2 open; 7 till sales: cash, card, split, discounted, one unpaid, one part paid, one with a 50.00 refund. "QA Till 2" is waiting for a pairing code.
- 1 open bill request (T2), 3 reviews. 6 leads, one per status.

## How it was made, and limits
Till, shifts, sales, payments, refund, roles and plan features go through the real services. Guest and waiter orders are written with the models in the shape the public intake writes; they did not pass through the public endpoint, so they carry **no tax or service split** and prove nothing about intake. Bill request and reviews are written with the models.
Not made: no tax or service rules, no combos, popup cards. Photos are remote (images.unsplash.com), so they need internet.
Times are relative to the run; after midnight "today" on the dashboard changes.

## Side effects other agents should know
- `mahsoub-restaurnt` changed from WhatsApp ordering to **system ordering** and moved to the plan "QA All Features".
- Open bills on T2 and T5 were written directly. `PosTableCheckService::check()` reads both correctly (verified); paying them was not tried. Start till and waiter flows from a free table.
- Sign-in over the API needs `restaurant` = the slug. `qa-empty` and `qa-expired` sign-in: verified.

## Added in phase 2
- `fixtures-purchasing.py` (over the API; `source` the QA env first; safe to run again): suppliers 4, 5, 6; stock items 4, 5, 6 with 6 movements; purchase orders 5 (received), 6 (part received), 7 (draft, branch 2), 8 (cancelled); invoices 1 to 3; payments 1 and 2. Open invoices: supplier 4 with branch 1, supplier 5 with branch 2.
- `fixtures-licence.php` (tinker, like `fixtures.php`): LIC-2026-0001 (cloud) and LIC-2026-0002 (offline, ends in 9 days). Signed with a throwaway key made in the script, so **no till will accept them**.
