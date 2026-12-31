# Fix plan — XORD-200, XORD-201, XORD-210

Status: **approved, built and committed 2026-12-31**; D1 = empty list, D2 = clear the request id; see "As built" at the end · 2026-12-31 · Verified against: `xorder-cloud` `e5689a8a` (clean tree) · Source: security review of the new routes and review of the XORD-198 fix, 2026-12-30

Three small cloud API fixes. No migration, no new route, no till or dashboard code. Each is its own stage with its own tests, so any one can be dropped. All paths are under `apps/xorder-cloud/apps/api/`.

## What I re-read

- **Floor (XORD-200).** `PosTableCheckService::floor` (`:44-66`) calls `WaiterCheckService::floor` (`:60-108`), which prices the bill of every active table of the restaurant, and only then keeps the terminal's branch. It never checks `table_management`; every other till table call does, through `table()` (`:603-607`, `403 FEATURE_NOT_ENABLED`).
- **How the till reads the floor.** `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:617-632`: any answer that is not 200 or 304 makes the till throw `floor unavailable`. So answering 403 here would break the floor refresh of every installed till at a restaurant without the feature.
- **Round checked (XORD-201).** `PosTableCheckService::markRoundChecked` (`:74-80`) checks the table and the staff member, not the shift. `ops`, `settle`, `void` and `move` call `requireShift` first. The waiter route needs a shift (middleware `WaiterWire`).
- **Correcting a rejected order (XORD-210).** `Dashboard/OrderController.php:555-570`: moving an order out of CANCELLED clears `cancelled_at`, `cancelled_by` and `cancellation_reason`, but not `rejected_at`, `reject_reason` or `reject_client_request_id`. The diner's status (`Public/PublicOrderController.php:405`) and the till feed (`Http/Resources/Pos/IncomingEventResource.php:29`) decide "rejected" from `rejected_at` alone. The only correction allowed out of CANCELLED is to COMPLETED (`OrderStatus::canTransitionTo`).

## Stage 1 — XORD-200: the floor respects the plan and prices only its branch

1. `WaiterCheckService::floor` takes an optional branch id and, when given, loads only that branch's active tables. The waiter route passes nothing and is unchanged.
2. `PosTableCheckService::floor` passes the terminal's branch, and drops its filter-afterwards step.
3. When the restaurant does not have `table_management`, the till's floor answers **200 with an empty table list** (currency and `floor_version` as usual), not 403.

**Decision for you (D1).** Empty list (planned) or `403 FEATURE_NOT_ENABLED` like the other table calls. I recommend the empty list: a 403 breaks the floor refresh on tills already installed, and an empty floor leaks nothing. The cost is one inconsistency: this one call says "no tables" where the others say "not in your plan".

Tests, in `tests/Feature/Pos/PosTableChecksTest.php`:
- feature off: `GET pos/floor` is 200 with no tables, even though the branch has tables with open bills;
- feature on: the floor still lists only the terminal's branch, with the same fields and the same `floor_version` for the same tables (existing tests, unchanged);
- a table of a second branch with an open bill is not priced for the first branch's till (assert by query count or by a table whose pricing would fail; chosen at build time and said in the report);
- the waiter floor still lists every branch's tables (existing `WaiterWireTest`, unchanged).

Rollback: revert. Risk: low; the response for a restaurant with the feature is identical.

## Stage 2 — XORD-201: marking a round checked needs an open shift

1. `PosTableCheckService::markRoundChecked` calls `requireShift` after the table check, as `ops` does. Refusal is `403 SHIFT_REQUIRED` in the same shape the other table calls use.

Compatibility: the cloud till already treats `SHIFT_REQUIRED` as "not now" on table calls, and a till cannot add to a table without a shift anyway. A cashier looking at a table with no shift open would now be refused when pressing "Checked"; how the till words that refusal was not looked at on a till.

Tests, in `tests/Feature/Pos/PosRoundCheckTest.php`:
- no open shift: 403 `SHIFT_REQUIRED`, the round stays flagged;
- with a shift: unchanged (the existing tests; their setup already opens one, to be confirmed at build time and a shift opened where it does not).

Docs: `docs/features/dine-in-order-review-flag/API.md` and both `BACKEND_TO_POS.md` copies (POS-BE-038) gain the new refusal.

Rollback: revert. Risk: low.

## Stage 3 — XORD-210: a corrected order is no longer "rejected"

1. In `Dashboard/OrderController` where a correction clears the cancel fields, also clear `rejected_at`, `reject_reason` and `reject_client_request_id`.

Effects:
- the diner's status stops saying `rejected: true` and shows COMPLETED;
- the till feed sends the order once more, as completed (its fingerprint includes the rejected flag);
- a till that repeats its old reject request now gets `409 ORDER_NOT_PENDING` in place of the stored 200. The order is no longer rejected, so that is the true answer;
- the rejection is not lost from history: the audit record written when the till rejected (XORD-198) stays.

This changes order state fields, so it is named here for explicit approval.

Tests, in `tests/Feature/Pos/PosIncomingTest.php`:
- reject on the till, correct to COMPLETED on the dashboard: `rejected_at` and `reject_reason` are empty, the public status is `{status: COMPLETED}` with no `rejected`, the feed returns the order with state `completed`, and the old reject request repeated is 409;
- an order cancelled on the dashboard (never rejected) and corrected: unchanged.

Rollback: revert. Risk: low; only orders that were rejected on a till and then corrected are touched, and no till uses the reject call yet.

## Verification

`./vendor/bin/phpunit tests/Feature/Pos/PosTableChecksTest.php tests/Feature/Pos/PosFloorSeatedAtTest.php tests/Feature/Pos/PosRoundCheckTest.php tests/Feature/Pos/WaiterWireTest.php tests/Feature/Pos/WaiterRoundCheckTest.php tests/Feature/Pos/PosIncomingTest.php`, then the whole suite, then `./vendor/bin/pint --test` on the changed files. Each new test is also run with its fix removed. SQLite only; nothing here is engine-specific. An independent review before it is called done.

## Impact

- Venue models: restaurants and cafés with tables. Food trucks and cloud kitchens (no tables) see an empty floor where they may have seen one before only if the plan lacks tables, which is the point of XORD-200.
- Cloud and POS deploy independently: nothing here needs a till update, and the response shapes are unchanged. Any order.
- It reaches `xorder-cloud` `main`: `/release-check` again before any push.

## Not in this plan

- Any till change (wording of the "open a shift" refusal on "Checked").
- XORD-202 to XORD-209, XORD-211 and XORD-212.

## Open questions

- D1 above.
- D2: stage 3 clears the till's request id as well, so a repeat is a 409. Keep the id instead and answer the repeat with the stored 200? Planned: clear it.

## As built (2026-12-31, on top of `e5689a8a`)

- **XORD-200.** `WaiterCheckService::floor` takes an optional branch id; `PosTableCheckService::floor` passes the terminal's branch and returns an empty floor when the restaurant has no `table_management`. The now unused `branchTableIds` helper was removed.
- **XORD-201.** `PosTableCheckService::markRoundChecked` calls `requireShift` after the table check.
- **XORD-210.** `Dashboard\OrderController::updateStatus` clears `rejected_at`, `reject_reason` and `reject_client_request_id` where it clears the cancel fields.
- No migration, no route, no till or dashboard code.

| Command (from `apps/xorder-cloud/apps/api`, throwaway `APP_KEY`, SQLite `:memory:`) | Result |
|---|---|
| eight related files (`PosTableChecksTest`, `PosFloorSeatedAtTest`, `PosRoundCheckTest`, `WaiterWireTest`, `WaiterRoundCheckTest`, `PosIncomingTest`, `OrderChangedElsewhereTest`, `OrderTest`) | 170 tests; 169 passed on the first run (one new test failed on my own setup, a shift opened twice), then `PosTableChecksTest` 51 passed after the test was corrected |
| the same with the source fixes stashed | the four tests that prove a fix fail: empty floor (tables returned), other-branch work (12 queries for 9), no-shift clear (200 for 403), corrected rejection (`rejected_at` still set) |
| `./vendor/bin/phpunit` (whole suite) | 1,893 passed, 12,271 assertions |
| `./vendor/bin/pint --test` on the six changed files | passed (after one import in a new test was tidied) |

New tests: `PosTableChecksTest::test_without_the_tables_feature_the_floor_is_empty_and_still_a_200`, `::test_the_floor_does_no_work_for_the_tables_of_another_branch`; `PosRoundCheckTest::test_with_no_open_shift_the_round_is_not_cleared`; `PosIncomingTest::test_a_rejected_order_corrected_to_completed_is_no_longer_rejected_for_the_diner_or_the_tills`, `::test_an_order_cancelled_on_the_dashboard_and_corrected_was_never_a_rejection` (a guard: it passes with or without the fix).

Independent security review (read-only): no blocker, nothing to fix in the code. It confirmed by reading that the floor of a restaurant with the feature is unchanged (same tables, order, fields and ETag), that no other caller used the removed helper, and that no other path corrects a cancelled order.

**Not proven**
- That the floor is byte-identical before and after for a restaurant with the feature: by reading and by the existing tests, not by a before/after capture.
- The other-branch test counts queries for tables with no open bill.
- Nothing was tried on a till. With no shift open, the "Checked" button shows the till's generic failure message, not "open a shift" (`sale_screen.dart:1043`); a handheld relayed through that till was not traced.
- Orders rejected and corrected before this ships keep the old rejection until their status is saved again. No till uses reject yet, so none are expected; production was not looked at.
- PostgreSQL was not run.

**Left as found:** editing the reason of an already-rejected order on the dashboard updates the cancel reason but not the till's reject reason (older behaviour, not filed).
