# Tie a waiter handheld to a branch — build plan

Status: **approved (choice A) and built and committed 2026-12-31**; see "As built" · Specification: `FEATURE.md` · Verified against: workspace `15a57fca`

Cloud paths are under `apps/xorder-cloud/apps/api/`. "Phone" means a registered waiter handheld.

## Facts the plan rests on (re-read)

- Only four phone calls touch tables: floor, check, ops, round-checked (`routes/api.php`, `PosWaiter/FloorController.php`).
- Every phone call after sign-in passes `WaiterWire::session()`, so one check there covers them all.
- `401 SIGN_IN_REQUIRED` already sends the installed app to its sign-in screen and keeps the phone's registration (`state.dart:328`).
- The installed app already shows an empty floor properly (`floor_screen.dart:134`).
- Branches are deactivated through `is_active` on the branch form (`UpdateBranchRequest.php:93`). Deletion is refused once a branch has traded.
- **Bypass:** "forget" on the sign-in screen makes the phone register again as a new one, with no branch.

## Decision needed: a brand-new phone (Q6)

| Choice | Effect |
|---|---|
| **A (recommended)** No tables until set, only where the restaurant has more than one active branch | Closes the bypass. A manager must set each new phone once. One-branch restaurants notice nothing |
| **B** Every table until set | Nothing to do for new phones, but a waiter can leave their branch with "forget" |

Phones registered before this ships keep the whole restaurant in both choices.

## Stages

### 1. Data (one additive migration, to approve)
Two columns on `pos_waiter_devices`:
- `branch_id`, nullable, foreign key, set to null when the branch is deleted;
- `branch_scope`, short text, default `all`. Values: `all`, `branch`, and `waiting` (choice A only).

Two are needed because an empty `branch_id` alone cannot tell "never limited" from "its branch was deleted", and the second must not open every table.

| `branch_scope` | `branch_id` | Meaning |
|---|---|---|
| `all` | empty | Whole restaurant (every phone today) |
| `branch` | an active branch | That branch only |
| `branch` | inactive, or empty because it was deleted | Signed out; sign-in refused |
| `waiting` | empty | New phone, no branch chosen yet: signs in, empty floor |

The table is small. PostgreSQL behaviour is reviewed by reading; tests run on SQLite.

### 2. Server rules for the phone
- `WaiterWire::session()`: a phone with scope `branch` whose branch is missing or inactive has its sessions deleted and gets `401 SIGN_IN_REQUIRED`. Checked per request, so no branch-delete or branch-edit code has to remember to do it.
- `AuthController::signIn`: for the same phone, after the PIN is proven right, `403 NOT_PERMITTED` with `reason: branch_not_set`. After, so a refusal never tells a guesser anything about a PIN.
- `FloorController`: floor passes the phone's branch to the existing `WaiterCheckService::floor(..., $branchId)`; `findTable` takes an optional branch and answers `404 NOT_FOUND` for a table outside it.
- **Choice A only:** a new phone in a restaurant with more than one active branch signs in and gets an **empty floor**, not a refusal. A refused first sign-in would never hand the phone its registration, so each try would create another phone in the list. Check, ops and round-checked answer `404` for it.

### 3. Dashboard API
- `GET waiter-devices` also returns the branch and its state. Additive.
- New `PATCH waiter-devices/{device}/branch`: a branch, or the whole restaurant. Uses `tables.update`, like revoke. A branch or phone of another restaurant is not found.
- One audit entry with the phone, the old and new branch, and the person.
- Changing from one branch to another does not sign the waiter out.

### 4. Dashboard page
A "Waiter phones" page beside Waiter shifts: name, last seen, branch picker, revoke, and a clear mark on phones that need a branch. English and Arabic, right-to-left, light and dark, with loading, error and empty states. This is also the first screen for revoking a phone; today only the API can.

### 5. Waiter app wording (optional, separate release)
Word `branch_not_set` as "ask your manager to set this phone's branch", in both languages. Installed apps show their general "not permitted" message until updated.

## Tests

- **API**, two branches, beside `WaiterWireTest` and `WaiterRoundCheckTest`: AC-1 to AC-14; existing phones unchanged; another restaurant's branch and phone; a role without `tables.update`; a wrong PIN on a blocked phone still answers `PIN_WRONG`; choice A's new phone and the "forget" path.
- Each new test is also run with its rule removed, then the whole suite and the style check, then an independent security review.
- **Page:** no JavaScript test framework; `pnpm build`, then checked by eye in both languages and themes.
- **App wording:** `flutter test` in the waiter app.

## Known limits

- A waiter signed out this way keeps their shift open. They finish it on another phone, or on this one after a branch is set.
- An unsent draft on the closed branch's table stays there; the till can still finish that table.
- A phone allowed the whole restaurant still lists a deactivated branch's tables, as today. Not changed here.
- Staff are not tied to a branch: a waiter can sign in on a phone of any branch.

## Rollout and rollback

Cloud first; no phone needs an update. With choice B nothing changes until a branch is set. With choice A new phones in multi-branch restaurants wait for a manager, so the page must ship together with the server rule. Rollback: revert the code; the columns can stay unused. `/release-check` before any push.

## Approvals this plan needs

1. The migration.
2. The new dashboard call and page.
3. Choice A or B for new phones.
4. Refused sign-in until a branch is set (BR-11).

## As built (2026-12-31, on top of `15a57fca`)

All five stages. Differences from the plan:
- **New phones also wait when any phone of the restaurant is already tied to a branch.** The security review showed that with two branches and one closed, only one active branch is left, so "forget" gave the phone every table, the closed branch's included. `AuthController::newPhoneScope`.
- The dashboard accepts only an active branch, and refuses a body with no `branch_id` instead of reading it as "every branch".
- `GET waiter-devices` also returns `branches`, so the page needs no second permission.

| Check | Result |
|---|---|
| `WaiterPhoneBranchTest` | 20 passed |
| the same with each server rule removed in turn (before the review fix, 17 tests) | sign-out: 2 fail; refused sign-in: 2; new phones wait: 4; branch fence: 7 |
| whole API suite, four parallel parts on SQLite | 1,914 passed |
| `pint --test` on the changed PHP files | passed |
| dashboard `pnpm --filter @xorder/web build` | succeeded |
| waiter app `flutter test` | 74 passed; `flutter analyze`: 16 notes, none in the changed files |
| the page, by eye on a throwaway local copy | Arabic and English, desktop and phone width; a branch chosen and kept after reload |

**Not proven**
- PostgreSQL was not run; the migration was reviewed by reading.
- Nothing was tried on a real phone.
- The page's loading, error and empty states, and Revoke, were not opened by hand.

**Known**
- A new waiting phone shows the app's general "No tables yet. Add them in the dashboard."
- Phones registered while the restaurant had one branch keep every branch when a second opens, until the dashboard says otherwise.
- If a branch is closed and reopened before the phone makes any request, the waiter is not signed out. They only ever have their own branch.
- While old code runs against the new columns during a deploy, a phone registered in that moment gets every branch.
