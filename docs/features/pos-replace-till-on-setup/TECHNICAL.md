# Replace an existing till during setup: build plan (pos-replace-till-on-setup)

Status: **approved 2026-12-28 ("Approve, build all"); stages 1–5 built, uncommitted** · 2026-12-28 · Specification: [FEATURE.md](FEATURE.md) · Verified against: monorepo `2ca772c0`

Paths are relative to `apps/xorder-cloud/apps/api/` (API), `apps/xorder-pos/packages/shared_module/` (POS) or `apps/xorder-pos/apps/xorder_pos_cloud/` (cloud app), as marked.

## 1. Specification claims re-checked against the code

| Claim in FEATURE.md | Result |
|---|---|
| The claim skips the seat check for an active till and overwrites `fingerprint` and `device_token_hash` on the same row | Confirmed. API `app/Services/PosProvisioningService.php:197-213` |
| The claim never clears `previous_token_hash` | Confirmed. Rotation sets it (`PosProvisioningService.php:334-336`), the middleware accepts it for 24 h (`app/Http/Middleware/PosDeviceAuth.php:58-59`), and claim does not touch it |
| A reset computer counts as a *different* computer | Confirmed. The claim fingerprint is `sha256("xorder-pos-terminal:" + installationId)` (POS `lib/features/licensing/data/file_license_store.dart:78-91`). `installationId` is minted once per install, so moving the data folder aside gives a new id. |
| The cloud knows whether a till has an open shift | Confirmed. `pos_shifts.pos_terminal_id` + `status='open'` (migration `2026_09_02_000900`). `PosShiftService::current($terminal)` already answers it (`app/Services/PosShiftService.php:205`). |
| The terminal list already sends `shift_open`, `pending_count` and `last_seen_at` | Confirmed. `app/Http/Resources/PosTerminalResource.php:46-49`. The cloud app drops them (`cloud_provisioning_repository.dart:208-227`). |
| With one branch and nothing adoptable, setup registers by itself | Confirmed. POS `lib/features/setup/application/setup_controller.dart:1704-1720`, and pinned by `test/features/auto_placement_test.dart:129` |
| **New:** a dead till's open shift can still be closed | The dashboard already has `POST pos/shifts/{shift}/force-close` (API `routes/api.php:789`). The refusal can point there, so an open shift never blocks a replacement for good. |
| Contract copies | POS-BE-023 is READY in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:217`. The POS repo's copy does not mention POS-BE-023 at all, so the copies have drifted. POS-BE-016 still reads "warns, never refuses" (`:210`), which is stale. |

No discrepancy blocks the plan.

## 2. What is reused
- **Adopt path** (issue a pairing code, then claim) for replacing: POS `cloud_provisioning_repository.dart:239-277`, controller `registerTerminal()` with `adoptTerminalId` (`setup_controller.dart:2010-2120`). Replace is "adopt an active till": no new endpoint and no new client call.
- **Seat rules**: unchanged. Replacing an active till spends no seat (`PosProvisioningService.php:197-199`); add still calls register with its seat check.
- **Refusal wording**: `provisioningRefusal` (POS `lib/app/labels.dart:215`) turns a server code into the wizard's language.
- **Terminal step tiles** `_ChoiceTile` and `PosButton` (POS `lib/features/setup/presentation/setup_panes.dart:1190-1300`).
- **Open-shift lookup** `PosShiftService::current`.

## 3. Impact
| Area | Change |
|---|---|
| Cloud API | `PosProvisioningService::claim`: (a) refuse an active till claimed from a different fingerprint while it has an open shift, with new code `TERMINAL_SHIFT_OPEN` (422, the status every other claim refusal uses), inside the existing transaction and after the row lock, so nothing is written and the pairing code stays unused; (b) every claim also clears `previous_token_hash` and `device_token_rotated_at`; (c) the audit entry gains `replaced_device: true/false`. Lang strings EN and AR. |
| Schema | none |
| Contract | additive: one new claim error code under POS-BE-023. Both `BACKEND_TO_POS.md` copies get a note; POS-BE-016's title is corrected. No response shape changes. |
| POS model | `PosTerminalSummary` gains `shiftOpen`, `pendingCount` and `lastSeenAt`, defaulting so existing `const` constructors still compile. It also gains `isReplaceable` (active, no open shift, `pendingCount == 0`). `isAdoptable` is unchanged. |
| POS cloud app | `_terminalFrom` reads the three fields |
| POS setup controller | `_placeWhenUnambiguous` does not register when the single branch has an active till. The terminal step then shows. |
| POS setup UI | the terminal step lists the branch's active tills as "Replace ‹name›" rows (last seen), with blocked rows disabled and their reason shown. Pressing the button on a replace row opens a confirmation alert (BR-3) before claiming. "Add a new till" stays. |
| POS strings | about 8 new EN/AR strings and one refusal mapping |
| Tenant isolation | unchanged: the list and the pairing code are owner-JWT and `RestaurantScope`; claim looks the code up by restaurant. A test proves another tenant's till cannot be targeted. |
| Money and order state | a shift can no longer move to another computer by a claim. No totals are touched. |
| Offline | setup is online-only today; a failed claim changes nothing and can be retried (one transaction) |

**Domain lens:** this helps all four venue models. It matters most to cafés and food trucks with a 1–2 seat licence, where the silent extra till hits `TERMINAL_SEAT_LIMIT`. Nothing assumes tables or addresses. A food truck whose computer died with a shift open is helped by the force-close hint, not blocked.

## 4. Stages

### Stage 1: cloud claim guard and token clear (API)
- `app/Services/PosProvisioningService.php`, `claim()`:
  - After the revoked check, compute `$replacing = $terminal->isActive() && ($terminal->fingerprint === null || $fingerprint === null || ! hash_equals($terminal->fingerprint, $fingerprint))`.
  - If `$replacing` and `PosShiftService::current($terminal) !== null`, throw `PosApiException('TERMINAL_SHIFT_OPEN', 422)`.
  - Add `'previous_token_hash' => null, 'device_token_rotated_at' => null` to the `forceFill`.
  - Add `replaced_device` to the audit properties.
- `lang/en/xorder.php` and `lang/ar/xorder.php`: `errors.TERMINAL_SHIFT_OPEN` ("This till still has an open shift. Close it on that till, or force-close it from the dashboard, then try again.").
- **Tests** in `tests/Feature/Pos/PosProvisioningTest.php`:
  1. a different computer claims an active till: same row id and name, active count unchanged, no seat spent, old token gets `401 DEVICE_TOKEN_INVALID`;
  2. a till that rotated within 24 h: after the claim, **both** old tokens get 401 (AC-3);
  3. an open shift and a different computer: 422 `TERMINAL_SHIFT_OPEN`, `device_token_hash` and `fingerprint` unchanged, pairing code still unused, the old token still works (AC-5);
  4. an open shift and the **same** fingerprint: the claim succeeds (BR-8);
  5. a closed (or force-closed) shift: the replacement succeeds;
  6. tenant boundary: an owner of restaurant A cannot issue a pairing code for restaurant B's till (404), if not already covered.
- **Rollback:** revert the commit. There is no migration.

### Stage 2: POS model and parsing
- POS `lib/domain/repositories/repositories.dart:1150-1171`: the new fields and `isReplaceable`.
- Cloud app `lib/data/cloud/cloud_provisioning_repository.dart:208-227`: parse `shift_open` (bool), `pending_count` (int, default 0) and `last_seen_at` (ISO date, nullable).
- **Tests:** a parser test in the cloud app's existing provisioning-repository test (exact file located during the stage), and a unit test of `isReplaceable`.

### Stage 3: setup controller stops auto-registering beside an active till
- `setup_controller.dart` `connectTenant` / `_placeWhenUnambiguous`: return early when `pulledTerminals` has an `active` till on the only branch. Provisioned-till adoption and the empty-branch auto-register are unchanged (AC-7).
- A new `replaceTerminal(int id)` or reuse of `setAdoptedTerminal`: it sets `adoptTerminalId` to an active till only when `isReplaceable`. `registerTerminal` is unchanged, because adopting already issues a code and claims.
- **Tests** in `test/features/auto_placement_test.dart`:
  - `:129` is rewritten so that an active till on the branch stops the auto-register and the terminal step shows (AC-1);
  - no active till still auto-registers (AC-7, the existing test kept).

  In `test/features/terminal_adoption_test.dart`:
  - replace calls `adoptTerminal` with that id and registers nothing (AC-2);
  - a blocked till cannot be selected (AC-4);
  - add still registers (AC-6);
  - `TERMINAL_SHIFT_OPEN` from the server shows the translated refusal.

### Stage 4: terminal step UI, confirmation alert and strings
- `setup_panes.dart` `_TerminalPane`:
  - a "Replace an existing till" group: one `_ChoiceTile` per active till on the branch, its blurb showing when it was last seen;
  - blocked rows disabled, with "Shift open: close it first" or "N sales not sent yet";
  - "Add a new till" stays;
  - on a replace row the button reads "Replace this till" and opens `showDialog` with the name, the last-seen time and "the other computer will be signed out", with Cancel or Replace.
- `lib/core/l10n/app_strings.dart` (abstract, EN, AR): the new strings. `lib/app/labels.dart`: `'TERMINAL_SHIFT_OPEN' => s.refusalTerminalShiftOpen`.
- **Tests:**
  - a widget test of the pane and dialog in EN and AR (RTL): rows, disabled reason, the confirm step, and that Cancel claims nothing (AC-4, AC-8);
  - the refusal mapping test.

### Stage 5: docs and contract
- `BACKEND_TO_POS.md` in both repos: POS-BE-023 gains `TERMINAL_SHIFT_OPEN` and the cleared spare token; the POS-BE-016 title is corrected.
- `/project-documentation update pos-replace-till-on-setup` (API, DATABASE "none", TEST_PLAN, TEST_REPORT, CHANGELOG); inventory row; note the stale `pos-cloud-sign-in-setup` docs.

## 5. Rollout order and compatibility
1. **Cloud first.** An old POS never claims an active till from the wizard (`isAdoptable` is provisioned-only). The only old-POS path that meets the new refusal is a dashboard pairing code, typed into a new computer, for a till with an open shift; it then shows the server's own translated message (`provisioningRefusal` falls back to it). That is the intended block.
2. **POS build after.** A new POS against an old server would replace without the server's shift guard and leave the 24-hour token gap. The POS check (BR-4) still blocks on the reported `shift_open`. Do not ship the POS first.
3. The cloud release is a push to `xorder-cloud` `main` (production deploy): `/release-check` first, and the push is yours.

## 6. Verification commands
- Cloud: `cd apps/xorder-cloud/apps/api && php artisan test --filter PosProvisioningTest`, then `php artisan test` (SQLite; the row lock and PostgreSQL behaviour are reviewed by reading).
- POS: `cd apps/xorder-pos/packages/shared_module && flutter analyze && flutter test test/features/auto_placement_test.dart test/features/terminal_adoption_test.dart <new widget test>`, then the package's full `flutter test`. Also `flutter test` in `apps/xorder_pos_cloud` for the parser.
- **A person checks** (the local stack and the till running now): reset the till again, see the replace alert for "كاشير البار"/"كاشير ١", replace, and confirm the dashboard count stays the same and the old till is signed out.

## 7. Approvals needed
- **A1** The cloud claim change: a new refusal (an order/shift-state rule) and an additive contract code. *Required by the workspace rules.*
- **A2** The later release of the cloud change to `xorder-cloud` `main` (`/release-check`, then your push), before the POS build.

## 8. Open questions (the plan assumes the suggested answer)
- **Q1** Unsent sales are checked on the POS only (the server does not refuse on the stale `pending_count`), as FEATURE.md suggests, because a dead computer's last report would otherwise block a replacement forever.
- **Q2** The "alert" is the terminal step showing the existing tills plus a confirmation dialog when Replace is pressed. The alternative is a pop-up straight after sign-in. The plan takes the step-plus-dialog form because it reuses the existing screen and still shows the alert before anything is replaced.
- **Q3** (from FEATURE.md, not in scope) offering to revoke long-unseen tills after "Add".
