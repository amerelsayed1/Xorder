# API — pos-supervisor-approvals
Contract: **POS-BE-039** in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` (authoritative). All fields are optional integers; response shapes do not change.

| Endpoint | Field |
|---|---|
| `POST /api/pos/orders` | `lines.*.discount.approved_by_user_id`, `lines.*.price_override.approved_by_user_id`, `order_discount.approved_by_user_id` |
| `POST /api/pos/cash-movements` | `authorized_by_user_id` |
| `POST /api/pos/refunds` | `authorized_by_user_id` (existed; it may now authorise the refund) |

| Answer | When |
|---|---|
| 403 `POS_CAPABILITY_MISSING` | Neither the cashier nor the approver holds the permission |
| 422 `VALIDATION_FAILED` | Approver unknown or from another restaurant, or suspended while the cashier lacks the permission |

Approvers are not part of the idempotency hashes.
