# Test report: pos-reconnect-sync

2026-12-28/29 · working tree on `e8df7abc` (also holds other uncommitted work) · macOS, local machine only

## Automated (final code, after the review fixes)
| Suite | Command, from `apps/xorder-pos` | Result |
|---|---|---|
| Shared till | `cd packages/shared_module && flutter test` | 3,286 passed, 85 skipped |
| Cloud till, SQLite | `cd apps/xorder_pos_cloud && POS_TEST_ENGINE=sqlite flutter test` | 512 passed, 8 skipped |
| Offline till | `cd apps/xorder_pos_offline && flutter test` | 872 passed, 1 skipped |
| Sending queries on PostgreSQL | six `test/data` files with `POS_PG_*`, `--concurrency=1` | 122 passed |
| Analyzer | `flutter analyze` in `apps/xorder_pos_cloud` | no errors or warnings, info only |

Four faults were put in on purpose, one at a time, and each made tests fail: asked-for passes not setting the timer (the old behaviour), a full batch not reported, refused records not resting, a timed pass sending without an answer. This was done before the review fixes.

An independent read-only review found no critical or high defects. Its two medium and five low findings were fixed and its test gaps filled, except the one below.

## Live, elmenzlawy till (macOS debug build, local server)
| Time (UTC) | Event |
|---|---|
| 22:02:57 | Local web server stopped |
| 22:03:09 | Takeaway sale, 15.00 cash; two immediate tries failed, till showed 1 waiting |
| 22:04:26 | Server answering again; nobody touched the till |
| 22:04:40 | Sale accepted, `MAIN-2026-000025`, one copy on the platform |

14 seconds after the server answered. The shift closed at 515 = 515.

## Not proven
- Windows; the computer sleeping and waking; several real tills returning at once.
- Live: a backlog over 25 sales, and the 30-minute and four-hour waits (controlled clock only).
- The extra sign-in try after the 8 s limit has no test of its own.
- `scripts/check.sh` as a whole was not run.

## 2026-12-29: the committed code on its own

A clean copy of `e8df7abc` plus only this change and the refund refresh fix, without the other uncommitted work: cloud till on SQLite 497 passed (8 skipped), offline app 872 passed (1 skipped), shared module 3,217 passed (84 skipped). Two installer checks failed at first because the copy lacked `.github/`; with it added that file passes (17). The PostgreSQL run of the sending tests was not repeated on the clean copy.
