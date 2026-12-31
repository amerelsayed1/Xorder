# Test report — pos-incoming-cloud-orders (S4, POS-BE-033)

2026-11-09 · cloud worktree `feat/pos-be-033-incoming-feed` (base `775bf0f`, uncommitted) · SQLite `:memory:`

| Command (from `apps/xorder-cloud/.claude/worktrees/pos-be-033/apps/api`, with a throwaway `APP_KEY`) | Result |
|---|---|
| `php artisan test --filter PosIncoming` | 16/16 passed (before review fixes), 3 consecutive runs |
| `php -d memory_limit=-1 vendor/bin/phpunit` (full suite; `php artisan test` hit the 128 MB default limit) | **1165 passed**, 5737 assertions, 0 failed (includes 17 new `PosIncomingTest` tests) |

Covered: first read, each event once, same-second changes, 304 on idle, terminal states reach other tills, switch off, `last_feed_at`/`app_version`, bad cursor (garbage and crafted `ts`), cross-tenant and cross-branch 404, POS/WhatsApp orders excluded, open-visit orders excluded, accept idempotent + second till 409, reject + diner status flag, completed order 409, handled once, validation, revoked terminal, unchanged status reply.

**Not proven:** `lockForUpdate` (a no-op on SQLite; the two-till race is serial), PostgreSQL lock/index behaviour (read by `database-reviewer`, never run), AC-1 latency (needs S7), AC-5 (permission not built), AC-16 (screens). Migration never run on a real database. Nothing in the POS repo was changed or tested.

## 2026-12-30 — who may act (XORD-198)

Working tree on `c72320b5` (uncommitted) · SQLite `:memory:` · from `apps/xorder-cloud/apps/api`, with a throwaway `APP_KEY`

| Command | Result |
|---|---|
| `./vendor/bin/phpunit tests/Feature/Pos/PosIncomingTest.php` | 25 passed, 314 assertions (17 existing tests updated to name a staff member and open a shift, 8 new) |
| `./vendor/bin/phpunit` (whole suite) | 1,885 passed, 12,165 assertions, 0 failed |
| `./vendor/bin/pint --test` on the changed files | passed |

New tests: missing, non-numeric and unknown staff member (422); staff of another restaurant and suspended staff (422); staff without `pos.operate` (403) and a cashier with it (200); no open shift (403, also for a missing id and a switched-off branch); a real and a missing order read the same to a caller who may not act; one audit record per action with staff member, terminal and shift, none on a repeat; reject records who and when; a repeat after the shift closed is refused and changes nothing.

**Not proven:** row locks and anything PostgreSQL-specific (SQLite); the tests were not run with the guard removed; no till calls these routes, so nothing was exercised from a till.

Independent security review (read-only, 2026-12-30): no blocker. Applied: strict integer for `acting_user_id`; reject also sets `cancellation_reason`. Left open, not fixed: the audit record is a file write after commit, so a crash between the two loses it and accept/handled keep no staff column; correcting a rejected order to completed on the dashboard leaves `rejected_at` set (older code); staff and shift are checked outside the row lock; a till can name any cashier of its restaurant (same as on sales).
