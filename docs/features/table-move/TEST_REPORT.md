# Test report, 2026-12-29
macOS, uncommitted tree on `e8df7abc`.

| Command | Result |
|---|---|
| Till: every stage of `scripts/check.sh`, run in parallel lanes (part of the PostgreSQL suites in an identical copy with its own test database) | all stages exit 0: 7,114 passed (shared till 3,457 + 1,206 on PostgreSQL, offline app 874 + 6, cloud app 340 + 218, waiter link 37, waiter app 72, SQLite 441 + 463), 34 skipped |
| Server: `vendor/bin/phpunit`, all 163 files in 4 parts, SQLite, throwaway `APP_KEY` | 1,848 passed |
| New: `PosTableMoveTest` 12, `platform_table_move_test` 17, `change_table_test` 3 | passed; with the till fix switched off, 14 of the 16 till tests written at that point failed |

Not tested: the row locks on PostgreSQL (reviewed by reading), the bill request sent during a move, a real till, a real phone, printing.

## XORD-184, 2026-12-29
| Command | Result |
|---|---|
| `vendor/bin/phpunit`, all files in 4 parts, SQLite, final code | 1,859 passed |
| `vitest run` (no web code changed) | 366 passed |
| Check switched off, before the review fixes | 2 of the 3 new `PosTableMoveTest` tests failed |

New: 3 tests in `PosTableMoveTest`, 1 in `OrderTableAssociationTest`. Not tested: the locks on PostgreSQL.

## XORD-197, 2026-12-30
macOS, uncommitted tree on `d623f585`. **Run in a scratch copy of `apps/xorder-pos`**, because `packages/shared_module` does not compile in place (unfinished, uncommitted tender-account-links: six errors); the copy has placeholders for the missing members and the two changed files copied in.

| Command | Result |
|---|---|
| `flutter test test/data/platform_table_move_test.dart` (cloud app) | 21 passed |
| The same with the fix line removed | 3 of the 4 new tests failed (the fourth checks the guard is kept) |
| `flutter test` (whole cloud app, SQLite) | 398 passed, 15 skipped |
| `flutter test test/features/change_table_test.dart` (shared till) | 7 passed |
| `flutter analyze` on the two changed files | no errors (lint infos only) |

New: group "an order saved on its table, with nothing sent" in `platform_table_move_test.dart` (4 tests); the fake platform now takes a `remove` op.

By hand, before the fix (2026-12-30, local server): move of an unsent order worked, Send round at the new table was refused twice. **Not tested after the fix:** on a real till; payment end to end through `PlatformSettlingOrders` and the server (only its first step, `sendAll`, is covered); `scripts/check.sh` and the PostgreSQL suites (cannot run until the tree compiles); whether the old table still looks busy on the real server.
