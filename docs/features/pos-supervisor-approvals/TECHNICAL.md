# Technical — pos-supervisor-approvals
Status: **built as planned, tested locally, committed 2026-12-30, not deployed** · 2026-12-28 · Rules and criteria: [FEATURE.md](FEATURE.md)

## As built
- The shared check is `apps/xorder-cloud/apps/api/app/Services/PosApprovalService.php`, used by `PosOrderService`, `PosRefundService` and `PosShiftService`. An approved cash movement also writes the audit action `pos_cash_movement.approved`.
- Till: `outbox_drain.dart` sends the approvers and leaves the field out when the approver is missing or is the cashier. Restoring a menu price also records who approved it (`ticket_engine.dart`, `price_override_dialog.dart`), which was not in the plan.
- Tests: `PosSupervisorApprovalTest.php` and `approval_drain_test.dart` (new files), not extensions of the files named below.

## Contract (additive; POS-BE-039)
| Endpoint | New optional field |
|---|---|
| `POST /api/pos/orders` | `lines.*.discount.approved_by_user_id`, `lines.*.price_override.approved_by_user_id`, `order_discount.approved_by_user_id` |
| `POST /api/pos/cash-movements` | `authorized_by_user_id` |
| `POST /api/pos/refunds` | none: `authorized_by_user_id` exists; its meaning changes from "recorded" to "recorded, and may authorise" |

No approver goes into the idempotency hashes, so a retry of a queued record still matches. Response shapes do not change.

## Stage 1 — cloud
1. One shared check for "cashier or approver holds the permission", modelled on `PosFreeBillService::resolve`. It must not make the approver the audit actor.
2. `PosOrderService::create`: the cashier needs `pos.operate`; each discount and price change is then checked with its own approver. Store approvers in `orders.pos_meta.approvals` and in the `pos_order.created` audit entry. No migration.
3. `PosRefundService`: use the approver already sent. No migration.
4. `PosShiftService` cash movement: accept and store the approver. **Migration, additive:** nullable `pos_cash_movements.authorized_by_user_id` with a foreign key to `users` (`nullOnDelete`). On PostgreSQL this takes a short lock on that table and `users`; reviewed by reading only, because tests run on SQLite.
5. Request rules for the new fields; `BACKEND_TO_POS.md` in both copies (POS-BE-010 text says "never gated" and must be corrected).

Tests: extend `PosOrdersTest`, `PosRefundsTest`, `PosShiftActorTest` for AC-1 to AC-7, with the tenant boundary, wrong-permission approver, and replay before and after.

## Stage 2 — till
`apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/outbox_drain.dart` only; no till migration, because the approvers are already stored.
1. `_linesFor` and `_orderDiscountFor`: read and send the approver of each discount and price change. The PostgreSQL and SQLite versions of the query both change.
2. `_cashMovementEvent`: send `approved_by_id`.
3. If a manager applied the discount on a ticket the cashier later closed, there is no approval row: send `applied_by` (or the event's `user_id`) when it differs from the cashier.
4. Several discounts can be added together into one amount on the wire. The till sends the latest approver; the others stay in the till's own records.

Tests: `outbox_drain_test.dart` and `cloud_refunds_test.dart`: approver sent when there is one, field left out when there is none, manager-applied case, both SQL dialects where the suite covers them.

## Rollout
Cloud first, then tills. Neither order loses data:
| | Old till | New till |
|---|---|---|
| Old cloud | Refused, as today | Extra fields ignored; refused, as today |
| New cloud | Refunds work; discounts, price changes and cash movements still refused | All work |

The till rebuilds each request from its database on every sync, so sales and refunds already waiting clear after both updates (AC-6). Records marked "held" need a person to press Retry. **A cash movement refused before the update cannot recover once its shift is closed:** the cloud answers `SHIFT_NOT_OPEN`.

Rollback: revert the cloud code and leave the nullable column. Tills go back to today's behaviour.

## Risks
- The cloud trusts the till's word that the supervisor approved; it cannot check the PIN. This is already true for free bills and table discounts, and requests naming no person already skip these checks.
- A supervisor suspended before the till syncs gives 422 and the record is held, unless the cashier holds the permission (BR-3 exception).
- `PosOrderService.php` and `outbox_drain.dart` also held uncommitted work from another session (XORD-152, XORD-153). This change was committed without it on 2026-12-30.

## Checks
`php artisan test --filter 'PosOrdersTest|PosRefundsTest|PosShiftActorTest|PosFreeBillTest'`, then the full API suite; `flutter analyze` and `flutter test` for the two files, then the till app's suite; last, the same two-person sale on a real till.

## Open items
- Custom amounts on table bills still fail for a cashier even with approval (found by reading: `WaiterCheckService`, `open_item_dialog.dart`).
- Table discounts still send the supervisor as the acting person.
- An approver named when the cashier did not need one is stored without a permission check.
- Existing before this change: a counter line with no known `menu_item_id` at a till-supplied price needs no `pos.price_override` (`PosPricingEngine.php:92-109`).
- `pos_cash_movements.authorized_by_user_id` has no index.
- Fixed after the first live test and checked on the real till on 2026-12-28: the orders list kept showing a refunded sale as paid. Cause and fix: `docs/harness/investigations/till-refresh-queue-stuck-after-shift-open.md`.
- Cash in opens only with F11, which macOS uses for Show Desktop.

Committed 2026-12-30; nothing is pushed or deployed to production.
