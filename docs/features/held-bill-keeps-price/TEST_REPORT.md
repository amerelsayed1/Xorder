# Test report: XORD-185 and XORD-187

**Date:** 2026-12-29. **Code:** `e8df7abc` plus uncommitted work.

## Criteria

| Criterion | Proved by |
|---|---|
| AC-1 | `change_table_test`: top bar in English and Arabic, and Home |
| AC-2 | `parked_ticket_codec_test`, group "a menu changed while parked"; `floor_two_tills_test`, "a menu price change moves no sent item" (PostgreSQL and SQLite) |
| AC-3 | Same group, "an unsent line follows the menu"; same two-till test |
| AC-4 | Same group: a bill saved without a tax group, and one without the item's own size price |
| AC-5 | `change_table_test`, "an unsent order still switches"; `floor_two_tills_test`, "a sent order still switches to takeaway on a branch till" |
| Stock | `floor_two_tills_test`, "a counted item sent on one till and paid on another leaves stock"; it fails with the fix removed |

## Full till check
The stages of `scripts/check.sh`, run in parallel (database stages in copies of the same code):

| Stage | Result |
|---|---|
| Shared, unit | 3,474 passed, 9 skipped |
| Shared, SQLite | 445 passed, 16 skipped |
| Shared, PostgreSQL | Half 1: 623 passed, 1 skipped. Half 2: 584 passed, **3 failed**, see below |
| Cloud till: unit / PostgreSQL / SQLite | 346 / 218 / 469 passed (8 skipped) |
| Offline till: unit / PostgreSQL | 874 / 6 passed |
| Waiter app | 72 passed |
| Analyzer: shared, cloud, offline | exit 0 (notices only) |

**The 3 failures** came from splitting the PostgreSQL stage in two: `pg_archive_restore_test` and `install_provisioning_test` have steps that need the ones before them. Run whole, both files pass (5 and 4 tests).

After this run one check was added to the size test (saved and read twice); that file was run again, 41 passed. Not run: the waiter link package, which did not change.

## In the app (apksim 0.109.0, Arabic, throwaway local server)
- Cloud till: coffee with oat milk sent to table 2 at 22.00. Tapping Takeaway, then Delivery, left it on the table at 22.00 with the reason shown. The server still had one open table and no takeaway order. Screenshot: `img/sent-order-stays-on-table.png`.
- Cloud till: an unsent burger on table 1 switched to takeaway as before.
- Offline till: debug build opens on its "not set up" screen.

## Not done
- The Offline till's price rule was not tried on screen: that app is not set up in apksim. Tests cover it with two tills on one database.
- No real device, no release build, no English in the app (covered by tests).
