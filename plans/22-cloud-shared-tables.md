# Plan 22 — Cloud tables: waiter and cashier on one server

**Status:** all decisions answered (D1–D5, 2026-11-29); contract APPROVED; void fix, security fixes and a real-UI offline run before release · **Written:** 2026-11-24 · **Requirement (owner, 2026-11-24):** in cloud mode the waiter app and the cashier till use the same server endpoint, so a change by one shows on the other. One database for open tables.

## 1. What is true today (verified this session)

| Fact | Evidence |
|---|---|
| The cloud waiter app talks to the platform: `/api/pos/waiter/{slug}/v1` (hello, sign-in, menu, floor, check, ops incl. `send`). | Called live on the local stack: T1 got 2 hummus + 2 kofta, total 154.49 (service 12% + VAT 14% on subtotal+service, correct). |
| The platform stores that as a table visit and an order (`ORD-4`, source `waiter`, table T1, status NEW) and the dashboard lists it. | Dashboard `/api/dashboard/orders`. |
| The cloud till keeps its own tables and open checks in its encrypted SQLite file, and says so on screen. It only talks to the platform to bootstrap, push finished sales, shifts, cash movements and heartbeat. | Cashier floor shows "this device keeps its own tables… other devices don't see them"; `/api/pos/*` calls in `apps/xorder_pos_cloud/lib/data/cloud/`. |
| Result: the waiter shows T1 and T3 busy (154.49 and 111.08), the cashier shows all 16 tables free. | Waiter wire `floor` vs the desktop floor screenshot. |
| There is no channel from platform to till for open tables. The incoming feed (POS-BE-033, `GET /api/pos/incoming`) is PROPOSED, not deployed, and covers online orders and table requests, not waiter rounds. | `docs/coordination/BACKEND_TO_POS.md` POS-BE-033. |
| Cloud tills are single and independent by an earlier owner decision ("every cloud till is a till of its own", Q8). This requirement reverses that for **tables and open checks**. | `apps/xorder_pos_cloud/lib/wiring.dart`. |

## 2. Goal

In cloud mode there is **one set of open table checks**, held by the platform. The waiter app and every cashier till read and change that same set. A round sent from the phone appears on the cashier within seconds; payment at the till closes the same check the waiter sees.

## 3. Target design

**The platform is the source of truth for open table checks.** The till stops keeping dine-in table checks only locally in cloud mode.

1. **Till-facing table API (platform).** Reuse the waiter wire's engine so there is one set of rules (versions, `CHECK_CHANGED`, pricing by the server): a device-token (`pos.device`) group, for example `GET /api/pos/floor`, `GET /api/pos/tables/{id}/check`, `POST /api/pos/tables/{id}/ops`, plus settle: `POST /api/pos/tables/{id}/settle` (or `POST /api/pos/orders` carrying `table_visit_id`) that records payment and closes the visit in one transaction, idempotent on the ticket id.
2. **Live updates.** Short poll first (2–3 s, `ETag` / `If-None-Match` like bootstrap); push (SSE or the incoming feed) later.
3. **Till (cloud app).** A platform-backed table repository behind the existing `domain/repositories` seam, bound in the cloud app's `wiring.dart`. Floor, check and payment screens stay unchanged; only the implementation behind the seam changes. Counter, takeaway and delivery orders stay local unless decided otherwise.
4. **Waiter cloud flavor.** Already speaks the platform; it keeps working and now sees the till's changes.
5. **Offline.** See decision D1. Whatever is chosen, the till must not brick (resilience rule in `.claude/rules/pos-flutter.md`).

## 4. Work breakdown (proposed, in order)

| # | Work | Where | Size |
|---|---|---|---|
| 1 | **DONE (draft 2026-11-24):** contract `POS-BE-034` in `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md` (till-facing floor / check / ops / settle, idempotency, offline replay, errors). Needs the owner's go (D2, D4, D5) before building. | `docs/coordination/` | S |
| 2 | **DONE locally 2026-11-24 (not deployed):** `PosTableCheckService` + `Pos\TableCheckController`, `pos_table_ops` migration, `PosTableChecksTest` 10; gaps: split pay, conflict-merge replay, `pos.void` on sent lines. Original scope: Platform: expose the waiter service to device-token tills, add settle-with-visit, tests (happy path, validation, authorization, cross-tenant 404, idempotent retry). | `apps/xorder-cloud/apps/api` | L |
| 3 | **STARTED:** `PosCloudApi` floor/check/ops/settle methods and the `ParkedStore` seam (`parkedStoreProvider`) are in; no behaviour change. **Update 2026-11-25:** platform check lines now carry `unit_price_minor` and draft `modifier_ids` (blocker a fixed; `PosTableChecksTest` 11); `PlatformParkedStore` (read, diff-to-ops save, 409→`ParkedTicketChanged`) built in `apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart` with 9 tests, **Update 2026-11-25 (later): settle path built and bound** — `PlatformSettlingOrders` (settle on the platform, then record locally; 409 → `CheckChangedElsewhere`; offline refuses and restores the ticket), `ordersDecoratorProvider` hook, store and wrapper bound in the cloud `wiring.dart`; platform replays the till's later `POST /orders` for a table-settled sale (`PosTableChecksTest` 12). **Verified 2026-11-25 on the local stack, through the real cloud till UI:** waiter round on T3 shows busy on the till floor (45.96, same totals); till adds Muhalabia and sends (round reaches the platform and the waiter); till pays cash 68.95 → `settle` 201, receipt, later `POST /orders` replayed 200, waiter floor T3 free. Two defects found and fixed in the run: a sent round was not saved until the cashier left the table (`_sendRound` now parks a seated ticket), and the floor ETag was never matched behind nginx gzip (weak `W/` tag; controller now tolerant, needs a platform rebuild to take effect locally). **Update 2026-11-25 (offline queue, step 5):** `PlatformParkedStore` keeps edits made while the platform is unreachable as an op log (`client_op_id` minted once, edits to a not-yet-sent line folded into its `add`), persists it per business in `table_ops_queue_<business>.json` (`platform_ops_queue.dart`), shows it on the floor immediately, and replays it on the next refresh: 409 `CHECK_CHANGED` rebases onto the newer check, 4xx refusals are dropped and counted (cashier sees a dismissible notice), `SHIFT_REQUIRED`/5xx/401/403 keep the queue. Floor shows an offline line, the waiting count and the refused count (`tableSyncProvider`). Unit-tested (cloud app 152 passed, shared_module app/features/data/domain 2,424 passed); **not yet driven through the real till UI with the network cut.** **Still open:** settle while offline (refused, ticket restored), void of a queued send, void of a platform table (local waste record only, check stays open), split/partial payment, end-to-end phone→cashier→pay→free run. **Blockers found:** (a) the check's lines carry modifier *names* only, the till recomputes totals from modifier ids, so the platform check must also return `modifier_ids` and `unit_price_minor` (additive); (b) `save(ticket)` must be translated to ops by diffing against the last platform check; (c) settle must replace the local `submit` for table tickets. Original scope: Till: platform-backed table repository + poll; map `CHECK_CHANGED`, offline and error states into the existing UI. | `apps/xorder_pos_cloud`, `packages/shared_module` | L |
| 4 | Till: payment on a platform check closes the visit once (no double settle from two devices). | same | M |
| 5 | **BUILT 2026-11-25 (unit-tested, not driven in the UI):** offline behaviour per D1, including a visible "offline" badge. | same | M–L |
| 6 | End-to-end test: phone adds a round, cashier sees it, cashier pays, phone floor shows the table free. | cloud integration test + manual | M |
| 7 | Docs: `CLAUDE.md` cloud-till line, contract table, this plan's status. | docs | S |

## 5. Acceptance criteria

- A round sent from the waiter appears on the cashier floor (table busy, same lines and total) within 3 s, and the reverse.
- Two devices editing one table: the second gets `CHECK_CHANGED` with the current check, never a silent overwrite.
- Paying a table at the till closes the visit; the waiter floor shows it free; it cannot be paid twice.
- Totals are identical on both screens (server prices; money stays integer minor units).
- With the platform unreachable the till still opens, shows what it last knew, and does not lose or duplicate a sale (per D1).
- Full test suites green on both repos; platform feature tests as above.

## 6. Risks

- **Offline-first conflict.** The cloud till is built to sell with no internet; moving open checks to the server weakens that unless D1 is handled well.
- **Latency on a busy counter.** Every tap that edits a check becomes a network call; needs optimistic local state and a clear sync indicator.
- **Reverses an owner decision** (Q8, one till per cloud database) for tables; sales, shifts and cash drawers stay per till. Confirm that is intended.
- **Scope.** This is a platform change plus a till change plus a contract; it should not start until the contract is agreed.
- **Counter / takeaway orders** are outside the requirement as stated; decide whether they share the server too (D3).

## 7. Decisions needed (owner)

- **D1 Offline behaviour — ANSWERED 2026-11-24: offline-first queue (b), built after a working online version.** Options were: (a) tables need internet (simplest; the till is read-only for tables when offline), or (b) offline-first with a local queue: ops are saved with their base version and replayed on reconnect, rounds merge because they only append, edits to the same line surface as a conflict. Recommendation: (b), built after a working online version.
- **D2 — ANSWERED 2026-11-29: any till with an open shift** may close (pay) any table check.
- **D3 — ANSWERED 2026-11-24: table checks only.** Counter, takeaway and delivery orders stay local to the till for the first version.
- **D4 — ANSWERED 2026-11-29: poll at 2–3 s** (ETag) for the first release; push later, additive.
- **D5 — ANSWERED 2026-11-29: POS-BE-034 approved**; ships after `/release-check`, pushed by the owner, in the order of §8.
- **Release scope — ANSWERED 2026-11-29:** fix the void of a platform table and of a queued round before release; ship with settle-while-offline refused and no split payment, stated in the release notes.

## 8. Rollout order (written 2026-11-28; required, not a preference)

The till has **no feature gate** for platform tables: the cloud `wiring.dart` binds `PlatformParkedStore` and `PlatformSettlingOrders` for every cloud till. Against a platform that lacks the routes, `GET /api/pos/floor` and `POST .../ops` answer 404. `_flush` treats a 404 as a permanent refusal (`_retryable` is false), so **queued table edits would be dropped and counted, and the floor would be empty.** The order is therefore fixed:

1. **Owner go on the contract** (D2, D4, D5) → POS-BE-034 `PROPOSED` → `APPROVED`. Bring the cloud copy `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` level with the POS copy (it has no POS-BE-033/034 entries today).
2. **Cloud first.** `/release-check`, then the owner pushes `xorder-cloud` `main`. It ships the additive `pos_table_ops` migration (`2026_11_24_000100`), the `pos/floor|check|ops|settle` routes and the weak-ETag fix. Nothing existing changes shape. Smoke on production: `GET /api/pos/floor` with a real device token answers 200 with an ETag.
3. **Flip POS-BE-034 to `READY`** in both copies.
4. **Then the cloud till build** (Windows installer). Earlier till builds keep their local tables and are unaffected by step 2.
5. **Waiter handhelds:** no new build is needed for this item (they already use the POS-BE-033 wire), but POS-BE-033 itself must be deployed and `READY` first.

**Rollback:** the platform change is additive, so a till build can be pulled without touching the platform. Pulling the platform while new tills are live drops their queued table edits (see above). Don't do that; disable on the till instead (follow-up: a platform-advertised capability flag the till checks before binding, which is UNVERIFIED as existing).

## 9. Pre-release fixes (approved 2026-11-29; A, B and the review fixes built and unit/feature-tested, uncommitted; C not run)

**As built 2026-11-29:** A1 `SetupController.setBusinessAddress(mayRepoint: kDebugMode)`; A2 `DeploymentConfig.isPrivateNetworkHost` (four numeric octets) used by `baseUrlFrom` too; A3 `force_reset_dialog.dart`: the hard option is refused with a stated reason when the PIN was not checked, a shift is open, sales are unsent, or that could not be read (strings en + ar). B1 `PosTableCheckService::void` + `TableCheckController::void` + route `POST pos/tables/{table}/void`; idempotency through the existing `pos_table_ops` (no migration); `PosTableChecksTest` 19 (6 new). B2/B3 `PlatformParkedStore.voidTable` (takes queued ops out before the call, restores them on failure, drops them on success; returns the platform's round count) and `PlatformSettlingOrders.voidOrder` (platform first; waste recorded only for rounds ≤ that count; 409 → `CheckChangedElsewhere`; offline → `TableVoidFailed`, ticket stays). Reason text sent to the platform: the cashier's note, else `reason <id>`, else `void` (the reason label is not available in the repository: UNVERIFIED whether the owner wants the label instead). **Review 2026-11-29 (security-reviewer, database-reviewer, read-only):** applied: idempotency re-checked under the table lock and a unique-key race answered `duplicate`; a key reused on another table → 422; orders locked in id order; one table-level audit row with terminal and shift; `WaiterCheckService::apply` refuses to write into a visit that closed while it waited (pre-existing gap, shared with settle); approved void sends the approver. **Not changed (reported):** the platform trusts the till's `acting_user_id` with no PIN proof (as `orders`, `ops`, `settle` do today); the cashier who asked for an approved void is not on the platform record; `finish()` leaves `PENDING` orders on a cancelled visit (UNVERIFIED whether any attach to a visit); `settle` has the same pre-lock duplicate check. **C is blocked:** the local stack needs Docker running and `apps/xorder-cloud/apps/api/.env.docker`, which is not in this checkout. Script: §10.


**Review fixes, 2026-11-29 (owner: "fix them here").** Source: `docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`. Contract amendment written into `POS_TO_BACKEND.md` (POS-BE-034, additive, cloud first). As built:
- **H1 (offline round replayed onto a new visit).** The platform adds `visit_id` to the check and floor rows, takes an optional `visit_id` on `ops`/`void`, and answers `409 VISIT_CLOSED` when it is not the open visit. The till keeps the visit on each queued table (`PendingTable.visitId`), sends it on every replay, save and void, and never rebases across visits. A ticket read from one visit cannot be saved or voided onto the next (`_ticketVisit`). A table re-seated between polls gets a new sale id.
- **H2 (one refusal drops the whole queue; more than 50 ops always refused).** Replay goes in requests of at most 50 ops, one actor each. A refused request is retried op by op, so only the refused op (and the edits to the line it added) is dropped. The floor notice names the tables (`TableSyncStatus.conflictTables`, new string `tablesConflictsAt`, en + ar).
- **M1 (lost reply).** `CloudReply.offline(maybeDelivered:)`: send and receive timeouts, unknown errors, and dio's "connection closed before full header" mean the request may have landed; a socket that never opened, a connect timeout, bad TLS and a cancel mean it did not. After a possibly-landed request, later edits to its lines are kept as their own ops and pointed at the platform's line key once the replay confirms it. A remove becomes a minus-quantity of this till's share. Platform: the batch and its `pos_table_ops` keys commit in one transaction.
- **M2 (one stuck table blocks all).** Only "no answer at all" stops a replay round. `POS_CAPABILITY_MISSING` is a refusal (dropped and reported), not "try later".
- **M3 (offline void after restart).** The queue keeps a snapshot of the platform check (`PendingTable.base`). A void asks the platform first whenever the platform may have the table (a queue on a visit, or a possibly-landed request); offline, that is a refusal. The sent rounds show again after a restart.
- **M4 (actor).** Each queued op records who made it (`_actor`); replay sends one person's ops per request.
- **H3 (two-step hard reset).** An ordinary reset taken while the checks failed (PIN not checked, shift open, unsent sales, unknown) leaves `reset-hold.txt` (`ResetHoldStore`). While it is there, the Ctrl/Cmd+Shift+R hard option and the wizard's own hard-reset button are refused (`forceResetHardHeld`, en + ar). Finishing setup and the hard reset clear it.

**Still open, reported (not changed):**
- A table open longer than `platform.table_session_ttl_minutes` (240) has no open visit as far as `openVisit()` is concerned. A round queued for it is now dropped as `VISIT_CLOSED` and reported (before, it was replayed onto a new visit). Long sittings need a decision.
- `settle` has no visit fence: it is guarded by `check_version` and the exact total only.
- The back-office pane's ordinary reset (offline app) checks the shift but not unsent sales, and leaves no hold.
- H4–H7 and M5–M7 of the review are in committed code, outside this branch's work.
- The cloud copy of `POS_TO_BACKEND.md` has no POS-BE-034 section at all; the copies were not synced (see the drift note in the first answer).

Found by reading the code (`PlatformParkedStore.remove`, `WaiterCheckService::apply`) and by a read-only security review of the working tree. Venue impact: restaurants with tables (helped); cafés, food trucks and cloud kitchens use no platform tables and are unaffected, except for A1–A3, which apply to every cloud till.

**A. Security (till only, `packages/shared_module`)**
- **A1 (blocker):** in a release build, `setBusinessAddress` takes only the business label. The platform part of a pasted link is honoured only in a debug build (or via `--dart-define=XORDER_PLATFORM`). Today `https://demo.xorder.io.evil.com` points the till, and the staff password typed next, at `xorder.io.evil.com`.
- **A2:** "private host" means four numeric octets in range (10.x, 192.168.x, 127.x) or `localhost`/`.local`, through one helper used by both `baseUrlFrom` and `DeploymentConfig._isPrivateNetworkHost`. Today `http://10.0.evil.com` keeps plaintext.
- **A3:** the hard option in the Ctrl/Cmd+Shift+R force reset is refused while a shift is open or sales are unsent (the soft reset stays). It is also refused when no PIN could be checked (`StaffUnreachable`). This matches the Admin Mode pane.
- **A4:** `docs/features/pos-cloud-sign-in-setup/FEATURE.md` D5 is updated to the full-link field and its debug-only platform part.

**B. Void of a platform table (cloud + till; contract amendment to POS-BE-034, additive)**
- **B1 cloud:** `POST /api/pos/tables/{table}/void` `{client_op_id, acting_user_id, base_version, reason}` under `pos.device`. The acting user must hold `pos.void`. It cancels the visit's sent-round orders with the reason, discards drafts and closes the visit, in one transaction. It is idempotent by `client_op_id` (stored in `pos_table_ops`; no new migration if the existing columns fit, otherwise an additive one, stated before building). Errors: 409 `CHECK_CHANGED` on a stale version, 404 for another tenant or branch, 403 without `pos.void`. Tests: happy path, validation, permission, cross-tenant 404, idempotent retry, stale version.
- **B2 till:** voiding a table with sent lines calls the void endpoint. Only after it succeeds does the till record local waste and free the table. Offline, the void is refused and the ticket restored, as settle does.
- **B3 till:** voiding a table whose offline queue still holds a `send` drops the whole queue (that round never reached the kitchen), so a reconnect can never send voided food. Waste is recorded only for lines the platform already had as sent.

**C. Real run** on the local stack after A and B (platform rebuilt): network cut on the cloud till, edits queued, reconnect, replay; then phone round → till → pay → waiter floor free; then void. Evidence goes in `docs/testing/reports/`.

Not in scope (release notes): settle while offline is refused; no split or partial payment on platform tables.

## 10. Real-UI run script (C) — for the owner's local stack

Preconditions: Docker Desktop running; `apps/xorder-cloud/apps/api/.env.docker` present; `docker compose build app web && docker compose up -d` from `apps/xorder-cloud` (bakes this branch's API; **no new migration** for the void). A tenant with `table_management` and `pos`, two tables, an owner and a waiter-role staff member; the cloud till paired (`cd apps/xorder-pos/apps/xorder_pos_cloud && flutter run -d macos`, which defaults to `http://localhost:8080` in debug); the waiter app (cloud flavor, debug, `--dart-define=XORDER_CLOUD_SCHEME=http --dart-define=XORDER_CLOUD_DOMAIN=<lan-ip>:8080`).

1. Open a shift on the till. Waiter: T1, add 2 items, send. **Expect:** within 3 s the till floor shows T1 busy with the same total.
2. Till: open T1, add 1 item, send. **Expect:** the waiter sees round 2.
3. **Network cut:** `docker compose stop web`. Till: T2, add an item and send; T1, add an item. **Expect:** the offline line and waiting count on the floor; no crash; tickets stay.
4. While offline: try to pay T1, and try to void T1. **Expect:** both refused, the ticket stays (pay: settle refused; void: "could not be recorded").
5. `docker compose start web`. **Expect:** within one refresh the queue empties; T2's round reaches the waiter once (check `pos_table_ops` has no duplicate ids); T1 has the extra item.
6. Till: void T2 with a reason. **Expect:** `void` 200, T2 free on both floors, the order `CANCELLED` with the reason, one local waste record.
7. Cut, queue a round on T1, restore the network, and void T1 before the next refresh tick replays the queue (a void offline is refused by design, so this is the only window). **Expect:** the queued round never reaches the kitchen or the waiter; the waste counts only the rounds the platform had. This race is covered by `platform_parked_store_test.dart` and may be hard to hit by hand.
8. Pay a fresh table from the till (cash). **Expect:** `settle` 201, receipt, later `POST /orders` answered as a replay, waiter floor shows the table free.

Record the commands, HTTP lines from `docker compose logs web`, and screenshots in `docs/testing/reports/<date>-plan22-real-run.md`.
