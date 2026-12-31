# Technical
**Verified against:** `e8df7abc` plus uncommitted work, 2026-12-29.

- Cause: `OrderStatus::canTransitionTo` allows COMPLETED ↔ CANCELLED for corrections, and `OrderController::updateStatus` could not tell a correction from an old screen. It also judged the order before locking it. The page's poll only added unseen orders.
- Server: `updateStatus` locks the order row and does every check inside the transaction; `changedElsewhere` builds the refusal.
- Page (`OrdersView.vue`): each list request takes a number and only the latest is shown, so a slow answer cannot replace newer rows.
