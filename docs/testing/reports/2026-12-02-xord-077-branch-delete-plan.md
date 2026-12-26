# XORD-077: deleting a branch must never delete its money records — plan for approval

**Status:** owner approved option 1 on 2026-12-02; **implemented the same day, uncommitted** (see "As built"). Cloud only: one controller guard, one dashboard message fix. No migration, no change to the till or to any response shape (one existing `409` used in more cases).

**Venue models:** all four. Every venue that has more than one branch, or that replaced a branch, can hit this from the dashboard.

**Live today:** yes. `BranchController::destroy` and the cascades below are on `main`.

## What a branch delete does today (verified by reading the migrations and `BranchController.php:118-142`; not reproduced)

`DELETE /api/dashboard/branches/{branch}` (`can:branches.delete`) refuses only when the branch has purchasing records (CB-09) or a financial account (XORD-015). Otherwise `$branch->delete()` runs, a hard delete (`Branch` has no `SoftDeletes`), and the database does the rest:

| Deleted with the branch (`cascadeOnDelete`) | Then deleted with those |
|---|---|
| `pos_shifts` (`2026_09_02_000900:26`) | `pos_cash_movements` (`:53`) |
| `pos_cash_movements` (`:52`) | — |
| `pos_refunds` (`2026_09_22_000200:37`) | refund lines and refund payments (`:67`, `:85`) |
| `invoice_sequences` (`2026_09_02_000800:23`) | — the branch's invoice counter |
| `pos_terminals` (`2026_09_02_000500:33`) | pairing codes (`:72`); shifts by terminal (`2026_09_02_000900:27`) |
| `dining_areas`, `dining_tables` | `table_visits` (`2026_08_19_000100:16`), then waiter drafts and `pos_table_ops` |
| `receipt_profiles`, branch `tender_account_defaults` | — |

**Kept but cut loose (`nullOnDelete`):** `orders.branch_id`, `table_id`, `dining_area_id`, `table_visit_id`, `pos_terminal_id`; `order_payments.pos_terminal_id`; menu sessions, bill requests, reviews. `orders.pos_shift_id` and `order_payments.pos_shift_id` have no foreign key, so they keep the id of a shift that no longer exists.

**Effect:** the sales stay, but the shifts, cash-ups, cash movements and refunds that account for them are gone. Reports by branch lose the orders, and a refund no longer exists for an order that was refunded. A new branch given the same code starts its invoice numbers again, which can repeat numbers already printed on receipts. The terminal delete has its own history rule (XORD-042/043), and a branch delete skips it entirely.

## Options

| Option | Change | Trade-off |
|---|---|---|
| **1 (recommended)** | **Extend the existing guard.** `destroy` also answers `409` when the branch has any order, POS shift, cash movement, refund, invoice counter or till (`pos_terminals` row, revoked or not), with a message that says why and to deactivate the branch instead. Tills are removed first through the terminal delete, which applies its own history rule. The dashboard shows the server's message instead of the generic "delete failed" (`BranchesView.vue:53`, the pattern `CategoriesView.vue:148` already uses). | Small, follows the guards already there (CB-09, XORD-015), no migration. A branch that ever traded can only be deactivated, never deleted. The database still cascades, so a future code path that deletes a branch without this guard could do the same damage. |
| 2 | As 1, plus a migration changing those foreign keys from `cascadeOnDelete` to restrict. | Database-level protection. But changing foreign keys on populated production tables takes locks on PostgreSQL and needs a reviewed multi-step migration (`production-safety.md`); the tests run on SQLite and cannot prove it. Better as a later change, if at all. |
| 3 | Soft delete for branches. | Every branch query, picker, report and the till bundle must learn to skip deleted branches. Largest; not justified by this bug. |

Recommendation: **1 now**.

## Tests (written first; each must fail on today's code unless marked)

`BranchTest` (or a new `BranchDeleteGuardTest`), SQLite as the suite runs:
- A branch with an order → `409`, branch and order unchanged.
- A branch with a POS shift (and a cash movement on it) → `409`; shift and movement still there.
- A branch with a refund → `409`; refund still there.
- A branch with an invoice counter only → `409`.
- A branch with a revoked till and no sales → `409` (delete the till first).
- An empty branch (tables and areas only, never traded) → still deletes, as today (regression guard; passes today).
- Cross-tenant: another restaurant's branch → `404`, as today (regression guard).
- Existing purchasing and financial-account guard tests stay green, and the full cloud suite (1392 today).

Not provable here: PostgreSQL behaviour (no migration in option 1, so nothing PostgreSQL-specific changes). The dashboard message: `pnpm --filter @xorder/web build` only; the message itself not checked in a browser unless you want that.

## Impact and rollout

- **Contract:** none. The till never deletes branches.
- **Data:** nothing rewritten. Branches already deleted are not repaired; their orders keep `branch_id = null`.
- **Strings:** one new message in `lang/en` and `lang/ar` (`branch_has_sales`).
- **Release:** cloud only, through `/release-check`.

## Seen on the way (not in this plan)

- **Deactivating a branch does not stop its tills (read, not run).** `is_active = false` takes the branch out of the till bundle (`PosBootstrapService.php:56`), but `PosDeviceAuth` does not look at the branch, so an already-paired till may keep selling. If "deactivate instead" is the advice, this matters. I can check it with a test and file it if confirmed.
- XORD-043 (terminal delete ignores cash movements) is the same class and still open; option 1 makes the branch path go through the terminal rule, but does not fix that rule.

## Decisions needed

1. Option 1, 2 or 3.
2. Should "has sales" also include table visits with no order (a QR scan only)? I propose no: they hold no money.

## As built (2026-12-02)

- `BranchController::destroy`: after the purchasing and account checks, a `409` with `branch_has_sales` when the branch has any order, POS shift, cash movement, refund, invoice counter or till. New string in `lang/en` and `lang/ar`.
- `BranchesView.vue`: a refused delete shows the server's message (all three 409 reasons), falling back to "delete failed".
- Tests: `tests/Feature/Pos/BranchDeleteGuardTest.php`, 8 tests. One real trading flow through the till API (claim, shift, cash movement, sale, refund); each guard test moves one kind of record to a second branch. The 6 guard tests failed first (200); removing each condition in turn fails exactly its own test; the untraded-branch and cross-tenant tests passed before and after. Related suites (branch, purchasing, financial accounts) green; full cloud suite 1400 passed on SQLite; `pnpm --filter @xorder/web build` passes.
- Not done: the dashboard message was not checked in a browser; the deactivated-branch till question ("Seen on the way") is not investigated or filed.
