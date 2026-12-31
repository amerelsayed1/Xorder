# XORD-073 and XORD-074: a shared table must always be settled for what was served — plan for approval

**Status:** approved by the owner 2026-12-02 (option 1) and **implemented the same day, uncommitted** — see "As built" at the end. Order-state and payment change on the cloud (CLAUDE.md: approval required). Cloud only: no till, handheld or diner-menu change, no migration, no response shape change.

**Venue models:** restaurants and cafés with table service that use QR ordering together with a waiter handheld or a cloud till. Counter cafés, food trucks and cloud kitchens have no table visits and are not touched.

## What is wrong (verified by reading; neither is reproduced by a test yet)

### XORD-073 — the till settles a stale total after a diner's QR round
- A table's open bill is one `orders` row (status `NEW`) per visit. A **waiter** round writes every money field (`WaiterCheckService::sendRound`, `:390-405`: `total`, `subtotal_minor`, `tax_minor`, `charges_minor`, `total_minor`) and bumps `table_visits.check_version` (`:205`).
- A **diner QR** round appended to the same order updates only `items` and `total` (`PublicOrderController.php:169-177`). It does not touch `total_minor` or `check_version`.
- The check the till and handheld *show* is recomputed from the order's round items on every read (`WaiterCheckService::priced`, `:571`, over `sentEngineLines`, `:608`), so it includes the QR round.
- **Settle** compares the payments to the stored `orders.total_minor` (`PosTableCheckService.php:158-162`).
- Result: waiter round 10.00, then QR round 5.00. The till shows 15.00, pays 15.00, is refused (`payment_total`, `total_minor: 1000`); paying 10.00 is accepted and the order completes 5.00 short. A till holding the pre-QR check gets no `CHECK_CHANGED`. A table with QR rounds only has `total_minor` null (read as 0): it can never be settled with a payment.
- Only on this branch (`PosTableCheckService` is not on `main`), so not live yet.

### XORD-074 — a table open longer than 4 hours is treated as empty
- `TableVisitService::activeForTable` (`:19-36`) closes any visit older than `platform.table_session_ttl_minutes` (240, counted from `opened_at`, not from the last activity) when the next scan or op arrives: `expire()` marks its `NEW` orders **COMPLETED with no payment**, closes bill requests and sessions, and opens a fresh visit.
- Reads agree: `WaiterCheckService` (`:468-478`) answers "no visit" for the old one, so the floor shows the table free with total 0.
- Settle and void look the visit up **without** the limit (`PosTableCheckService.php:131`, `:244`), so a till that still holds the old check is answered `CHECK_CHANGED` until someone happens to add an item, which is when the unpaid order is closed.
- The rule was written for QR-only tables (a party that left without anyone closing the visit). With waiter and till checks it closes real unpaid bills. `expire()` is on `main` already; the money loss needs a waiter or till check, so it grows with this release.
- UNVERIFIED: the production value of `TABLE_SESSION_TTL_MINUTES`.

## Proposed change

### A. XORD-073
1. **Settle prices the bill itself.** Inside the existing lock (table → visit → order), compute the total with the same `priced()` path the check uses, write the five money fields to the order, and compare the payments to that. The stored `total_minor` stops being trusted.
2. **A QR round keeps the order honest too.** After `recordRound` in the append branch of `PublicOrderController::store`, refresh the order's money fields through the same pricing and bump `check_version` on the visit (already locked at `:130`). A till or handheld holding the older check then gets `CHECK_CHANGED` and sees the new round before taking money.
3. To avoid a second copy of the maths, expose one method on `WaiterCheckService` (for example `refreshOrderTotals(Order)`) used by `sendRound`, by the QR append and by settle.
4. **To confirm while writing the test (UNVERIFIED):** that `priced()` over a QR round's items gives the same amount the diner was shown. QR lines are priced by the server (XORD-047) and stored with `line_total_minor`; the engine re-prices them with a price override and then applies the branch's tax and charges. If the diner's total excludes service or tax that the engine adds, that is a separate product question to raise, not to paper over.

### B. XORD-074 — needs your decision
A visit that has **anything unpaid** (a `NEW` order with sent rounds, or a waiter draft) must never be closed by the clock. Options for what the clock still does:

| Option | Behaviour | Trade-off |
|---|---|---|
| **1 (recommended)** | The limit applies only to visits with nothing to pay: no sent round and no draft. Those are closed as today. A visit with a bill stays open until a till settles or voids it, however long it sits. Reads, ops, settle and void all use this one rule. | A forgotten unpaid table stays "busy" on the floor until staff deal with it, which is what should happen. |
| 2 | As 1, and the floor marks a visit older than the limit as "open too long" for the staff. | Needs a new field on the floor response (additive) and a till/handheld change to show it. Can follow later. |
| 3 | Keep expiring, but to a new "unsettled" state that reports and the floor list. | New state, new screens, a migration. Largest. |

With option 1 the change is: one private helper `isExpired(TableVisit)` in `TableVisitService` (old **and** nothing unpaid), used by `activeForTable` and by the read in `WaiterCheckService`. `expire()` no longer needs to complete orders that have rounds, because it is never called for them.

## Tests (written first; each must fail on today's code)

`PosTableChecksTest` / `WaiterWireTest` / a public-order test, SQLite as the suite runs:
- 073: waiter sends 10.00, diner QR adds 5.00 → the check version changed; settle with the old version is `CHECK_CHANGED`; settle for 15.00 succeeds and the order's `total_minor` is 1500; settle for 10.00 is refused.
- 073: QR-only table → the till can settle it for the shown total.
- 073: idempotent retry of that settle returns the same order, no second payment.
- 074: a visit with a sent round, `opened_at` 5 hours ago → floor still shows it open with its total; a new op lands on the same visit; settle works; the order is not `COMPLETED` by the clock.
- 074: a visit with only a draft, 5 hours old → still open.
- 074: an empty visit (QR scan, nothing ordered), 5 hours old → closed as today, next scan opens a new visit.
- Existing suites stay green: full cloud suite (1375 today).

Not provable here: PostgreSQL lock behaviour (the suite is SQLite; the lock order is unchanged and will be reviewed by reading).

## Impact and rollout

- **Contract:** no new field, no new code. Tills and handhelds already handle `CHECK_CHANGED`. Additive and safe for an older till.
- **Data:** no migration. Orders already completed by the clock are not repaired (they would need a report first: how many `COMPLETED` dine-in orders have rounds and no payment). I can write that read-only query for you to run; I will not run anything on production.
- **Release:** cloud only, through `/release-check`. Should ship in the same cloud release as POS-BE-034, before any till uses shared tables.
- **Related, not in this plan:** XORD-081 (settle pays only the first open order of a visit; idempotency keys not tied to the table) touches the same function and is best done right after, as its own change.

## Decisions needed
1. Approve A (settle recomputes; QR append refreshes totals and bumps the version).
2. Choose B's option (1 recommended).
3. Do you want the read-only report query for orders the clock already closed unpaid?

## As built (2026-12-02)

- **A1 as planned:** `WaiterCheckService::refreshOrderTotals` prices the order from its rounds; `PosTableCheckService::settle` uses it under the lock instead of the stored `total_minor`.
- **A2 smaller than planned:** a QR round only bumps `table_visits.check_version`. It does not rewrite the order's money fields, because that would change stored totals for QR orders at venues without a till. `sendRound` was left as it is.
- **B, option 1, narrowed:** applying it literally would have broken QR-only venues, where the limit is what stops the next party's order joining a forgotten bill (an existing test covers that). `TableVisitService::isStale`: never stale with a staff draft or a staff-sent round; with the `pos` feature, never stale with any round; otherwise the limit applies as before.
- **Plan question 4 answered:** diner QR totals carry no tax or service; the till's bill adds the branch's. Filed as XORD-083.
- **Tests:** 7 new in `PosTableChecksTest` (31 in the file), each bug test failed first; three mutations caught; full cloud suite 1381 passed on SQLite. PostgreSQL behaviour not run.
- **Not done:** XORD-081 (same function); the report query for orders already closed unpaid; feature docs (`waiter-app`, POS-BE-034 text in `BACKEND_TO_POS.md`: the settle total is now computed at settle; QR rounds bump the version).

## Follow-up: XORD-081 (2026-12-02, owner said go; uncommitted)

- Settle replay is answered only for this table's own settled order; any other use of the key is `422 VALIDATION_FAILED`.
- An op key logged for another table is `422`; one id twice in a batch is a validation error (`distinct`).
- Settle refuses a visit with more than one open order (`multiple_open_orders`). Why such a visit can exist: XORD-084.
- Tests: 5 new in `PosTableChecksTest` (36 in the file), each failed first; cloud suite 1386 passed on SQLite. PostgreSQL not run.

## Count query (2026-12-02)

Orders the clock already closed unpaid (plan question 3): Q3 of `docs/testing/reports/2026-12-02-xord-074-084-production-count.sql`. logic checked on SQLite with seeded rows in a temporary test (removed), not run on PostgreSQL or production. The owner runs it.

## Contract notes (2026-12-02)

The items listed under "Not done" above (settle total computed at settle, QR rounds bump the version) and the XORD-081/084 changes are written as the POS-BE-034 amendment of 2026-12-02 in `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md`, and in `docs/features/waiter-app/API.md`.
