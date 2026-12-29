# Changelog — pos-supervisor-approvals
## 2026-12-28 (committed 2026-12-30, not deployed)
- The cloud accepts a discount, price change, refund or cash movement when the named approver holds the permission, and stores both people.
- The till sends who approved discounts, price changes and cash movements.
- Owner decision: when the approver was suspended later but the cashier holds the permission, the record is accepted without an approver.
- New nullable column `pos_cash_movements.authorized_by_user_id`.
