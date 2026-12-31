# Tie a waiter handheld to a branch — waiter-handheld-branch

Status: **built and committed 2026-12-31** (see `TECHNICAL.md`, As built) · 2026-12-31 · Source: the owner's request, "Tie handheld to branch — describe that feature first" (XORD-203) · Verified against: workspace `ad2e1c02` (plus the uncommitted XORD-202 change, which does not touch this area)

Cloud paths are under `apps/xorder-cloud/apps/api/`.

## 1. Summary

A waiter handheld that signs in to the platform (the cloud flavor of XOrder Waiter) belongs to a restaurant and nothing narrower. This feature lets each handheld be given a branch. A handheld with a branch sees and works only that branch's tables; a handheld without one keeps working across the whole restaurant, as every handheld does today.

## 2. Why

In a restaurant with more than one branch, a waiter's floor lists the tables of every branch together, and the waiter can add items to, or clear a round on, a table in a branch they are not standing in. Nothing crosses restaurants. Who is hurt: a multi-branch **restaurant** with table service on handhelds. A café, a food truck and a cloud kitchen normally have one branch or no tables and are not affected.

**UNVERIFIED:** whether any live restaurant has several branches and uses the cloud handheld. Production was not looked at.

## 3. Goal and success

A handheld set to a branch lists only that branch's tables and is refused on any other table, on all four table calls. A handheld with no branch behaves exactly as today.

## 4. Users, roles and permissions

- **Waiter** (signed in on the handheld by username and PIN): no new permission. Round-clearing still needs `pos.operate`.
- **Whoever sets the branch:** the owner or a manager, on the dashboard (decided 2026-12-31). The neighbouring routes use the POS device management capability on `waiter-devices/{device}/revoke` (`routes/api.php:607`); the exact capability to reuse is to be confirmed in the plan. **UNVERIFIED** here.

## 5. Today

| Fact | Evidence |
|---|---|
| The restaurant comes only from the slug in the address | `app/Http/Middleware/WaiterWire.php:38-58` |
| A handheld row has `restaurant_id`, `name`, `token_hash`, `created_by`, `last_seen_at`, `revoked_at`; **no branch** | `database/migrations/2026_11_09_000100_create_pos_waiter_tables.php:20-31` |
| A handheld is registered by its first successful sign-in, named by the phone or the waiter | `app/Http/Controllers/PosWaiter/AuthController.php:104-115` |
| Sessions, waiter shifts and staff have no branch either | same migration `:33-41`; `2026_11_10_000100_create_pos_waiter_shifts_table.php:23-33`; `app/Models/User.php` (no `branch_id`) |
| The floor lists every active table of the restaurant | `app/Http/Controllers/PosWaiter/FloorController.php:27-30` |
| Check, ops and round-checked accept any active table of the restaurant | `FloorController.php:32-66`; `app/Services/WaiterCheckService.php` `findTable` |
| The floor can already be narrowed to one branch (built for the till, XORD-200) | `WaiterCheckService::floor(Restaurant, ?int $branchId)` |
| Tables and areas always have a branch; orders a waiter sends take the table's branch and its tax rules | `2026_07_19_000600_create_dining_tables_table.php:14`; `WaiterCheckService.php:738`, `:975` |
| The handheld's menu is the restaurant's, with no branch handling | `app/Services/WaiterMenuService.php` (no mention of a branch) |
| The dashboard API lists and revokes handhelds; it cannot edit one | `app/Http/Controllers/Dashboard/PosWaiterDeviceController.php:18-45` |
| A branch can be deleted only if it never traded: any order, shift, till, refund, invoice counter, purchase or own account blocks it (`409`), and the owner is told to deactivate it instead | `app/Http/Controllers/Dashboard/BranchController.php:124-161` |
| Deleting a branch touches no staff account | same method; staff have no `branch_id` |
| A deleted or disabled waiter is signed out on the next request (`401 SIGN_IN_REQUIRED`) | `app/Http/Middleware/WaiterWire.php:125-150` |
| A dashboard **page** for handhelds | not found in `apps/web/src` (only the waiter-shifts page, `router/index.js:254-258`). **UNVERIFIED** whether one exists under another name |

Existing tests on this path: `tests/Feature/Pos/WaiterWireTest.php`, `WaiterRoundCheckTest.php`, `WaiterShiftTest.php`, `WaiterOrderAttributionTest.php`, `WaiterSignInLockoutTest.php`.

Not concerned: the **LAN** handheld (`docs/features/waiter-app/`), which talks to one till and so is already inside one branch.

## 6. Scope

**In**
- An optional branch on each registered cloud handheld.
- A way for the owner or a manager to set, change and clear it on the dashboard.
- The server narrows floor, check, ops and round-checked to that branch.

**Out**
- Tying a staff member or a waiter's shift to a branch.
- The LAN handheld and the till.
- Changing the menu per branch (Q3).
- Any change for restaurants with one branch.

## 7. Behavior and business rules

- **BR-1** A handheld has zero or one branch. None means the whole restaurant.
- **BR-2** Every handheld registered before this ships has none, and behaves as today.
- **BR-3** The branch must belong to the handheld's restaurant; one of another restaurant is treated as not existing.
- **BR-4** With a branch set, the floor lists only that branch's active tables.
- **BR-5** With a branch set, check, ops and round-checked on a table of another branch answer as a table that does not exist (`404 NOT_FOUND`, the answer an unknown table gets today), never a "forbidden" that confirms the table exists.
- **BR-6** The branch is read from the handheld's server record on every request, never from anything the handheld sends with the request.
- **BR-7** Prices, tax, totals and the table version check are untouched: they already follow the table's own branch.
- **BR-8** Changing or clearing a handheld's branch takes effect on its next request; the waiter is not signed out. (Assumption; say if you want a sign-out.)
- **BR-10** (owner, 2026-12-31) When a handheld's branch is deleted **or deactivated**, the waiter signed in on it is signed out and must sign in again. It never falls back to the whole restaurant.
- **BR-11** (approved with the plan, 2026-12-31) Until the branch is active again, or the owner or a manager gives that handheld another branch on the dashboard, signing in on it is refused with a message saying so. Otherwise the waiter would sign straight back in with no branch, which means every table.
- **BR-12** Deleting a branch does not remove or disable any staff account: staff belong to the restaurant, not to a branch. A waiter whose account is deleted or disabled is signed out at the next request, as today.
- **BR-9** Setting, changing or clearing a branch is recorded in the audit log with who did it.

## 8. Acceptance criteria

- **AC-1** Given a handheld with no branch, when it reads the floor, then it gets every active table of the restaurant, as today.
- **AC-2** Given a handheld set to branch A, when it reads the floor, then it gets only branch A's active tables.
- **AC-3** Given a handheld set to branch A, when it calls check, ops or round-checked on a table of branch B, then each answers `404 NOT_FOUND` and nothing on that table changes.
- **AC-4** Given a handheld set to branch A, when it works a table of branch A, then everything behaves as today.
- **AC-5** Given a branch of another restaurant, when someone tries to set it on a handheld, then it is refused and the handheld is unchanged.
- **AC-6** Given a handheld of another restaurant, when someone tries to set its branch, then it is not found.
- **AC-7** Given a handheld whose branch is changed from A to B, when it next reads the floor, then it gets branch B's tables without signing in again.
- **AC-8** Given a handheld set to branch A with a waiter signed in, when branch A is deleted, then the handheld's next request is answered as signed out, and it is never given the tables of another branch.
- **AC-11** Given that handheld, when a waiter signs in before a new branch is set, then sign-in is refused with a message to ask the manager; once a branch is set, sign-in works and shows only that branch's tables.
- **AC-12** Given branch A is deleted, then every staff account still exists and can sign in on a handheld of another branch.
- **AC-14** AC-8 and AC-11 hold in the same way when branch A is deactivated; when it is activated again, sign-in works without anything being set.
- **AC-13** Given a signed-in waiter whose account is deleted or disabled, then the next request is answered as signed out (today's behaviour, kept).
- **AC-9** Given a branch is set, changed or cleared, then one audit entry names the handheld, the old and new branch and the person.
- **AC-10** The existing waiter tests pass unchanged.

## 9. Edge cases and failure modes

- **Open bill in another branch at the moment of the change:** a waiter mid-order on a table of branch A whose handheld is moved to branch B gets `404` on the next send. The till or another handheld of branch A can still finish the table.
- **A waiter covering two branches:** Q2.
- **Retry and idempotency:** unchanged; a repeated op on a table now outside the handheld's branch is `404`, not "duplicate".
- **Tenant boundary:** BR-3, AC-5, AC-6.
- **Offline:** the cloud handheld needs the internet today; unchanged. A food truck on poor signal is not helped or hurt.
- **Arabic and right-to-left:** only if a dashboard screen or a handheld screen is added (Q1); every new string then needs both languages.
- **Plan limits:** none found for the number of handhelds on the cloud side. **UNVERIFIED.**
- **Large data:** narrowing the floor reduces work; no new cost.

## 10. Impact

- **Cloud API:** one additive, optional column on `pos_waiter_devices` (a migration, to be approved; the table is small, so no quiet-hour concern); the four handheld table calls; one way to set the branch.
- **Dashboard (Vue):** the branch is set here (decided 2026-12-31). No handheld page was found, so this likely means a new page listing handhelds, not a new field on an existing one; both languages and right-to-left apply.
- **Handheld app (`apps/xorder-pos/apps/xorder_pos_waiter`):** works as installed. One optional wording change, so a refused sign-in says "ask your manager to set this phone's branch" instead of the general "not permitted" message.
- **Contract:** the waiter wire (POS-BE-033) gains no field and loses none; an installed handheld needs no update for the server-side narrowing. If the hello or sign-in answer should tell the handheld its branch name, that is an additive field (suggestion, not requested).
- **Deploy order:** cloud first. Nothing changes for anyone until a branch is set.
- **Documentation:** `docs/features/waiter-app/`, both `BACKEND_TO_POS.md` copies, `docs/FEATURE_INVENTORY.md` (no row for this slug yet), XORD-203 in the QA list.

## 11. Dependencies, known gaps, risks

- Depends on the cloud handheld's platform half, which the POS docs still describe as not built on the app side (`apps/xorder-pos/CLAUDE.md`, workspace table). **UNVERIFIED** how far the cloud flavor of the app is in real use.
- Risk: an owner sets the wrong branch and a waiter's floor goes empty with no explanation on the handheld. A branch name on the handheld would help (suggestion).
- Risk: PostgreSQL behaviour of the migration is reviewed by reading only; the test suite runs on SQLite.
- No dependence on tips, aggregators, kitchen screens, recipes, loyalty or multi-brand.

## 12. How it will be tested

| Criterion | Test |
|---|---|
| AC-1 to AC-4, AC-7, AC-10 | API feature tests beside `WaiterWireTest` and `WaiterRoundCheckTest`, with two branches |
| AC-5, AC-6, AC-9 | API feature tests on whichever call sets the branch |
| AC-8, AC-11, AC-12 | API feature tests deleting the branch |
| AC-13 | API feature test deleting and disabling the account (check first whether `WaiterWireTest` already covers it) |
| Dashboard or handheld screen (if any) | there is no JavaScript test framework: a person checks both languages and themes; the handheld by `flutter test` plus a person on a phone |

## 13. Decisions and open questions

**Decided**
- 2026-12-31: tie the handheld (not the staff member) to a branch; describe before building.
- 2026-12-31 (from the request): the branch is optional, and empty means the whole restaurant.
- 2026-12-31: **the dashboard sets the branch**: the owner or a manager picks it per handheld. The handheld does not choose.
- 2026-12-31: **when a handheld's branch is deleted or deactivated, the waiter is signed out** and signs in again for the correct branch.

**Open, for the owner**
1. Answered 2026-12-31: the dashboard (see Decided).
2. **A waiter who covers two branches:** leave their handheld with no branch (works today), or allow several branches per handheld? Suggestion: no branch, to keep it one-or-none.
3. **Should the menu on the handheld follow the branch?** Today the menu is the restaurant's. Suggestion: leave it; out of scope.
4. Answered 2026-12-31: sign the waiter out, on deletion and on deactivation (see Decided). BR-11 was approved with the plan.
5. **Should a handheld with a branch be told its name** so the waiter can see it? Suggestion, not requested.
6. Answered 2026-12-31: no tables until the dashboard chooses, only in a restaurant with more than one active branch, or where any phone was already tied to a branch (so "forget" is not a way out when a branch closes).

Next: `/release-check` before anything reaches `xorder-cloud` `main`.
