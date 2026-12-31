# API: dine-in-order-review-flag

Contract **POS-BE-038**, READY (platform half, 2026-12-28), recorded in both `BACKEND_TO_POS.md` ledgers. Every change is additive: an older till or handheld ignores the new keys, and a newer one treats a missing key as "nothing to check". Written from the build on 2026-12-28 (uncommitted, branch `feat/floor-sections-timers`).

## Cloud HTTP (Laravel, `apps/xorder-cloud/apps/api/routes/api.php`)

| Route | Group / auth | Body | Answer |
|---|---|---|---|
| `GET pos/floor` | device token (till) | — | Each table entry gains `rounds_to_check: <int>` only when it is above 0. The floor ETag changes when a flag is raised or cleared. |
| `GET pos/tables/{table}/check` | device token | — | Gains `rounds_to_check: [{round, reasons, placed_at}]` only when the list has entries. `reasons` are codes, strongest first: `off_site`, `off_network`, `new_customer`, `no_phone`. |
| `POST pos/tables/{table}/rounds/{round}/checked` (new) | device token; an open shift on the terminal (`403 SHIFT_REQUIRED`, added 2026-12-31, XORD-201); `acting_user_id` must hold `pos.operate` (`PosTableCheckService::actor`) | `{acting_user_id}` | The table's check, as `GET …/check` returns it. A repeat clear is harmless and returns the same check. `check_version` does not change. 404 for an unknown table, round or open bill; another branch's or another restaurant's table answers as unknown. |
| Waiter `GET tables/{table}/check`, floor | `waiter:shift` session | — | The same two keys, on the waiter wire. |
| Waiter `POST tables/{table}/rounds/{round}/checked` (new) | `waiter:shift`; the signed-in waiter must hold `pos.operate` (`403 NOT_PERMITTED`) and is recorded | `{}` | The waiter check (`WaiterCheckService::build`). |
| `GET public table context` (`PublicTableController::context`) | public | — | Gains `location_requested: bool`. It is true when the branch has an enforceable fence and `geofence_enforcement` is off. The menu then asks for location without blocking. |

## Waiter LAN wire (`apps/xorder-pos/packages/xorder_waiter_link`, wire version 1, unchanged)

- `WaiterTable.rounds_to_check` (int, sent only when above 0) and `WaiterCheck.rounds_to_check` (list of `{round, reasons}`) are both optional both ways. Malformed entries are skipped.
- New route `POST /v1/tables/{id}/rounds/{round}/checked` → `WaiterLinkBackend.checkRound(tableId, round, staff)`. Responses:
  - 200 with the check.
  - 404 `NOT_FOUND`: no table or round, or the till's tables are its own (offline till).
  - 503 `TILL_UNAVAILABLE`: the platform did not answer.
  - 422 `REFUSED` with `reason` set to the platform's code (for example `NOT_PERMITTED`): the platform refused it, and nothing changed.
  - The open-shift rule applies as for every table route.
- The cloud till forwards the clear to the platform as the waiter (`acting_user_id` = the waiter's staff id).
- An older handheld never calls the route. An older till answers it with 404, which the handheld words as not found.

## Not built

There is no dashboard view of flagged rounds (D1). There are no per-branch toggles for each signal (Q4, open), and no push notification to the till (Q5, open).
