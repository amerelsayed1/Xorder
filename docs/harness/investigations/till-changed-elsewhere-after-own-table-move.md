# till-changed-elsewhere-after-own-table-move: payment refused as "changed from another device" after the till's own Change table

Status: investigated · 2026-12-30 · Confidence: **confirmed** for the mechanism (reproduced, and read from the running build) · Verified against: `9620cb68` + uncommitted work (XORD-160 and XORD-180 are both uncommitted)

Known finding: this is **XORD-160**, seen from the payment window. Its fix exists in the working tree but was in neither the running till nor the local server.

## 1. Symptom
- XOrder POS - Cloud, debug build on macOS, Arabic. An order is sent to the kitchen, "Change table" moves it to Table 5, then Cash 210.00 is collected.
- Actual: "تم تعديل الطاولة Table 5 من جهاز آخر، فلم يُسجَّل هذا الدفع…". No other device was in use.
- Expected: the order moves to Table 5 and can be paid there.

## 2. How it was reproduced
Throwaway test in the session scratchpad (nothing left in the repo). It uses the fake platform of `platform_table_move_test.dart`, does the running build's move (`release`, then `attachTable`), then pays through `PlatformSettlingOrders`. The fake settle answers 409. `flutter test <scratchpad>/old_move_test.dart`:

```
moves told to platform: 0
on screen: T6; platform tables: [5]
changeTo=null isGone=false versionToPay=null
sendAll threw: ParkedTicketChanged
payment result: CheckChangedElsewhere
after refresh: T5=1 line(s), T6=null
```
(T5 is the old table and T6 the new one in the test.)

## 3. Root cause
**Cause.** In the running build, `TicketController.moveTo` only lets go of the old table on the till and seats the ticket at the new one. The platform is never told, so the order and its visit stay on the old table.

**How that becomes this message.**
1. Payment first saves the bill to the new table. `PlatformParkedStore.save` remembers which visit the ticket belongs to, finds a different visit (none) on the new table, and throws `ParkedTicketChanged` (the `meant != null && known?['visit_id'] != meant` check).
2. `PlatformSettlingOrders.submit` asks the platform whether this sale was already paid. It gets 409 and throws `CheckChangedElsewhere`.
3. `PaymentScreen._record` shows `paymentCheckChanged`, the only text for that exception. It assumes another device.

**Contributing conditions.**
- The till was built and started on 2026-12-29 at 06:23. The table-move code was written after that (`table_mover.dart` 06:50, `providers.dart` 12:46), and the process was not restarted.
- The local server on `localhost:8080` predates the move route as well.

## 4. Evidence and alternatives ruled out
- The running build's `kernel_blob.bin` embeds its source. It has the old `Future<bool> moveTo`, no `TableMoveFailed`, no `heldElsewhere`, and the exact old message text from the screenshot. The working tree has different wording.
- `POST localhost:8080/api/pos/tables/1/move` answers 404; `/settle` answers 401. The move route is absent there. That the till talks to this server is inferred from the debug default (`platform_endpoint.dart`), not read from its settings.
- Current source: `platform_table_move_test.dart` 17 passed, `change_table_test.dart` 7 passed, `PosTableMoveTest` 15 passed (220 assertions, SQLite, throwaway `APP_KEY`; without a key it fails with `MissingAppKeyException`).
- A real second device is not needed: the reproduction has one till only.

## 5. Impact
- Cloud till with tables (restaurants, cafés with tables). Not the Offline till; not venues without tables.
- **Money:** nothing was recorded on the platform or the till. The order is still open and unpaid on the **old** table. A card charged on a separate terminal would be charged without a recorded sale; cash was not recorded.
- `git show HEAD:…/routes/api.php` has no move route, so any server built from committed code has the same bug. Production was not checked.
- No tenant or permission exposure.

## 6. Fix options
1. **Run the code that already fixes it** (recommended): rebuild the local server, then rebuild and restart the till. Server first. With a new till on an old server the move is refused and the order stays on its table (BR-4), so the false message goes away but the move does not work.
2. Reword the message so it does not name "another device" when this till cannot know that. **Done 2026-12-30** for the payment refusal (`paymentCheckChanged`) and the refused save, void or move (`tableChangedElsewhere`), in both languages; `plain_wording_test.dart` checks both. XORD-191 (open) can still lead a single till to a refused save.

Must not change: the visit and version guards. Here they stopped a payment against a table the platform holds no order for.

## 7. Tests the fix needs
The move itself is covered by the three suites in section 4. Missing: one test that moves a sent order and then **pays** it through `PlatformSettlingOrders` on the till side (`apps/xorder_pos_cloud/test/data/platform_table_move_test.dart`). The server side of that is covered (`test_the_whole_check_moves_and_is_paid_at_the_new_table`).

## 8. Approvals the fix needs
- Rebuilding the local server applies any new migrations if its start-up does so: owner's go-ahead.
- Committing XORD-160 and releasing it: server first, then tills, after `/release-check`.

## 9. Open questions
- Which table the order came from: not visible in the screenshot. It should still show the bill.
- The move followed by a payment was not run in the real app, nor on PostgreSQL.
