# Cloud till: username and password to start work, PIN to unlock — pos-cloud-password-sign-in

Status: proposed · 2026-12-26 · Source: the user's request, "for the current pos app we will make the first version to be cloud only so Login in cloud version should be using user name and password" · Verified against: monorepo `3caa61f5` (xorder-cloud and xorder-pos are one repository; both read at that revision)

## 1. Summary
On the **cloud till** (the first POS version, cloud only), a member of staff starts work by typing their **platform username and password**, which the platform checks online. After that, when the till locks, they unlock with their **PIN** as today. Every member of staff who can operate the till needs a username and password; PIN-only sign-in to start work goes away on the cloud till.

## 2. Why
Today anyone holding a four-digit PIN can start work on a till: sign in, open a shift and take over the drawer. PINs are short, get shared and get seen over a shoulder. Two staff set up with the same PIN cannot be told apart at the door (`shift_dialogs.dart:133-138` says so). For a cloud-only first version, the owner wants the stronger platform credential at the moment someone becomes responsible for the till, keeping the fast PIN for the many unlocks during a shift.
Venue models: café and food truck (pay first, one or two tills, frequent lock and unlock); restaurant (cashier plus waiters, shift handovers). Cloud kitchens with a till are covered the same way.

## 3. Goal and success
- Nobody can **start work** on a cloud till (sign in from the Start screen, or open a shift) with a PIN alone.
- Unlocking during work stays as fast as today: tap name, type PIN.
- Every start of work is checked by the platform and audited there with who, which till and when.
- Measured by: the acceptance criteria below passing; no PIN-only start-of-work path left on the cloud till.

## 4. Users, roles and permissions
| Who | What changes |
|---|---|
| Owner (`RESTAURANT_ADMIN`) | Starts work on the till with their dashboard username and password. Sets or resets staff passwords in Staff (existing reset: `StaffController.php:111-122`). |
| Staff who operate the till (`RESTAURANT_STAFF` with a POS role) | Start work with username and password; unlock with PIN. |
| Waiters on the handheld | **Not changed** by this description (see section 13). |

Existing permission identifiers kept as they are: opening a shift still needs the till capability `PosCapability.shiftOpen` (`shift_dialogs.dart:166-167`); the platform's `pos.operate` grant still decides who may operate a till. No new permission. **UNVERIFIED:** the exact platform capability name that maps to "may operate the till" for the bundle (the bundle sends `tenantCapabilities()`, `PosBootstrapService.php:360-363`).

## 5. Today
| Area | What exists (verified) |
|---|---|
| Platform login | `POST auth/login` checks **username + password** against the tenant resolved from the restaurant slug or host, refuses inactive accounts (403), audits success and failure, and returns a **dashboard JWT** (`AuthController.php:24-75`). Usernames are unique per restaurant (`LoginRequest.php:17`, migration `2026_07_21_000300_make_username_unique_per_tenant.php`). |
| Staff passwords | **Every staff account has a password.** If the owner leaves it empty when adding staff, a strong one is generated and shown once (`StoreStaffRequest.php:41-42`, `StaffController.php:86`). The owner can reset it (`StaffController.php:111-122`). So "PIN-only staff" are staff who **do not know** their password, not staff without one. |
| Till setup | The cloud till is set up by the **owner signing in** (feature `pos-cloud-sign-in-setup`, uses `auth/login`). |
| Staff on the till | The bundle carries every active owner and staff account with name, username, role, capabilities and the PIN as a salted hash (`PosBootstrapService.php:337-366`); "a cashier with no PIN gets null and simply cannot sign in offline". |
| Start of work on the till | **Start screen → Sign in**: name + PIN (`start_screen.dart:69-72` → `SignInDialog`, `shift_dialogs.dart:78`). **Home → Open shift**: name + PIN + float (`shift_dialogs.dart:131-145`, opens at `:235-238`). Both check the PIN on the till against the cached hash via `signInRefreshingStaff`, which can ask the platform for a staff list it does not know yet (XORD-055, `staff_refresh.dart`). |
| Unlock | **Lock screen**: tap a name tile, type PIN, checked against the cached hash so it works offline; five wrong PINs per name or ten per till lock out for a while (`lock_screen.dart:24-41`, `:147-216`). Idle for five minutes signs the person out and lands here (`lock_screen.dart:46-49`, `idle_lock.dart`). |
| Platform endpoint a **till** can call to check a staff password | **None.** No `pos.device` route checks a password (`routes/api.php`, device routes from `:868`). `auth/login` is not suitable as is: it issues a full dashboard token, and the till must not hold one per cashier. |
| Waiter handheld | Signs in on the platform with **username + PIN** (`PosWaiter/AuthController.php:49-66`, lockout `WaiterSignInLimiter`). |

## 6. Scope
**In:** the cloud till app (`xorder_pos_cloud`, on `shared_module`): the Start screen sign-in and the Open shift door ask for username + password and need the platform to say yes; the lock screen keeps the PIN; the platform gains one device-authenticated way to check a staff member's password; staff without a known password are told what to do.
**Out:** the offline till app (`xorder_pos_offline`) keeps name + PIN; the waiter handheld; changing the PIN rules; password rules themselves (length etc. stay `min:8`); single sign-on; letting a staff member change their own password on the till.

## 7. Behavior and business rules
- **BR-1** On the cloud till, **starting work** means either (a) signing in from the Start screen, or (b) opening a shift from Home. Both ask for **username and password** instead of PIN.
- **BR-2** The password is checked **by the platform**, online, for the restaurant this till belongs to, and the account must be active. The till never stores the password or a hash of it.
- **BR-3** No connection, no start of work: the till says the platform cannot be reached and offers retry. Someone already working keeps working (owner decision: everything is cloud for now).
- **BR-4** After starting work, the **lock screen unlocks with name + PIN**, as today, including after the five-minute idle lock.
- **BR-5** Opening a shift still needs the shift-open permission, asked separately so the refusal names the person (today's rule, `shift_dialogs.dart:161-167`, kept).
- **BR-6** Wrong passwords are limited on the platform per till and per username, and answered the same whether the username exists or not (today's PIN rule, `lock_screen.dart:37-41`, applied to passwords).
- **BR-7** Every successful and failed start of work is audited on the platform with the person (when known), the till and the time.
- **BR-8** A member of staff whose account has no PIN can still start work with their password, but cannot unlock the lock screen later; the till tells them to ask the owner for a PIN. **(assumption, see 13)**
- **BR-9** Staff who do not know their password are told on the till to ask the owner, who sets it in Dashboard › Staff (existing reset).

## 8. Acceptance criteria
- **AC-1** Given a cloud till online and an active cashier, when they enter the right username and password on the Start screen, then they are signed in and the platform records `signed in on till <name>`.
- **AC-2** Given the same, when the password is wrong, then they are not signed in and the message is the same as for a username that does not exist.
- **AC-3** Given the Home screen, when someone opens a shift, then the dialog asks for username, password and opening float, and the shift opens only after the platform accepts the password and the person holds the shift-open permission.
- **AC-4** Given the till cannot reach the platform, when anyone tries to start work, then nothing opens and the till says the platform cannot be reached, with retry.
- **AC-5** Given a cashier who started work and the till then locks (by hand or idle), when they tap their name and type their PIN, then the till unlocks to the same ticket, without the platform being asked.
- **AC-6** Given too many wrong passwords for one username or from one till, when another attempt arrives, then the platform refuses it, even with the right password, until the wait is over, and the till shows the wait.
- **AC-7** Given a suspended staff account, when its right password is entered, then the platform refuses it and the till says the account is not active.
- **AC-8** Given a username from another restaurant, when it is entered on this till, then it is treated as unknown (tenant boundary).
- **AC-9** Given the offline till app, then its sign-in is unchanged (name + PIN).
- **AC-10** Given the Arabic interface, then every new label and message appears in Arabic, right to left, and the password field accepts Arabic-Indic digits typed on an Arabic keyboard as their Latin digits **(assumption, see 13)**.

## 9. Edge cases and failure modes
- **Offline / flaky signal:** start of work refused (BR-3); a request that times out is not retried silently, the person tries again. Food trucks with poor signal are the most affected (section 11).
- **Idempotency:** checking a password changes nothing but the audit and the attempt counters; a repeated request is harmless.
- **Tenant boundary:** the platform resolves the restaurant from the till's device credential, never from what the till sends.
- **Concurrency:** two tills, one username: both may start work; the shift rules (one open shift per till) are unchanged.
- **Mid-shift handover:** a second cashier arriving mid-shift who has not started work on this till today: see open question Q1.
- **Arabic and digits:** password fields must not convert or mirror characters other than digits; usernames are compared lower-cased and trimmed as the platform does (`LoginRequest.php:31-32`).
- **Plan and licence:** cloud tills only exist on plans with POS; nothing new here.
- **Large data:** not applicable.

## 10. Impact
| Area | Change |
|---|---|
| Cloud API | One new device-authenticated endpoint (behind `pos.device`) that checks username + password for the till's restaurant and returns who it is; its own throttle bucket and lockout; audit events. **New contract item, not READY**: must be written into `BACKEND_TO_POS.md` (cloud copy owns it) and marked READY before the till uses it. |
| POS (`shared_module`, `xorder_pos_cloud`) | Start-screen sign-in and Open-shift dialogs take a password on the cloud till; the offline app keeps PIN. Lock screen unchanged. New strings in English and Arabic. |
| Dashboard | None required (password reset exists). Possibly a hint in Staff that till staff need to know their password (suggestion, Q3). |
| Data and migrations | **None expected.** Passwords and PIN hashes already exist on `users`. |
| Permissions | None new; no access narrowed for dashboard users. |
| Deploy order | Platform first (endpoint), then the cloud till build that uses it. A till older than this keeps PIN sign-in until updated. |
| Docs | `pos-cloud-sign-in-setup`, `pos-lock-signin` (no doc yet), `pos-signin-first-home`, `pos-pin`, FEATURE_INVENTORY. |

## 11. Dependencies, known gaps, risks
- **Risk: no signal, no start of work.** Accepted by the owner for v1 (cloud only). Hurts food trucks most.
- **Risk: staff do not know their passwords.** Generated passwords were shown once to the owner; expect a wave of resets on rollout. Rollout needs a note to owners.
- **Dependency:** the new platform endpoint (contract item) must be READY first.
- **Gap:** the domain guide has no rule on credential strength at the till; this decision should be recorded there (section 7 of `FOOD_SERVICE_DOMAIN.md`).
- **UNVERIFIED:** whether any cloud till build is already in the field that the platform must keep serving PIN-only start of work for.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1, 2, 6, 7, 8 | Cloud feature tests on the new endpoint: right, wrong, unknown and other-tenant usernames, suspended account, lockout per username and per till, audit rows. |
| AC-3, 4, 5 | Till widget tests (`shared_module` / `xorder_pos_cloud`) with a fake platform: password dialog, refusal wording, offline message, PIN unlock unchanged. |
| AC-9 | Offline app widget test: sign-in still name + PIN. |
| AC-10 | Localisation test for new strings; a person checks the Arabic screens. |
| End to end | A person signs in on a real cloud till against a local stack. |

## 13. Decisions and open questions
**Decided (2026-12-26, owner):**
- D1 Password at the start of work, PIN to unlock.
- D2 Everything is cloud for now: password sign-in needs internet; no offline password sign-in.
- D3 A username and password are required for every member of staff who can operate the till; staff who cannot sign in with a password must get one before they can start work.

**Open:**
- **Q1** A second cashier arriving mid-shift who has not yet signed in with a password on this till: may they use the lock screen with their PIN, or must their first sign-in of the day be with a password? *Recommended: first sign-in per person per business day on a till needs the password; PIN after that.*
- **Q2** BR-8: should staff without a PIN be allowed to start work at all, or should the till require both a password and a PIN to be set? *Recommended: allow, and say a PIN is needed to unlock.*
- **Q3** Suggestion only: show in Dashboard › Staff which till staff have never signed in with a password, to help the rollout.
- **Q4** Does the waiter handheld also move from PIN to password? Not asked; left out.
- **Q5** AC-10 assumption: password fields accept Arabic-Indic digits as Latin digits.

Next: `/implement pos-cloud-password-sign-in`. It will need approval for: the new platform endpoint and its contract item in `BACKEND_TO_POS.md` (deploy order: platform first); the change to how staff start work on the cloud till (an authentication change); anything reaching `xorder-cloud` `main`. No migration expected.
