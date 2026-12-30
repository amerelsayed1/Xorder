# API — pos-incoming-cloud-orders

Status: **S4 as built 2026-11-09 (cloud, not deployed)**. Contract text and error codes: `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` §POS-BE-033 (PROPOSED — the POS integrates only once READY). S1/S2/S5–S9 endpoints are not built and not documented here.

| Route (device token) | Body | Success | Errors |
|---|---|---|---|
| `GET /api/pos/incoming?cursor=` | header `X-App-Version` optional | `{data:{events,cursor,has_more}}`, ETag/304 | `422 INVALID_CURSOR`, `401/403` device errors |
| `POST /api/pos/online-orders/{order}/accept` | `client_request_id` uuid, `acting_user_id` int | order event, `state:"accepted"` | `422 VALIDATION_FAILED` (unknown staff member), `403 POS_CAPABILITY_MISSING`, `403 SHIFT_REQUIRED` (these three are checked first), `404 NOT_FOUND`, `403 ONLINE_ORDERS_NOT_ON_POS`, `409 ALREADY_ACCEPTED/ALREADY_REJECTED/ORDER_NOT_PENDING` |
| `POST /api/pos/online-orders/{order}/reject` | `client_request_id` uuid, `acting_user_id` int, `reason` ≤255 | `state:"rejected"`; `cancelled_by`, `cancelled_at` and `cancellation_reason` set | same |
| `POST /api/pos/table-requests/{billRequest}/handled` | `client_request_id` uuid, `acting_user_id` int | `state:"handled"` | the same three first, then `404`, `403`, `409 ALREADY_HANDLED` |
| `GET /api/public/restaurants/{slug}/orders/{id}/status` (existing) | — | `{data:{status[,rejected:true]}}` — `rejected` only when a till rejected it; the reason text is deliberately not public | unchanged |

## Who may act (2026-12-30, XORD-198)

`acting_user_id` is required on accept, reject and handled. The staff member must belong to the terminal's restaurant, be active and hold `pos.operate`; the terminal must have an open shift. Both are checked before the row is looked up, so a caller who may not act gets the same answer for a real id and a missing one. A repeat of a successful call returns the same `200` and writes no second audit record, but is refused with `403 SHIFT_REQUIRED` once the shift is closed. Audit actions: `pos_incoming.order_accepted`, `pos_incoming.order_rejected`, `pos_incoming.request_handled`. Source: `app/Services/PosStaffGuard.php`, `app/Services/OnlineOrderInbox.php`. Verified against the working tree on `c72320b5` (uncommitted).

## A rejection corrected on the dashboard (2026-12-31, XORD-210)

When the dashboard corrects a rejected order to COMPLETED, the rejection fields are cleared. `GET public/.../orders/{id}/status` returns `{status: COMPLETED}` with no `rejected`; the feed delivers the order once more with `state: "completed"`; a till repeating its old reject request gets `409 ORDER_NOT_PENDING`. Source: `app/Http/Controllers/Dashboard/OrderController.php` (`updateStatus`).
