# Open tracker items — triage for "fix all open bugs" (2026-12-14)

Source: `docs/qa/XORDER_QA_FINDINGS.md`. On 2026-12-14 it had 116 unticked items: 29 P1, 44 P2 and 43 P3.

The user asked to fix every open bug and update the tracker. Code cannot close every item.

- **Decisions:** many items wait on an owner decision, a migration or a contract approval (workspace `CLAUDE.md`, *Before edits* §4).
- **Enhancements:** some are features, not bugs.

This file says which bucket each item is in, and therefore what "finished" can mean for it.

**Buckets**

- **A. Fix now:** a plain bug with no decision, migration or contract change needed. Fixed with a regression test, then ticked only when that test was run.
- **B. Built, not proven:** code is in `main` or in the uncommitted tree. What is left is matching each criterion to a test that is run, or a look on a real screen or printer.
- **C. Owner decision:** the status column names the decision. It stays open until the owner answers.
- **D. Needs explicit approval:** a migration, a payment or order-state rule, an API contract, auth or keys, or a merge to `main`.
- **E. Enhancement or epic:** out of scope for "fix bugs". Listed, not built.

**Bucket membership is from the tracker's status text and section 7.** Each A item is re-read before it is fixed. Any that turns out to need a decision moves to C or D.

## A. Fix now (plain bugs)

| Priority | Cloud (API / dashboard / diner menu) | Till (POS) |
|---|---|---|
| P1 | XORD-122 (release blocker), 121, 119 | XORD-133, 103, 109 (after 133), 075 |
| P2 | XORD-124, 125, 088, 092, 082, 090, 061, 099 | XORD-107, 134, 104, 106, 069, 070, 071 |
| P3 | XORD-127, 129, 130, 132, 057, 059, 054, 049, 050, 051 (+095), 053, 089, 091, 093, 094, 096, 097, 100, 101, 131 | XORD-112, 116, 117, 118, 137, 138, 039, 079 |

**Order of work:**

1. Cloud first, per the owner's priority since 2026-12-02. XORD-122 first, then 121 and 119.
2. Till money next: XORD-133, then 103, then 109, because 109 cannot be re-tested before 133 is fixed.
3. Then P2, then P3.

## B. Built, not proven (proof is the work left, not new code)

- **Proof needed:** XORD-001, 005, 006, 007 (POS half not built), 009, 016, 021, 024, 025, 026, 029, 030, 031, 032, 033, 035, 036, 037, 038, 040, 041 (POS part), 042, 048.
- **Built in the uncommitted tree:** XORD-062 (free-table part), 063 (partial), 066, 067 (partial), 098 (till half).
- **Two kinds of proof:**
  - A tick needs a test that is run.
  - "Seen on screen or on paper" needs a person, or the built-in browser against a dev server running this tree. The Docker stack runs the 13 Dec image.

## C. Owner decision (stays open until answered)

**Decided 2026-12-14 ("go with your picks"):** XORD-008, 013, 023, 027, 034, 041, 043, 055, 072, 083, 087, 136, plus D items XORD-102 (cap at amount due) and XORD-120 (additive). The answers are recorded in the tracker's section 8; these items are now bucket A. Still open: XORD-011, 015 stage 2, 022, 065.


| Item | Decision |
|---|---|
| XORD-008 | A second PIN on top of the Admin Mode password? |
| XORD-011 | Six open questions on owner-defined roles |
| XORD-013 | Products shared between categories when a category is deleted |
| XORD-015 | Stage 2 and the cashier override |
| XORD-022 | Nine open decisions (epic) |
| XORD-023 | Interface language per user or per restaurant |
| XORD-027 | Repairing tills whose VAT already disagrees |
| XORD-034 | Hide the refund button, or keep it with the supervisor PIN |
| XORD-041 | Web `<select>` height |
| XORD-043 | Do cash movements count as money history? |
| XORD-055 | Tell the user in the dashboard, or have the till check sooner |
| XORD-065 | Line-identity plan awaiting approval |
| XORD-072 | Lockout policy |
| XORD-083 | Show tax and service to the diner, or say the bill is finalised at the table |
| XORD-087 | Lock the price in the form, answer 422, or both |
| XORD-136 | Cash rounding |

## D. Needs explicit approval

| Item | Why |
|---|---|
| XORD-012 | Hard delete instead of soft delete (schema and sync behaviour) |
| XORD-014 | Composite foreign key, a migration |
| XORD-076 | Pricing contract; blocks merging `261c5d80` to `main` |
| XORD-086 | Token binding and signing keys |
| XORD-102 | Payment rule on the till and the platform (card or wallet may not exceed the amount due) |
| XORD-120 | Contract: the documented §006 v1 relaxation; tills in the field send no acting user, so a rollout order is needed |
| XORD-042 | Index on `orders.pos_terminal_id` |

## E. Enhancements and epics (not built under "fix bugs")

- **Items:** XORD-002, 028 (needs `/develop-feature`), 105, 108, 110, 111, 113, 114, 115, 123, 126, 128, 135.
- **Plus the enhancement halves of:** XORD-007, 022 and 011.

## Constraints

- **Branch:** `feat/floor-sections-timers` already carries many unrelated uncommitted changes. Fixes add to that tree, and nothing is committed without the owner's approval.
- **Cloud proof:** `php artisan test` (SQLite) and `pnpm build`. PostgreSQL behaviour is reviewed by reading.
- **POS proof:** `flutter test`. `scripts/check.sh` needs a local PostgreSQL; when it is not run, the work says so.
- **Live re-checks on the till** need the owner to sign in again; it was left signed out.
