# Plan 22 — Cloud tables: waiter and cashier on one server

**Status:** decisions D1 and D3 answered; contract next · **Written:** 2026-11-24 · **Requirement (owner, 2026-11-24):** in cloud mode the waiter app and the cashier till use the same server endpoint, so a change by one shows on the other. One database for open tables.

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
| 3 | **STARTED:** `PosCloudApi` floor/check/ops/settle methods and the `ParkedStore` seam (`parkedStoreProvider`) are in; no behaviour change. **Update 2026-11-25:** platform check lines now carry `unit_price_minor` and draft `modifier_ids` (blocker a fixed; `PosTableChecksTest` 11); `PlatformParkedStore` (read, diff-to-ops save, 409→`ParkedTicketChanged`) built in `apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart` with 9 tests, **Update 2026-11-25 (later): settle path built and bound** — `PlatformSettlingOrders` (settle on the platform, then record locally; 409 → `CheckChangedElsewhere`; offline refuses and restores the ticket), `ordersDecoratorProvider` hook, store and wrapper bound in the cloud `wiring.dart`; platform replays the till's later `POST /orders` for a table-settled sale (`PosTableChecksTest` 12). **Verified 2026-11-25 on the local stack, through the real cloud till UI:** waiter round on T3 shows busy on the till floor (45.96, same totals); till adds Muhalabia and sends (round reaches the platform and the waiter); till pays cash 68.95 → `settle` 201, receipt, later `POST /orders` replayed 200, waiter floor T3 free. Two defects found and fixed in the run: a sent round was not saved until the cashier left the table (`_sendRound` now parks a seated ticket), and the floor ETag was never matched behind nginx gzip (weak `W/` tag; controller now tolerant, needs a platform rebuild to take effect locally). **Still open:** offline op queue and badge, settle while offline, void of a platform table (local waste record only, check stays open), split/partial payment, end-to-end phone→cashier→pay→free run. **Blockers found:** (a) the check's lines carry modifier *names* only, the till recomputes totals from modifier ids, so the platform check must also return `modifier_ids` and `unit_price_minor` (additive); (b) `save(ticket)` must be translated to ops by diffing against the last platform check; (c) settle must replace the local `submit` for table tickets. Original scope: Till: platform-backed table repository + poll; map `CHECK_CHANGED`, offline and error states into the existing UI. | `apps/xorder_pos_cloud`, `packages/shared_module` | L |
| 4 | Till: payment on a platform check closes the visit once (no double settle from two devices). | same | M |
| 5 | Offline behaviour per D1, including a visible "offline" badge. | same | M–L |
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
- **D2 Which device may close a check:** any till, or only the till that opened the shift? (Recommendation: any till with an open shift.)
- **D3 — ANSWERED 2026-11-24: table checks only.** Counter, takeaway and delivery orders stay local to the till for the first version.
- **D4 Polling vs push** for the first release. (Recommendation: poll at 2–3 s.)
- **D5 Contract owner and deploy:** a new `POS-BE-0xx`, deployed to production only after the owner's go (the platform deploys on push to `main`).
