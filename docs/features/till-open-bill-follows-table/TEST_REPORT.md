# Test report: XORD-180, XORD-181, XORD-182

## Stages 1 and 2, XORD-180 (2026-12-29)

Final code, together with XORD-160.

| Command | Result |
|---|---|
| Till: every stage of `scripts/check.sh`, run in parallel lanes (part of the PostgreSQL suites in an identical copy with its own test database) | all stages exit 0: 7,114 passed (shared till 3,457 + 1,206 on PostgreSQL, offline app 874 + 6, cloud app 340 + 218, waiter link 37, waiter app 72, SQLite 441 + 463), 34 skipped |
| `floor_two_tills_test` (two tills, one table) | in the run above on PostgreSQL and on SQLite |
| Fixes switched off on purpose | the tests for the next guests' payment, the outage after a save, the void and the split cash each failed |

Not done: two real tills, a card machine, printing, Windows, the apksim run of the plan's section 5.

## Stage 4, XORD-182: Android builds (2026-12-29)

macOS, uncommitted tree on `feat/floor-sections-timers` (`e8df7abc`). The builds started after the stage 1 edits; XORD-180 work continued in the same tree while they ran.

| Command | Result |
|---|---|
| `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter build apk --debug` | exit 0, `app-debug.apk` built |
| `cd apps/xorder-pos/apps/xorder_pos_offline && flutter build apk --debug` | exit 0, `app-debug.apk` built |

Opened in apksim 0.109.0 (1280x800, Arabic) from these same two files:

- Cloud: opens on its start screen with the test till's saved data from an earlier build; Sign in opens the username and PIN screen. The test server was off, so it showed "not connected"; sign-in was not tried.
- Offline: opens on the "not set up" welcome screen; the dark mode button works. Twelve taps on the logo open setup, step 1 of 7.

Not done: a real Android device, a release build, completing setup or selling on these builds, the Offline app on the old versions.

## Stage 3, XORD-181

2026-12-29, uncommitted tree on `feat/floor-sections-timers` (`e8df7abc`), on top of the finished XORD-180 and XORD-160.

Every stage of `scripts/check.sh`, run in parallel lanes on the real tree, all exit 0. The waiter link package's tests were run separately; its analyzer was not re-run, as nothing in it changed.

| Stage | Passed | Skipped |
|---|---|---|
| shared till, no database / PostgreSQL / SQLite | 3,463 / 1,207 / 442 | 9 / 1 / 16 |
| cloud app, no database / PostgreSQL / SQLite | 346 / 218 / 469 | 0 / 0 / 8 |
| offline app, no database / PostgreSQL | 874 / 6 | 0 |
| waiter app, waiter link | 72, 37 | 0 |

| AC-8 | Test |
|---|---|
| Names in both languages on the bill line and the receipt data, price unchanged, no made-up id | `platform_parked_store_test`, group "the extras of a sent line" |
| Kept on an item deleted from the menu; unsent item whose option left the menu keeps its id; saving again sends nothing; discount stays on its line | same group |
| Stored order: names, empty `modifier_ids` | `floor_two_tills_test` "extras known only by name are stored by name, with no id" (PostgreSQL and SQLite) |
| Held bill: name, no id | `parked_ticket_codec_test` "an option known only by name is held by name, with no id" |
| Receipt and reprint: different extras stay apart, tap order does not split a dish, merged lines keep Arabic name, extras and note | `receipt_merge_test` |

Seen in apksim 0.109.0 with a build of this code and a local test server, in Arabic: a sent coffee with oat milk shows the extra at 22.00 on the bill, was paid at 57.00 for the table, and shows the extra on the receipt preview (`docs/testing/reports/2026-12-29-waiter-apksim/img/xord-181-till.png`, `xord-181-receipt.png`). The Offline build opens.

Independent review: two findings in this change, fixed with tests (tap order split a dish on the receipt; a held bill stored id 0).

Not done: paper print, a real device, the English screen in the simulator (covered by tests), a round queued offline whose option is missing from the till's menu (it can show fewer names until the platform answers).
