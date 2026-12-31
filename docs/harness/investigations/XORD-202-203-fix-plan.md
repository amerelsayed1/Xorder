# Fix plan — XORD-202 and XORD-203

Status: **XORD-202 approved, built and committed 2026-12-31; XORD-203 decided: tie the handheld to a branch, described in `docs/features/waiter-handheld-branch/FEATURE.md`, not built** · 2026-12-31 · Verified against: `xorder-cloud` `ad2e1c02` (clean tree) · Source: security review of the new routes, 2026-12-30

Paths are under `apps/xorder-cloud/apps/api/` unless they start with `docs/` or `apps/xorder-pos/`.

---

## XORD-202 — a repeated request id answered as a repeat without comparing what was sent

### What the code does today (re-read)

| Call | How a repeat is recognised | What is compared |
|---|---|---|
| `settle` (`app/Services/PosTableCheckService.php:203-218`) | an order with the same `client_transaction_id` | the table, and that the order came from a table settle. **Not the payments.** |
| `ops` (`:564-575`) | the id is in `pos_table_ops` | the table only |
| `void` (`:582-597`) | the same | the table only |
| `move` (`:475-483`) | the id is in `pos_table_ops`, logged on the table the party left | the table it left. **Not the table it went to.** |

`pos_table_ops` holds `restaurant_id`, `client_op_id`, `table_id`, `applied_at` and nothing of the payload.

Two of the review's four points are **not defects**, and I plan no change for them:
- **Settle repeated with other tenders** returns the order with the payment it really holds. That is deliberate and tested (`PosTableChecksTest::test_a_settle_retried_with_another_tender_answers_the_payment_it_holds`): the till asks "what did I take?" and must get the truth, not a refusal.
- **Ops and void** repeated with different content answer `duplicate` with the table's current bill. Nothing wrong is applied or reported; the till reads the bill it is given.

Two are real, and small:

**(a) A move repeated with a different target table** answers `replay` with the bill of the newly named table, where the party is not sitting. The till would then show the party's order as if it were at that table.

**(b) Two simultaneous retries of one settle.** The first check for an existing order runs before the table lock. The second request passes it, waits for the lock, finds the visit closed and answers `409 ALREADY_SETTLED`, although it is the same payment. Money is not doubled. The till is told "settled elsewhere" about its own payment.

### Change (cloud API only; no migration, no contract change)

1. **Move.** When the id is already logged, look at the visit named in the request (`visit_id`, already required). If that visit is open and sitting at a table other than the one named now, refuse with `422 VALIDATION_FAILED` ("already used for another move"), the same answer an id reused on another table gets today. If it sits at the named table, or is closed, answer `replay` as today.
2. **Settle.** After taking the table lock, look for the order with this `client_transaction_id` again; if it is this table's settle, return it as a replay instead of going on to `ALREADY_SETTLED`.

### Tests

In `tests/Feature/Pos/PosTableChecksTest.php` and the table-move tests:
- a move applied, then the same id sent again naming a third table: 422, and the third table's floor state is unchanged;
- the same id sent again naming the same target: `replay`, as today (existing test, unchanged);
- settle, serially: the existing replay tests stay green.

**What a test cannot prove here:** change 2 only matters when two requests overlap, and SQLite runs them one after the other, where the first check already catches the repeat. I will say so in the report and not tick that half on a test that does not exercise it. Reading the lock order is the only evidence available without PostgreSQL.

### Risk and rollback

Low. Change 1 can turn a late, genuine repeat into a refusal only if the party was moved again in between, and then "replay at that table" would have been wrong anyway. Rollback: revert the commit.

### Not planned (would need a migration)

Storing a hash of what was sent with each id in `pos_table_ops`, so every repeat is compared exactly. It is the complete fix, but it adds a column and changes three calls for a problem that today causes no wrong money and no wrong order. Say so if you want it.

---

## XORD-203 — a waiter handheld is not tied to a branch

### What the code does today (re-read)

- The handheld's routes take the restaurant from the address (`{slug}`), nothing else (`app/Http/Middleware/WaiterWire.php`).
- A registered handheld (`pos_waiter_devices`) has a name and a restaurant. **No branch.** Neither has a waiter's sign-in, a waiter's shift, or a staff member.
- So the handheld's floor lists every active table of every branch (`WaiterCheckService::floor`), and `check`, `ops` and `rounds/…/checked` accept any table of the restaurant (`findTable`, `:117-126`).
- The dashboard lists and revokes handhelds but has no screen that edits one (`Dashboard/PosWaiterDeviceController.php`).

This is not a hole in one route. The handheld was built for the whole restaurant, and there is nothing to fence against until a handheld (or a waiter) belongs to a branch. Nothing crosses restaurants.

### This needs your decision before any plan can be approved

**Option A (recommended unless you already have multi-branch restaurants on handhelds): keep it, and record it as designed.** A waiter of the restaurant may work any of its tables. No code. I close XORD-203 as "by design" with that sentence in the contract ledger and the waiter feature doc, and note that the handheld floor of a multi-branch restaurant mixes the branches' tables.

**Option B: tie each handheld to a branch.** A real feature, not a fix:
- an additive, nullable `branch_id` on `pos_waiter_devices` (empty means the whole restaurant, so every handheld registered today keeps working) — a migration, to be approved;
- a way to set it: the dashboard's handheld list gains a branch choice (API and Vue), or the handheld chooses at registration (app change);
- the server then lists only that branch's tables and answers 404 for the others, on all four handheld calls;
- tests for both cases and for the boundary; rollout order cloud first.
If you choose B, it should start with `/develop-feature`, because who sets the branch and what a waiter covering two branches does are product questions I cannot answer from the code.

**Option C: tie the waiter, not the device, to a branch.** Staff have no branch today either, so this is larger than B. Not recommended.

### Not verified

- Whether any live restaurant has more than one branch and uses the handheld's cloud sign-in. That decides whether A is acceptable.
- How the handheld app shows tables of several branches (by area name only, as far as the server response goes): not looked at on a device.

---

## Verification (for the XORD-202 stage)

`./vendor/bin/phpunit tests/Feature/Pos/PosTableChecksTest.php` and the table-move test file, then the whole suite, then `./vendor/bin/pint --test` on the changed files. The new test is also run with the fix removed. An independent review before it is called done. It reaches `xorder-cloud` `main`: `/release-check` again before any push.

## Open questions

1. XORD-203: A, B or C.
2. XORD-202: build the two small changes as planned, or go to the complete fix with a migration.

---

## As built — XORD-202 (2026-12-31, on top of `ad2e1c02`)

`app/Services/PosTableCheckService.php` only:
- **Move.** The answer to a repeat now first checks where the party named by `visit_id` sits; open at a table other than the one named is `422 VALIDATION_FAILED`. The check is in the one closure all three repeat paths use (before the lock, inside it, and after a unique-key clash), after the review found the first version covered only the first path.
- **Settle.** The lookup for an order already paid with this key moved into `settled()` and runs again after the table lock; a hit there is answered as a replay, before the free-bill audit.

| Command (from `apps/xorder-cloud/apps/api`, throwaway `APP_KEY`, SQLite `:memory:`) | Result |
|---|---|
| `PosTableMoveTest` + `PosTableChecksTest` | 67 passed |
| the same with the source change stashed | 1 failed: the new test (200 for 422) |
| after the review change: those two + `PosFreeBillTest` | 79 passed |
| `./vendor/bin/phpunit` (whole suite), before and after the review change | 1,894 passed, 12,288 assertions, both times |
| `./vendor/bin/pint --test` on the two changed files | passed |

New test: `PosTableMoveTest::test_a_repeated_move_naming_another_table_is_refused_and_changes_nothing`.

Independent code review (read-only): no blocker. Its one should-fix (the two uncovered repeat paths) is applied. It confirmed by reading that serial settle is unchanged, that the lookup after the lock sees the other request's committed order under PostgreSQL's default isolation, and that the till drops the key on a 422 and does not retry forever.

**Not proven by any test**
- The settle change: it matters only when two requests overlap, which SQLite cannot produce. Evidence is reading only.
- The move check on the two in-lock paths, for the same reason.
- PostgreSQL was not run.

**Known and accepted**
- A late, honest retry of a move, after another till has moved the party on again, now gets 422 ("table not moved" on the till) where it used to get a stale success. The key is dropped; no loop.
- A reused key with a closed or unknown `visit_id` still answers the named table's bill. Nothing is exposed: a till may read any table of its branch.

**Found, not fixed (XORD-213):** the same settle key sent for two different tables at the same moment takes two different locks; the loser hits the unique index and `settle` does not catch it, so it probably answers 500. By reading only; no money is taken twice.
