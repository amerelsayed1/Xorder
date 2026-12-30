# till-send-refused-after-moving-unsent-saved-order: after "Change table" on an order saved but not yet sent, the cloud till refuses every save at the new table

Status: investigated · 2026-12-30 · Confidence: **confirmed** (reproduced by hand and in a throwaway test; the refusing check identified; a prediction from the cause checked) · Verified against: workspace `d623f585` + uncommitted work (the table-move code, XORD-160 and XORD-180, is itself uncommitted)

Finding: **XORD-197**. Fixed (uncommitted) on 2026-12-30 with option 1 of section 6; see `docs/features/table-move/TECHNICAL.md` section 6 and `TEST_REPORT.md`. Related, not the same: XORD-160 (move of a *sent* order, fixed uncommitted), XORD-191 and XORD-193 (other routes that put a saved bill on a new table or no table), and `till-changed-elsewhere-after-own-table-move.md` (the same guard, reached by an older build).

## 1. Symptom
- XOrder POS - Cloud, debug build on macOS, Arabic, local server `localhost:8080`, restaurant `elmenzlawy`, one till, no other device acting on these tables.
- Steps: a table has an order that was saved to it but not sent to the kitchen (Table 3, one item, 440.00, shown as occupied on the floor). Open it, press "تغيير الطاولة" (Change table), pick the empty Table 5. The order shows under Table 5. Press "إرسال الجولة" (Send round, F4).
- Actual: toast "الطاولة Table 5 لا تطابق هذا الحساب. راجع الحساب ثم حاول مرة أخرى." (`tableChangedElsewhere`). Pressed twice, refused twice. The order cannot be sent.
- Expected: the round is sent from Table 5.

## 2. How it was reproduced
By hand on 2026-12-30 (steps above), then in a throwaway test. The till's working tree does not compile (unfinished, uncommitted "tender account links": six errors in `packages/shared_module`), so both were run from a scratch copy of `apps/xorder-pos` with placeholders for the missing members; nothing was changed in the repository.

The test is `platform_table_move_test.dart` with one case added (fake platform of that file):

```dart
test('REPRO: unsent order already saved on its table, moved, then saved again', () async {
  await start();
  till.read(ticketProvider.notifier)..reset()..attachTable(t7)..addProduct(coffee);
  expect(await floor().park(bill()), ParkOutcome.parked);   // saved on the first table
  expect(floor().heldElsewhere(bill()), isFalse);            // nothing sent
  expect(await moveTo(t6), TableMove.moved);
  expect(await floor().park(bill()), ParkOutcome.parked);    // fails
});
```

`flutter test test/data/repro_move_then_send_test.dart --plain-name REPRO` (scratch copy), real output:

```
after first park: platform tables=[5, 7] visits=[5:90, 7:57]
after move: ticket table=6 platform tables=[5, 7] moves=0
park at the new table => ParkOutcome.changedElsewhere; platform tables=[5, 7]
  Expected: ParkOutcome:<ParkOutcome.parked>
    Actual: ParkOutcome:<ParkOutcome.changedElsewhere>
```

## 3. Root cause
**Cause.** `PlatformParkedStore` remembers, per ticket id, the platform visit that ticket was saved to (`_ticketVisit`, `apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:270`, set at `:863` after a successful save). When an unsent order is moved, that memory is never cleared or re-pointed, so the ticket arrives at the new table still tied to the old table's visit.

**The path.**
1. Saving the order on Table 3 sets `_ticketVisit[ticket.id]` to Table 3's visit (`:860-864`).
2. `TicketController._moveTo` (`packages/shared_module/lib/app/providers.dart:2389-2416`) sees no sent lines, so `heldElsewhere` is false and it takes the local branch: `parked.release(state)` then `attachTable(table)` (`:2413-2415`). The ticket keeps its id.
3. `release` is `settle` (`providers.dart:1438`, `:1407-1436`), which calls the store's `remove` (`platform_parked_store.dart:1316-1389`). `remove` takes the drafts off the old table and forgets the table (`_known`), but leaves `_ticketVisit[ticket.id]` as it was.
4. Send round (`sale_screen.dart:566`) saves the ticket through `OpenTicketsController.park` (`providers.dart:1306-1343`) into `PlatformParkedStore.save`. There `meant = _ticketVisit[ticket.id]` is the old visit, the new table has no visit, and the guard `meant != null && known?['visit_id'] != meant` throws `ParkedTicketChanged` (`platform_parked_store.dart:781-785`).
5. `park` maps that to `ParkOutcome.changedElsewhere` (`providers.dart:1332-1334`); the sale screen shows `tableChangedElsewhere` (`sale_screen.dart:636-641`).

**Symptom vs cause.** The message says the table does not match the bill; nothing on the platform changed. The till refuses its own ticket because of its own stale note.

**Contributing condition.** The order must have been saved to its table at least once before the move (parked, or left for the floor and reopened). An order rung up and moved in one go has no remembered visit, which is why the existing test "an order with nothing sent moves as before, without the platform" passes.

## 4. Evidence and alternatives ruled out
- A probe print in the scratch copy, at the guard: `PROBE save(table 6): ticket visit remembered=57, table visit known=null -> ParkedTicketChanged`. The other refusals in `save` (`outdatedVersion`, `_visitClosed`, `_isOlder`, a 409 from the platform) were not the one that fired; the platform is never asked (`platform tables` unchanged).
- Prediction: if the cause is the stale `_ticketVisit` entry, dropping it in `remove` makes the save succeed. Checked in the scratch copy only (one probe line, then reverted): the repro prints `park at the new table => ParkOutcome.parked; platform tables=[5, 7, 6]` and the whole file passes, `+18: All tests passed!`.
- Not a second device: the till's settings show one terminal on `localhost:8080`, and the test has one till.
- Not the old build of the earlier report: this run was built on 2026-12-30 from the current tree.
- Not the server: `PosTableMoveTest` 15 passed (220 assertions, SQLite); the refusal happens before any request.

## 5. Impact
- **Who:** Cloud till only (`PlatformParkedStore`). Restaurants and cafés with table service. Not the Offline till (PostgreSQL store, no visits), not venues without tables.
- **What:** after such a move the order cannot be sent, and since paying saves first, very likely cannot be paid from that screen either (payment not tried by hand here). The cashier's way out is to clear the order and ring it up again at the new table.
- **Money and order integrity:** nothing wrong is recorded; the till refuses. The risk is operational: an order the kitchen never receives during service, with a message that blames the bill.
- **Data:** no rows written wrongly. See section 9 for the old table.
- No tenant, permission or contract exposure. The move endpoint (POS-BE-040) is not involved: an unsent order never reaches it.

## 6. Fix options
1. **Forget the ticket's visit when it leaves its table unsent (narrowest).** In `PlatformParkedStore.remove`, drop `_ticketVisit[transactionId]` on the path that removes drafts. The ticket then seats at the new table like a new one. Trade-off: `remove` also serves pay, void and discard; for those the ticket is finished, so forgetting its visit should be harmless, but each caller needs a look, and the "payment answer lost" paths (XORD-157) must still recognise their own visit.
2. **Give the store an explicit "leaving this table" call** used only by `_moveTo`, separate from `remove`. Clearer intent, no effect on pay or void; slightly more surface (`ParkedStore` or `TableMover`).
3. **Send unsent-but-saved orders through the platform move too** (`heldElsewhere` true whenever the table has a visit for this ticket). One code path for every move, and the visit moves with its drafts. Trade-off: needs the server to accept a move of a visit with only drafts (not verified), and an offline till could then not move an unsent order at all.

Must not change: the visit and version guards themselves (they stop saves onto a re-seated table), POS-BE-040, money rules, any schema.

## 7. Tests the fix needs
- The repro in section 2, in `apps/xorder_pos_cloud/test/data/platform_table_move_test.dart`: save unsent, move, save again; then also pay at the new table through `PlatformSettlingOrders`.
- The same steps with the floor refreshed between move and save, and with the till offline during the move.
- Run: `platform_table_move_test`, `change_table_test`, the cloud app suite on SQLite, and `scripts/check.sh` once the tree compiles.
- Why the suites missed it: the only unsent-move test never saves the order before moving it.

## 8. Approvals the fix needs
Till code only: no migration, no contract change, no server change, any rollout order. Owner's go-ahead to implement; commit and release as usual. The working tree must compile first (the unfinished tender-account-links work), or the fix cannot be tested in place.

## 9. Open questions and what could not be verified
- **The old table after the move.** In the fake platform the old table still exists after its drafts are removed (`platform tables=[5, 7]`). Whether the real server keeps an open, empty visit there (so the table still looks busy, as in XORD-193) was not checked against the running server.
- Paying a moved, unsent order was not tried by hand; expected to be refused by the same guard.
- Moving an order that has both sent and new unsent items goes through the platform move and was not tried by hand in this session.
- PostgreSQL behaviour of the server is not involved here and was not exercised.
- During the hand test some of my first clicks were made from stale pictures of the window; the state of other local test tables (Table 1, Table 4) may have been changed by them or by the owner. Local test data only.
