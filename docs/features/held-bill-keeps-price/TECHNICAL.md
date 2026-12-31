# Technical plan: XORD-185 and XORD-187, a sent item keeps its price

**Status:** approved and built 2026-12-29, uncommitted. Results: `TEST_REPORT.md`.
**Root cause:** `docs/harness/investigations/XORD-185-held-bill-loses-extras-cost.md`. **Source checked:** `e8df7abc` plus uncommitted work.
`S:` is `apps/xorder-pos/packages/shared_module/lib/`.

## 1. Acceptance criteria
- **AC-1** On a cloud till, an order already sent cannot be switched to a type without a table. The bill stays as it was and the cashier is told why, in Arabic and English.
- **AC-2** A sent item keeps the price it was sent at, extras and size included, however often its bill is saved and read, on both tills.
- **AC-3** An unsent item still follows the menu.
- **AC-4** Bills saved by the current version still open.
- **AC-5** Unchanged: switching type on an unsent order, and on any order on the Offline till.

## 2. Stages
### Stage 1: the order stays on its table (AC-1, AC-5)
- `S:app/providers.dart`, `TicketController.setOrderType`: change nothing when the new type has no table and `OpenTicketsController.heldElsewhere` is true. One check, so the top bar and Home share it.
- `S:features/sale/widgets/pos_top_bar.dart`: show the existing message `sentOrderNeedsTable`. No new text needed.
- Tests: `change_table_test.dart`, tap Takeaway on a sent bill in both languages; unsent and offline bills still switch.

### Stage 2: sent prices are frozen (AC-2, AC-3, AC-4)
- `S:data/postgres/parked_ticket_codec.dart`, reading: a sent line uses the saved product and options instead of the live ones. An older bill without a saved tax group takes the live one.
- Same file, writing: a new key, `size_price_minor`, holds the item's own price for a size. Without it a frozen size could come back at the shared library price. A bill saved without the key takes the menu's.
- A sent item is still counted in stock as the menu says now (`isStocked`), not as saved. Found in review: without this, an item sent on one Offline till and paid on another did not reduce stock.
- Tests: `parked_ticket_codec_test.dart` (report cases A and B, size, unsent, older bill) and `floor_two_tills_test.dart` (price changed on the menu, read by a second till, both engines).

### Stage 3: full check and documents
`scripts/check.sh`, a try in the simulator, then the tracker and `TEST_REPORT.md`.

## 3. Impact
- Tills only: no server, contract or schema change. The saved bill gains one key that older tills ignore.
- **Update all Offline tills of a branch together.** An old till still shows the menu price, and if it saves the bill, that price stays.
- A sent item also keeps its name and tax group from when it was sent.
- Rollback: each stage can be reverted alone; saved bills stay readable.

## 4. Risks
- **Bills already held this way on a cloud till.** After the update they show the right 15.00, but the server would refuse that payment. Pay or clear held takeaway bills that contain sent items before updating.
- A cashier can no longer turn a sent cloud table order into a takeaway. They pay it on the table, or move it to another table. A real "convert to takeaway" needs server work.

## 5. Not included
Filed as XORD-191, XORD-192 and XORD-193.

## 6. Approved
Both fixes, by the owner on 2026-12-29, with the rule: **sent items keep their price; unsent items follow the menu.**
