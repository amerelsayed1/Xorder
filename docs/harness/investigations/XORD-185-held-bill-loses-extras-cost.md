# XORD-185 — A sent item is priced again from the menu when its bill is read back
Status: investigated, fixed 2026-12-29 (uncommitted, `docs/features/held-bill-keeps-price/`) · 2026-12-29 · Confidence: confirmed (tests in a scratch copy) · Verified against: monorepo `e8df7abc` plus uncommitted work (XORD-160, 180, 181)

`S:` is `apps/xorder-pos/packages/shared_module/lib/`, `C:` is `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/`.

## 1. Symptom
Cloud till: a sent burger at 15.00 with its extra comes back at 10.00 after its bill is held. Expected: 15.00.

Steps: open a table whose order was sent, tap **Takeaway** in the top bar, press Hold (F4), reopen the bill.

## 2. How it was reproduced
Throwaway tests in a scratch copy; nothing was added to the project.

| Case | Expected | Actual |
|---|---|---|
| A. Platform sent line, 15.00 with an extra, menu 10.00, saved and read back | 15.00 | **10.00** |
| B. The till's own table bill, sent at 15.00, then the item goes up 2.00 on the menu | 15.00 | **17.00** |
| B. Same, the item goes down 2.00 | 15.00 | **13.00** |
| B. Same, the extra goes up 2.00 | 15.00 | **17.00** |
| C. Sent cloud table bill switched to takeaway and held | One bill | **Two bills, one sale id.** Platform told nothing; table still open, also after the takeaway is let go as paid |
| D. The same through the real sale screen (tap Takeaway, F4) | Refused | **Allowed:** `held=1 onTables=(12)` |
| E. Server, takeaway line without option ids, menu 10.00, till charged 15.00 | n/a | **HTTP 422, nothing stored** |
| E. Same, till charged 10.00 | n/a | HTTP 201, total 10.00 |

E ran on the API's SQLite test setup.

## 3. Root cause
Two separate faults meet.

**Cause 1: a sent item is priced again on every read.** `ParkedTicketCodec._line` (`S:data/postgres/parked_ticket_codec.dart`) looks up the live product and options first and uses the saved ones only when they are gone from the menu. The saved 15.00 is in the row but ignored. The file's own header says the bill "must not change because head office edited the menu"; the only test of that deletes the product, so the gap was not seen.

**Cause 2: the top bar lets a sent table order leave its table.** `TicketController.setOrderType` (`S:app/providers.dart`) has no check, so the bill loses its table. "Sell without a table" on the floor already refuses this for the same reason (`heldElsewhere`, `S:app/router.dart`, XORD-160). With no table, `C:platform_parked_store.dart` saves the bill in the till's own file, where cause 1 applies.

**Why the extra is what disappears:** the platform sends a sent line's extras by name, already inside its price. The menu price has no extra in it.

## 4. Evidence and alternatives ruled out
- XORD-181 did not cause it: the live-first lookup is older, and case B has no named extras.
- Refreshing table bills on a cloud till is not affected: `_lineFrom` freezes sent lines at the platform's price.
- **Keeping 15.00 on the till is not enough for the cloud case.** For an order with no table, `PosPricingEngine` ignores the till's price and works out its own from the option ids, which this line does not have. It gets 10.00 and refuses a 15.00 payment (E). So cause 2 needs its own fix.

## 5. Impact
- **Cloud till:** the guest pays without the extras. If the bill is paid straight after the switch, without holding, the guest pays 15.00 and the server refuses the sale. The table also stays open. Paying it later is refused because its sale id is used (`PosTableCheckService::settle`; read from code, not run).
- **Offline till, wider than reported:** a menu price change can move the price of food already sent, up or down, on any open table. It shows when the bill is next read: after a restart, on another till, or after the bill changes. Filed as **XORD-187**.
- Restaurants and cafés with tables. Counter-only cafés, food trucks and cloud kitchens have no sent lines, so no effect.
- No tenant or permission exposure. Data already stored was not looked at.

## 6. Fix options
1. **Refuse the switch only.** Closes the cloud route; the offline price change stays.
2. **Freeze sent prices only.** Fixes the offline till; on the cloud till it turns a silent undercharge into a refused sale.
3. **Both (recommended).** Plan: `docs/features/held-bill-keeps-price/TECHNICAL.md`.

Must not change: unsent items keep following the menu (the server prices them that way), the server, the database schema.

## 7. Tests the fix needs
Cases A to D as permanent tests, a size with the item's own price, and an unsent item that still follows the menu. Suites: `parked_ticket_codec_test`, `change_table_test`, `floor_two_tills_test`, then `scripts/check.sh`.

## 8. Approvals the fix needs
It changes prices shown on open bills and blocks a button in one case, so the owner approves first. No migration, contract or server change.

## 9. Open questions and what could not be verified
- Not tried in the running app or on a real device. Case D drives the real sale screen with a stand-in for the platform.
- **Unsent** items already saved on a cloud table have the same way out: the switch leaves them on the table too. Their price is right. Not covered by this fix.
- On the Offline till, a sent table bill switched to takeaway and held looks as if it is also listed twice until paid (`PostgresParkedTickets.save` writes a new row; read, not run).
