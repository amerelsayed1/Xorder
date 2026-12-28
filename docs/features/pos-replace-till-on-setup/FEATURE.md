# Replace an existing till when setting one up — pos-replace-till-on-setup

Status: **built, uncommitted** (2026-12-28; plan approved by the owner the same day) · 2026-12-28 · Source: the owner, 2026-12-28, after re-setting up the cloud till on the local stack: "Add option to override the device show alert if client need to override the device or not" · Verified against: monorepo `2ca772c0` (xorder-cloud and xorder-pos both at this revision)

Paths below are relative to `apps/xorder-pos/packages/shared_module/` (POS), `apps/xorder-pos/apps/xorder_pos_cloud/` (cloud app) or `apps/xorder-cloud/apps/api/` (API) as marked.

## 1. Summary
When a till is set up again on a branch that already has an active till, setup stops and asks the owner: **replace one of the existing tills**, or **add a new one**. Replacing keeps the old till's name, number, history and licence seat and moves them to this computer; the old computer is signed out. A till that still has an open shift or sales not yet sent to the cloud cannot be replaced.

## 2. Why
- **What happened (2026-12-28):** a till's data folder was reset and set up again. The wizard silently registered a second active till ("كاشير البار") next to the old one ("كاشير ١"), which stayed active in the dashboard, took a second licence seat and now has to be revoked by hand.
- This is the normal case when a computer is reinstalled, replaced after a fault, or its data is cleared: the restaurant wants *the same till* back, not a new one.
- **Venue models:** all four (café, restaurant, food truck, cloud kitchen). Small venues with a one- or two-seat licence are hurt most: the silent extra till can hit `TERMINAL_SEAT_LIMIT` and block setup outright.

## 3. Goal and success
After a re-setup the dashboard shows the same number of active tills as before, the replaced till keeps its name and history, and the old computer can no longer reach the cloud. An owner who really wants an extra till can still add one.

## 4. Users, roles and permissions
| Action | Who | Permission |
|---|---|---|
| Run cloud setup and choose replace or add | the restaurant owner who signs in to the wizard (setup is owner-only, `pos-cloud-sign-in-setup` D3) | `pos.provision` (route `GET pos/terminals` `routes/api.php:769`, `register` `:917`) |
| Issue the pairing code used for the replacement | same signed-in owner | `pos.provision` + `subscription.writable` (`routes/api.php:772-779`) |

No new permission. Nobody gains or loses access.

## 5. Today
| Fact | Where |
|---|---|
| After sign-in the wizard lists the restaurant's tills (`GET /api/dashboard/pos/terminals`), but keeps only `id`, `name`, `branch_id`, `state`; it drops `shift_open`, `pending_count`, `last_seen_at`, `has_money_history`, which the server sends. | cloud app `lib/data/cloud/cloud_provisioning_repository.dart:184-227`; API `app/Http/Resources/PosTerminalResource.php:46-61` |
| Only tills in state `provisioned` (created in the dashboard, never claimed) can be adopted; an active till is never offered, "adopting it would silently steal the seat". | `lib/domain/repositories/repositories.dart:1168-1170` |
| With one branch and nothing adoptable, the wizard registers a new till at once (`_placeWhenUnambiguous`) and skips the branch and till steps (`autoPlaced`). | `lib/features/setup/application/setup_controller.dart:1704-1720`; `lib/features/setup/domain/setup_state.dart:312` |
| A test pins this: "a till already in service beside it does not stop it registering". | `test/features/auto_placement_test.dart:129` |
| Adoption = issue a pairing code for the till, then claim it with that code. | `cloud_provisioning_repository.dart:239-277`; `lib/data/cloud/cloud_api.dart:181, 242-247` |
| **The server already allows a new computer to claim an active till:** the pairing code refuses only revoked tills; the claim skips the seat check for an active till and overwrites its `fingerprint` and `device_token_hash`, keeping the row (id, name, branch, history). | API `app/Http/Controllers/Dashboard/PosTerminalController.php:53`; `app/Services/PosProvisioningService.php:193-215` |
| The old computer is then refused with `401 DEVICE_TOKEN_INVALID`… | API `app/Http/Middleware/PosDeviceAuth.php:54-64` |
| …**except** the claim does not clear `previous_token_hash`: if that till rotated its token in the last 24 h, its previous token keeps working until the window ends. Read, not tested. | API `PosDeviceAuth.php:58-59`; `app/Models/PosTerminal.php:33` (`ROTATION_OVERLAP_HOURS`) |
| Nothing checks an open shift, unsent sales (`pending_count`) or money history before a claim. Shifts are keyed on the till row, so the new computer would inherit an open shift; how it handles one is **UNVERIFIED**. | API `PosProvisioningService.php:150-215` |
| Seats: every non-revoked till is one seat; register checks it; claiming an active till uses no new seat. | API `PosProvisioningService.php:536-558, 272-277, 198` |
| `shift_open` and `pending_count` are what the till last reported in its heartbeat, not a live reading. | API `PosProvisioningService.php:481`; `app/Models/PosTerminal.php:78` |

Missing: any "replace" choice or confirmation in the wizard; any guard against replacing a till in use; a cloud test for a *different* computer claiming an active till.

## 6. Scope
**In:** the cloud till's setup wizard (owner sign-in path); offering active tills on the chosen branch for replacement; the confirmation alert; refusing an unsafe replacement (POS and server); clearing the old computer's spare token on the server.
**Out:** the offline (branch-server) flavour's setup; the dashboard's own device pages; revoking or deleting tills; renaming during replacement; moving unsent sales from the old computer (it must sync first); waiter handhelds.

## 7. Behavior and business rules
- **BR-1 Always ask.** When the branch the till is being placed on already has at least one *active* till, setup does not register a new till by itself. It shows the terminal step listing those tills (as built: one row per till in service, under "Or replace a till in service"), with two choices: **Replace this till** (one row per active till) or **Add a new till**. (Decision D1.) With no active till on the branch, today's behaviour is kept (adopt a provisioned till, or register automatically).
- **BR-2 What replace means.** Replacing = issue a pairing code for the chosen till and claim it from this computer (the existing adopt path). The till keeps its id, name, branch, history and seat; no new seat is used.
- **BR-3 The alert (a confirmation dialog when Replace is pressed) says what will happen**, in the owner's language: the till's name, when it was last seen, and that the other computer will be signed out and stop working.
- **BR-4 Block an unsafe replace.** A till that has an open shift, or unsent sales (`pending_count > 0`), cannot be replaced: its row is shown disabled with the reason ("close the shift on that till first" / "N sales not yet sent; let it sync first"). (Decision D2.)
- **BR-5 The server enforces BR-4 for the open shift.** The backend owns order and shift state: claiming an *active* till from a different computer is refused while the cloud has an open shift on that till, with a stable error code. `pending_count` is only what the old till last reported, so the server cannot know unsent sales for certain; the POS check of BR-4 is the guard for those (risk, §11).
- **BR-6 Cut the old computer off fully.** A successful claim from a different computer also clears the till's `previous_token_hash`, so no earlier token keeps working. (Decision D3.)
- **BR-7 Add stays possible.** "Add a new till" registers a new till exactly as today, subject to the seat limit (`TERMINAL_SEAT_LIMIT`).
- **BR-8 Same computer, no question.** A computer re-claiming its own till (same fingerprint, today's replay path) is not asked anything.

## 8. Acceptance criteria
- **AC-1** Given a branch with one active till and no provisioned till, when the owner signs in to setup on a new or reset computer, then setup does not register a till and shows the replace-or-add alert listing that till.
- **AC-2** Given that alert, when the owner picks **Replace** on a till with no open shift and no unsent sales and confirms, then this computer is claimed as that till (same id and name), the dashboard shows the same number of active tills as before, and setup continues.
- **AC-3** Given AC-2, when the old computer next calls the cloud, then it is refused with `401 DEVICE_TOKEN_INVALID`, including when it had rotated its token within the last 24 h.
- **AC-4** Given an active till whose last heartbeat reported an open shift or `pending_count > 0`, when the alert is shown, then that till cannot be picked and the reason is shown.
- **AC-5** Given an active till with an open shift on the cloud, when any client issues a pairing code and claims it from a different computer, then the claim is refused with the new error code and the till's token is unchanged.
- **AC-6** Given the alert, when the owner picks **Add a new till**, then a new till is registered as today (and refused with the seat-limit message if no seat is free).
- **AC-7** Given a branch with no active till, then setup behaves exactly as today (adopt or auto-register), with no alert.
- **AC-8** The alert reads correctly in Arabic (RTL) and English, with names and dates shown as entered.

## 9. Edge cases and failure modes
- **Offline / network drop mid-replace:** the claim is one server transaction; if it fails, nothing changed and the owner can retry. A retried claim with the same code from the same computer is the existing idempotent replay.
- **Stale heartbeat:** the old till may have sold since its last heartbeat. BR-5 covers the open shift on the server; unsent sales the cloud never heard of are a known risk (§11).
- **Old computer is still running** when replaced: it is signed out on its next call; anything it had not sent stays on that computer (§11).
- **Two computers replacing the same till at once:** the claim locks the row (`PosProvisioningService.php:190-196`); the second claim's code is no longer valid. **UNVERIFIED** that the second gets a clear message.
- **Several branches:** only tills on the branch being set up are offered.
- **Tenant boundary:** the list and the pairing code are scoped to the signed-in owner's restaurant (existing `RestaurantScope`); replacing another restaurant's till must stay impossible (test).
- **Licence / plan:** replacing never uses a new seat; adding still checks it. A read-only subscription blocks the pairing code (`subscription.writable`) as today.
- **Revoked tills** are never offered.

## 10. Impact
| Area | Change |
|---|---|
| POS shared module | setup controller (`_placeWhenUnambiguous`, terminal list), `PosTerminalSummary` gains `shift_open`, `pending_count`, `last_seen_at`; terminal step / new alert; strings EN+AR |
| POS cloud app | `cloud_provisioning_repository.dart` keeps the extra fields |
| Cloud API | `PosProvisioningService::claim`: refuse active-till claim from another computer while a shift is open (BR-5); clear `previous_token_hash` (BR-6); tests |
| Contract | uses READY POS-BE-023 (pairing code + claim) and the terminal list; **one additive change**: a new error code on claim. Needs a contract note in both `BACKEND_TO_POS.md` copies. POS-BE-016's text ("warns, never refuses") is stale and should be corrected while there. |
| Data / migrations | none |
| Deploy order | cloud first (new refusal and token clear are safe for old POS builds: an old till never claims an active till from another computer), then the POS build |
| Docs | `pos-cloud-sign-in-setup` docs are stale since `9f1b7d2` (setup files and `PosProvisioningService.php` changed); `pos-terminals-pairing` has no folder |

## 11. Dependencies, known gaps, risks
- **Unsent sales on a dead computer:** if the old computer died with sales it never sent, the cloud cannot know; the stale `pending_count` may read 0. Those sales are lost to the cloud either way; this feature does not make it worse but cannot prevent it.
- The new computer inheriting an open shift is prevented by BR-5; today's behaviour without it is **UNVERIFIED**.
- The name "كاشير البار" of the till created on 2026-12-28 did not come from the code default (`Till`); its source is **UNVERIFIED** (not needed for this feature).
- Changes a cloud service on the path to `main` (production): needs `/release-check` before any push.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1, AC-7 | POS widget/unit: `test/features/auto_placement_test.dart` (the test at `:129` changes meaning), `terminal_adoption_test.dart` |
| AC-2, AC-4, AC-6 | POS widget test of the alert (replace, disabled row with reason, add) |
| AC-3, AC-5 | Cloud feature tests in `tests/Feature/Pos/PosProvisioningTest.php`: different-computer claim of an active till; open-shift refusal; old token (current and rotated) refused afterwards; cross-tenant refusal |
| AC-8 | widget test in Arabic; **a person looks** at the alert on a real till |
| end to end | **a person** resets a till against the local stack and checks the dashboard count |

## 13. Decisions and open questions
**Decided (2026-12-28, owner):**
- D1 Always ask when the branch already has an active till (not only an optional choice).
- D2 Block replacing a till with an open shift or unsent sales (not warn-and-allow).
- D3 Fix the old-token gap in the cloud as part of this feature.

**Decided while building (2026-12-28, plan approved by the owner):**
- Q1 → unsent sales are checked on the POS only.
- A till row that never stored a fingerprint counts as another computer (the server cannot prove it is the same one); its open shift must be closed or force-closed first.
- Every claim (not only a replacement) clears the spare rotated token.

**Open:**
- Q1 (closed, see above) Should the server also refuse when the last heartbeat reported `pending_count > 0` (stale but cheap), or leave unsent sales to the POS check only? Suggested: POS only, because a dead computer's last report would block the replacement forever.
- Q2 Suggestion (not asked for): after "Add a new till", offer to revoke tills not seen for a long time.

Next: `/implement pos-replace-till-on-setup`. Needs approval for: the cloud change to the claim (a new refusal = an order/shift-state rule and an additive contract change), and the release to `xorder-cloud` `main` before the POS build.
