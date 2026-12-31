# The cloud accepts what a supervisor approved on the till — pos-supervisor-approvals
Status: **built and tested locally, committed 2026-12-30, not in production** · 2026-12-28 · Verified against `e8df7abc` plus uncommitted work in the tree

Request (owner): "need to have flag or add user who make the discount to let cloud knows cashier not doing that".

## 1. Summary
When a cashier needs a supervisor's PIN for a discount, price change, refund or cash movement, the till should tell the cloud **who approved it**. The cloud then checks the supervisor's permission when the cashier lacks it, and stores both names.

## 2. Why
Proven on a real till on 2026-12-28 (`docs/testing/reports/2026-12-28-cashier-account-dashboard.md`, C1): an approved 10% discount sale and an approved refund were taken on the till and refused by the cloud with 403. The dashboard was missing both. When the cashier's account was given the permissions, the same two records were accepted on the next sync. It affects every venue where cashiers do not hold these permissions themselves.

## 3. Before this change
| Action | Till stores the approver | Till sends the approver | Cloud |
|---|---|---|---|
| Refund | `pos_refunds.approved_by_id` | `authorized_by_user_id` | Stores it, but checks only the cashier (`PosRefundService.php:90-101`) |
| Line and order discount | `pos_order_discounts.approved_by_id` | No | Checks only the cashier (`PosOrderService.php:104`) |
| Price change | `pos_order_line_events.approved_by_id` | No | Same |
| Cash in / out | `pos_cash_movements.approved_by_id` | No | Checks only the cashier (`PosShiftService.php:240`); no column for an approver |
| Free bill (0.00) | Yes | `free_bill.approved_by_user_id` | Checks the approver (`PosFreeBillService`): the pattern to follow |

## 4. Rules
- BR-1 The cashier must still be a real, active user of this restaurant and hold `pos.operate` to sell.
- BR-2 For each restricted act: accepted if the cashier **or** the named approver holds the permission for that act (`pos.discount`, `pos.price_override`, `pos.refund`, `pos.void`, `pos.cash_movement`).
- BR-3 The approver must be an active user of the same restaurant, else 422 `VALIDATION_FAILED`. **Exception (owner, 2026-12-28):** if the approver has since been suspended and the cashier holds the permission, the record is accepted on the cashier's own permission and no approver is stored.
- BR-4 No approver, or one without the permission, and a cashier without it: 403 `POS_CAPABILITY_MISSING`, as today.
- BR-5 The cashier stays the person who made the sale. The approver is stored separately and never replaces them.
- BR-6 Prices, tax and totals are still worked out by the cloud. An approver changes who may do something, never an amount.

## 5. Acceptance criteria
- AC-1 A cashier's sale with an approved line discount, order discount or price change is accepted (201), and both people are stored.
- AC-2 A cashier's refund with an authorised approver is accepted, including from a till that has **not** been updated.
- AC-3 A cashier's approved cash in and cash out are accepted, and both people are stored.
- AC-4 Approver missing, or lacking that permission: 403, nothing written. An approver with `pos.discount` only does not authorise a price change or refund.
- AC-5 Approver from another restaurant or unknown: 422, nothing written. Suspended: 422 unless the BR-3 exception applies.
- AC-6 A record refused before the update is accepted on a later sync after both sides are updated, once, with no duplicate and no `IDEMPOTENCY_PAYLOAD_MISMATCH`.
- AC-7 Requests with no approver field behave exactly as today.

## 6. Out of scope
Shift open and close approvals (the Cashier preset holds both permissions); a clearer message on the till for refused records; the till's "1 waiting" counter while two were refused; showing the approver on dashboard pages; checking the PIN on the cloud.
