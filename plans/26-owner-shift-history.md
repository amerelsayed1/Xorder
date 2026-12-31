# 26 — Owner shift history and Z reports in the dashboard

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 0.5) · **QA:** XORD-123 (open, P2) · **Mode:** cloud dashboard. Offline tills: data arrives via sync.

## What exists today (verified 2026-12-15)
- API: `routes/api.php:736` `GET pos/shifts/{shift}` (show), `:738` `POST pos/shifts/{shift}/force-close`. **There is no index route.**
- `app/Services/PosShiftService.php`: `open()` :36, `close()` :95, `forceClose()` :158, `current()` :205, `cashMovement()` :214, `report()` :268 (Z data).
- Models: `PosShift`, `PosCashMovement`.
- Dashboard: "current shift" card only ("no open shift … managed from the cashier app"). Waiter shifts have their own list (`routes/api.php:531`).
- POS: shift close and Z (XORD-134 fixed the blind count), `shift.view_expected_cash` and `cash.variance.view` permissions.

## Goal
The owner sees every shift per branch and till:
- opened and closed by whom and when
- opening float, cash sales, refunds, pay-ins/outs
- **expected vs counted vs difference**
- orders count, takings by tender
- a drill-down to the Z report, plus CSV/PDF export

This matches Tabrick `/registers` (doc 21 §C6).

## Work breakdown
1. `GET pos/shifts` (index): filters for branch, terminal, status (open/closed/force-closed) and date range; paginated; tenant-scoped (policy as for `show`).
2. Totals come from `PosShiftService::report()`. Add a summary projection for the list, with no N+1 (eager-load movements, or store totals at close).
3. Dashboard page `/admin/shifts`: list + detail (re-use the `show` route; sidebar under "Operations").
4. Force-close from the list, behind its existing permission and a required reason.
5. Export CSV (list) and PDF (single Z).
6. Docs + QA update (XORD-123 → fixed with test names).

## Acceptance criteria
- A closed shift with float 500, cash sales 198.80, refunds 118.80, pay-out 20 and count 550 shows expected 560 and difference −10, the same as the till's Z.
- An open shift shows "open" with no expected cash. Respect `shift.view_expected_cash`: hidden for roles without it.
- Another tenant's shift → 404.

## Tests
- `PosShiftIndexTest`: filters, tenant isolation, permission, totals.
- Snapshot test comparing list totals with `report()`.

## Risks
- Offline tills sync shifts late, so show a "last synced" time per terminal (devices page already has "last seen").

## Open decisions
- **P26-D1:** who may see the difference: owner/manager only? Recommended: follow `cash.variance.view`.
