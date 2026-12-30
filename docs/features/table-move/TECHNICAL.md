# Technical plan: Change table on the cloud till (XORD-160)

**Status:** both parts approved by the owner on 2026-12-29 ("Build the real move") and built. Nothing committed. **Source checked:** `e8df7abc` plus uncommitted work, by reading.
**Finding:** F-9 in `docs/testing/reports/2026-12-29-xorder-tasks/F.md`.

## 1. Cause
"Change table" lets go of the old table on the till only (`TicketController.moveTo` → `release` → `PlatformParkedStore.remove`). The platform is never told, and it has no route for it: the till's table routes are check, ops, settle, void and round-checked (`apps/api/routes/api.php:973-978`). The platform keeps the order on the old table, refuses the save on the new one, and the next read puts the order back. "Sell without a table" from the same screen lets go in the same way.

The Offline till is not affected by XORD-160: its tables are in its own database. An order with nothing sent moves correctly on both tills today.

## 2. Part A: the till never pretends to move a sent order (till only, no contract)
- Cloud till, table order with a sent round: "Change table" and "Sell without a table" are refused before anything is let go, and the message says why.
- Nothing changes for the Offline till or for orders with nothing sent.
- Still needed after part B: with no connection, or on a platform without the new call.

## 3. Part B: a real move (server and till)
`POST /api/pos/tables/{table}/move` with `to_table_id`, `base_version`, `visit_id`, `client_op_id`, `acting_user_id`. Additive; **no migration**.

In one transaction, with both tables locked in id order and then the visit:
1. Same guards as the other table calls: device's branch for **both** tables, `table_management`, `pos.operate`, open shift.
2. Out-of-date version or another visit: `409 CHECK_CHANGED` / `VISIT_CLOSED` with the current check, as today.
3. The new table has an order, a draft or a waiting order: `409 TABLE_TAKEN`. Nothing moves. Merging two bills is not part of this.
4. The new table was only scanned (open visit, nothing on it): those phones join the moved visit and the empty visit closes.
5. `table_id` and `dining_area_id` move on the visit; `table_id` and `dining_area_id` on its open and waiting orders, open bill requests and phone sessions. Closed orders keep their table. Version goes up by one; an audit entry names who moved it and from where.
6. The same `client_op_id` again answers as done (`pos_table_ops`), so a lost answer is safe to retry.

**Guests' phones** keep working on the moved bill. Someone who scans the old table's code again starts a new, empty table there.

The till calls it when the order has a sent round, nothing is queued and the bill is up to date; it then opens the bill on the new table with items, rounds, discounts and guest count kept.

**Tests:** server: move with rounds, draft, discount, waiting order and bill request; taken table; scanned-only table; stale version; other branch and other restaurant; missing permission; repeat; pay after the move; reports by area. Till: move, then pay; taken; lost answer; no connection; older platform (404).

**Rollout:** server first, then tills. An older till never calls it; a newer till on an older server falls back to part A.

**Risk:** PostgreSQL row locks cannot be proven on the SQLite test suite; the lock order is reviewed by reading.

## 4. Not included
Moving from the waiter app, merging or splitting tables, and F-8 (Offline till: the order is on no table until the next save, and the guest count changes).

## 5. As built
- Server: `PosTableCheckService::move`, `TableVisitService::moveTo`, `Pos\TableCheckController::move`. A diner's order (`PublicOrderController`) and bill request (`PublicBillRequestController`) lock the visit and read the phone's table again, so one sent during a move lands at the new table. A waiter or till edit waiting for the lock is refused if the visit has left the table.
- The two table rows are locked `FOR NO KEY UPDATE`: `FOR UPDATE` could deadlock with an order being inserted at either table.
- Till: `TableMover` (`domain/repositories/table_mover.dart`), implemented by `PlatformParkedStore.moveTable`; `OpenTicketsController.heldElsewhere` / `move`; `TicketController.moveTo` returns a `TableMove`; messages in `router.dart`.
- Queued edits go first. If they cannot land the table does not move; if one is refused, the cashier sees the real bill first.
- A lost answer is asked once more under the same `client_op_id`. If that is lost too, the till says it does not know and names both tables.
- The move is never queued for later.

## 6. Plan: XORD-197 (proposed), an unsent order saved on its table cannot be saved after "Change table"

Status: **approved and built 2026-12-30, uncommitted** · Specification: `docs/harness/investigations/till-send-refused-after-moving-unsent-saved-order.md` · Verified against: `d623f585` + uncommitted work

**Root cause re-checked on the current tree.** `PlatformParkedStore._ticketVisit` (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:270`) is set on a successful save (`:862-864`) and never cleared. `TicketController._moveTo` moves an unsent order with `release` + `attachTable` (`packages/shared_module/lib/app/providers.dart:2413-2415`); `release` → `settle` → store `remove` (`:1316-1389`) leaves the entry, and the next `save` at the new table is refused by the visit guard (`:781-785`). Still true.

**Change (cloud till only, one file).** In `PlatformParkedStore.remove`, on the seated path after the `outdatedVersion` early return, forget the ticket's visit: `_ticketVisit.remove(transactionId)`. The ticket then seats at the new table like a new one and gets that table's visit on its first save.

**Why this is safe for the other callers of `remove`** (all through `OpenTicketsController.settle`):
- Paid (`payment_screen.dart:508`) and voided or discarded (`sale_screen.dart:286`): the ticket is finished; nothing reads its visit afterwards. The void's own visit check (`:374`) runs before `remove`.
- "Sell without a table" from Change table (`router.dart:502`): the ticket becomes table-less and is kept by the local store, which has no visits.
- An outdated copy returns before the new line, so the guard still protects a table another device changed.
- `_ticket` (`:2135-2152`) looks a visit up to reuse a sale id. An emptied old table yields no ticket (`lines.isEmpty`), so nothing looks the forgotten visit up.

**Not changed:** the visit and version guards, `moveTable` (sent orders, POS-BE-040), the shared module, the server, any schema or contract.

**Tests (same stage), in `apps/xorder_pos_cloud/test/data/platform_table_move_test.dart`:**
1. Save an unsent order on a table, move it, save again: `parked`, and the platform has it on the new table (the regression; fails today).
2. The same, then send the round and pay through `PlatformSettlingOrders` at the new table.
3. The same with the floor refreshed between the move and the save.
4. Guard kept: a ticket whose table was closed and seated again by other guests is still refused.

**Verification.** `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter analyze && flutter test test/data/platform_table_move_test.dart`, then the cloud app suite and `packages/shared_module` `test/features/change_table_test.dart`. **Blocked in place:** `packages/shared_module` does not compile (unfinished, uncommitted tender-account-links: six errors). Until that is finished, tests can only run in a scratch copy with placeholders, and `scripts/check.sh` cannot run at all. A hand check on the till (save, move, send, pay) is listed for a person or a driven run.

**Domain lens.** Restaurants and cafés with table service on the Cloud till. No effect on counter-only venues, food trucks, cloud kitchens or the Offline till.

**Rollout and rollback.** Till only; no server change, no migration, any order. Rollback: remove the one line.

**Approvals needed.** Owner's go to implement. Mixed with uncommitted work: `platform_parked_store.dart` and the test file already carry uncommitted XORD-160/XORD-180 changes.

**Open questions.** Whether the old table still looks busy on the real server after its unsent items are taken off (report section 9); if it does, that is XORD-193's ground and not part of this fix.

**As built (2026-12-30).** The one line, as planned. Tests differ from the plan in two places: paying is covered by its first step (`PlatformParkedStore.sendAll` at the new table, where the payment was refused), not by a full `PlatformSettlingOrders` settle; and the "guard kept" case is an order moved onto a table other guests took meanwhile. Results: `TEST_REPORT.md`.
