# Till stops refreshing after a shift opens
2026-12-28 · working tree on `e8df7abc` · **Fixed; committed 2026-12-29, not released.** Checked on the real elmenzlawy till.

## Symptom
On the elmenzlawy cloud till, a refund was issued and accepted by the cloud, but the orders list and the open order kept saying "paid", with the Refund button still active, until the screen was reopened. Seen on two separate runs.

## Root cause
1. A cloud shift pins its own tax settings when it opens, so `taxConfigProvider` changes.
2. The live ticket (`TicketController` in `packages/shared_module/lib/app/providers.dart`) listened to `taxConfigProvider` and to `liveTaxConfigProvider`, which is built from it. Its listener read its own `state`, which made Riverpod 2.6 rebuild `liveTaxConfigProvider` while still walking that provider's dependencies.
3. That threw `ConcurrentModificationError`. Riverpod does not reset its refresh queue after a throw, so nothing invalidated afterwards was re-read on screen until the app restarted.

Evidence: the same error and stack are in the till's log at the moment the shift opened, before the refund. Listening to the ticket alone reproduced it 10 times out of 10; none of the other 11 providers tried did.

## Reach
Any cloud till whose shift opens with tax settings that differ from the ones in use before. Every screen that relies on `ref.invalidate` was affected, not only orders. Money and syncing were not: the refund was stored and sent once. The till also refuses to refund more than is left on an order.

## Fix
The ticket listens to one provider holding both settings (`_ticketMoneyProvider`), which changes after both have settled. Which ticket follows which setting is unchanged.

## Tests
- `test/features/refund_refreshes_orders_test.dart` (new): shift opens, supervisor-approved refund, list and open order say refunded.
- `test/features/shift_pinned_money_test.dart`: one new case, the till can still refresh after a shift opens.

Both failed before the fix and pass after it.

## Checked on the real till (2026-12-28, 21:30-21:32 UTC)
Same till and restaurant as the failure, restarted with the fix. Shift 11 opened, one 15.00 EGP water sold (MAIN-2026-000024), refunded by the test cashier with the test supervisor's approval.
- In the screenshot two seconds after the refund, the row and the open order both said refunded, the day's totals had dropped by 15.00 and the Refund button was disabled, without reopening the list.
- The cloud holds one order (41) and one refund (CN-MAIN-2026-000003), with the cashier and the approver on it.
- The shift closed with 500.00 expected and 500.00 counted.
- Clean-up: both test people suspended with their PINs replaced; no shift left open.

## Not proven
- The "setState during build" errors logged in the earlier run are probably a result of the stuck queue; not confirmed.
