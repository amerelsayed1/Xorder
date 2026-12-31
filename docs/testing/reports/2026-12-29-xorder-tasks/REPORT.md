# XOrder review and implementation: final report
29 December 2026 · branch `feat/floor-sections-timers` · on `e8df7abc` plus uncommitted work (258 tracked files changed, plus new files). **Nothing is committed, pushed or deployed.** The changes sit together with work that was already uncommitted before this task.

Agents worked in one checkout with separate file ownership, not in separate worktrees.

## 1. Result
| Asked for | State |
|---|---|
| Start screen | Done, checked by tests and pictures. The real Windows and macOS apps were not opened |
| Familiar wording, Arabic direction, alignment | Done on the web. Till and waiter app checked by tests and pictures |
| Image crop with accurate previews | Done. 22 of 24 preview and published pairs match; the other 2 (two-photo offer strip) show the guest a little more than the preview |
| Operational findings | 23 reported, then XORD-180 and XORD-184. 9 fixed on your go; section 5 lists the open ones |

No known P1 from the screen checks. No P1 from this report is still open.

## 2. Tests on the final code
| Check | Command | Result |
|---|---|---|
| Server | `vendor/bin/phpunit`, all files, 4 parts, SQLite | 1,859 passed |
| Web | `vitest run` | 366 passed, 41 files |
| Web build | `pnpm build` | 3 of 3 |
| Till, offline and cloud, waiter app | `apps/xorder-pos/scripts/check.sh`, local PostgreSQL and SQLite | all stages exit 0, run in parallel lanes: 7,114 passed (shared till 3,457 + 1,206 on PostgreSQL, offline app 874 + 6, cloud app 340 + 218, waiter link 37, waiter app 72, SQLite 441 + 463), 34 skipped |
| Harness | `scripts/harness/verify.sh` | **fails**: 450 broken document links from an earlier move of the till's files, not from this work |

There is no web lint command and no automated browser suite in the project. The server was not tested on PostgreSQL.

## 3. Routes
Every address: [MATRIX.md](MATRIX.md). 55 dashboard and 31 Super Admin addresses, landing, sign-in and the table menu, Arabic and English, at 390, 768 and 1440: no sideways scrolling, wrong direction, reversed number, blank page or request sent twice. "Passed" there is a script's result; about 15 dashboard views were also looked at by eye. That sweep came before the last small fixes and was not repeated.

Other widths in the brief (360, 560/561, 760/761, 900/901, 1023/1024) were used on the guest menu and landing page, not on the dashboards.

## 4. What changed
- **Till start screen:** logo, name and sign-in centred; the old mark, divider, branch card and help text are gone; warnings stay. Pictures: `evidence/pos/before`, `evidence/pos/after`. Details: [E.md](E.md).
- **Web layout and Arabic:** [A.md](A.md), [B.md](B.md), [C.md](C.md). Pairs named `…-before` and `…-after` in `evidence/final`.
- **Images:** [D.md](D.md); pairs in `evidence/crop`.
- **Your decisions, built:** ج.م on Arabic screens, receipts and the landing page; "Sales today" is completed orders minus refunds on Home and Orders; open table totals say "before tax and service"; reports subtract refunds. Refund figures matched a hand calculation on all four pages ([H.md](H.md)).
- **Edit forms** no longer open blank with Save active when loading fails.
- **Guest orders** (XORD-155, 156): one order after a retry, and "received" only when it is. `docs/features/diner-order-safe-send/`. **Adds a database column.**
- **Card payments on the till** (XORD-157, 158): `docs/features/till-payment-not-lost/`. Pictures: `evidence/pos/payment`.
- **Open bills on the till** (XORD-180): a bill changed on another device updates itself, and an old copy cannot be paid. Both tills. `docs/features/till-open-bill-follows-table/`.
- **Two employees on one order** (XORD-159): an old screen cannot undo a colleague's decision, and the Orders page stays current. `docs/features/order-changed-elsewhere/`.
- **Change table** (XORD-160): moves an order already sent, with its bill and the guests' phones. Server first, then tills. `docs/features/table-move/`.
- **Close table** (XORD-184): the server only closes the bill and version the request names. No current screen has this button.
- **Waiter notes** (XORD-161): a note, quantity, removal or guest count saved while another change is sending now waits its turn; if it cannot be saved, the waiter is shown exactly what was lost. `docs/features/waiter-app/`. Pictures: `evidence/pos/waiter-notes`.
- **Last fixes after H's final pass**, proven by tests, not looked at again in the browser: a failed licence renewal now says so (H-26); the audit log shows renewal dates (H-27) and counts order lines instead of printing code (H-28).

## 5. Open problems
All are in `docs/qa/XORDER_QA_FINDINGS.md`. Route, role, expected and actual, and how to reproduce: [F.md](F.md) and [G.md](G.md).

| Priority | Number | Problem | Owner |
|---|---|---|---|
| P2 | XORD-162 | Pickup and delivery: a price raised after the menu opened is charged without a word | Server, menu |
| P2 | XORD-163 | The server accepts a delivery with no phone or address | Server |
| P2 | XORD-164 | A refund after the shift closed changes its report but not its expected cash | Server |
| P2 | XORD-165 | Cash can be refunded on a sale nobody paid | Server |
| P2 | XORD-166 | A paid till sale can be cancelled from the dashboard and keeps its money | Server |
| P2 | XORD-167 | Finishing a table from the dashboard completes an unpaid bill, with no record of who did it | Server |
| P2 | XORD-188 | The dashboard can cancel, with no warning, an online order the till accepted | Server, dashboard |
| P2 | XORD-189 | Paying or voiding a table while a round is being sent can make one of the two fail on PostgreSQL | Server |
| P2 | XORD-190 | A restaurant without a till cannot finish a table order | Owner decision, dashboard |
| P2 | XORD-168 to 172 | Table timers, guest count, bill request and "changed elsewhere" on the floor and waiter app | Till, waiter app |
| P3 | XORD-173 to 177 | Reused payment key, waste sent twice, slow waiter sign-out, English section names, dropped landing fields | Mixed |
| P3 | XORD-179 | The guest menu forgets the chosen language after a reload | Menu |
| P3 | H-14 (XORD-091) | Audit log sentences stay in English on Arabic screens | Server |

Also known and not fixed: a till restart before a payment saves loses it (XORD-106).

## 6. Decisions for you
**Money and orders**
1. Pickup and delivery orders from the menu carry no tax or service on the server, while the same dish at a table does (40.00 and 45.60 with a 14% test tax). It is written that way on purpose. Right for your restaurants? (XORD-178)
2. May the dashboard close an unpaid table when the restaurant uses a till?
3. Should the till save a payment attempt to disk, so a restart cannot lose it? Recommended; it also closes XORD-106.
4. Separate bills and merging tables are not built. Needed?
5. Selling does not reduce stock, and there is no low-stock level. Expected?

**Operations**
6. What should "sent to kitchen" do and say? There is no kitchen screen.
7. Which table stages do you want, who may move a table, and what does a waiter handover show?
8. The waiter app has no language button. Add one?
9. Leads: add follow-up date, owner and lost reason first?
10. Renewal reminders go out only on day 7 and day 1. Send a missed one later?

**Images and pages**
11. A wide logo is saved inside a square, so it looks smaller on tills. Keep?
12. Category photos and landing "Features" photos are never shown to guests. Show them, or remove the upload?
13. Keep the original photo for later re-cropping? ([proposal](IMAGE_ORIGINALS_PROPOSAL.md))
14. The landing page says nothing on hardware, offline use or a free trial. What is true?

**Wording and small design choices**
15. المنيو or القائمة; خطة or الباقات; الفاتورة or الإيصال; سفري or استلام.
16. Save or Cancel first; the blue Super Admin settings theme; warnings above the till's sign-in button; "Powered by" at 1024; a message when someone opens a page they may not see; Escape closing a half-filled form.

## 7. Not tested
- Server on PostgreSQL, including the new column.
- A real till with the network cut, a real card machine, Windows, paper printing.
- A real phone or tablet, Safari, pinch zoom, a screen reader.
- WhatsApp menus and the "refused" window in Arabic, in a browser. A refund on a bill with tax.
- Till pictures for the 7-day label and the waiter app's thousands comma: tests only.
- Till back office, manager roles on the till, till setup.
- Demo flows, plan behaviour across several devices, and long offline periods.

## 8. Before release
1. Review and commit: the branch holds this work and earlier uncommitted work together.
2. Run `/release-check`. A push of the cloud app to `main` deploys to production and runs the new migration.
3. Cloud and till can go out in any order.
