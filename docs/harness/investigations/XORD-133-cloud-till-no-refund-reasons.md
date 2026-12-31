# XORD-133 — A cloud till has no reason lists, so no refund can be completed

Status: investigated · 2026-12-14 · Confidence: **confirmed** for the mechanism (deterministic code path, matches the live symptom); not reproduced by an automated test (see §2) · Verified against: Xorder-mono `baacf5a6` plus uncommitted POS changes (`apps/xorder_pos_cloud/lib/data/cloud/*`, `wiring.dart`; none touch this path)

## 1. Symptom

- **Where:** XOrder POS - Cloud, terminal 4 "Front counter", restaurant 2, local stack, signed in as the owner.
- **Steps:** Orders (F7) → MAIN-2026-000006 → استرجاع → حسب المبلغ → 10 → type a reason in the "ملاحظة" box → استرجاع.
- **Expected:** the refund is issued, or the sheet offers a list of reasons to pick from.
- **Actual:** no reason list appears. Every press answers "اذكر سبب الاسترجاع." and no refund is ever issued. The same holds for refund by item.

## 2. How it was reproduced

- **Live:** reproduced on the real till, as in §1 (2026-12-14, report `docs/testing/reports/2026-12-14-real-user-e2e.md`, "Live till session").
- **Automated: not reproduced.**
  - The widget harness in `packages/shared_module/test/features/cloud_setup_collapsed_test.dart` has no platform bundle. Its own comment (line ~396) says so, and it expects `defaults.calls == 0` on every path.
  - The defaults step is therefore never reached there, file-based or not.
  - A reproduction needs that harness given a bundle, or `apps/xorder_pos_cloud/integration_test/` with its PostgreSQL and platform fakes. Neither was run.
- **The till's own data file was not opened.** It is encrypted with a key in the OS keychain, and reading it would mean extracting a credential.

## 3. Root cause

On a cloud till the defaults seeder is never called, because a check left over from the PostgreSQL design blocks it.

1. `SetupController._seedLocalDefaults` (`packages/shared_module/lib/features/setup/application/setup_controller.dart:2213-2224`) returns early when `state.adminDatabasePassword.isEmpty` (line 2217).
2. A cloud till keeps its data in its own encrypted SQLite file. Setup takes the `embedded` branch (`setup_controller.dart:1724-1765`): it calls `embedded.prepare()` and skips the installer credentials and the database builder. Nothing on that branch sets `adminDatabasePassword`; it is set only at lines 689 (typed on the offline pane) and 1952 (installer credentials).
3. So on every cloud till both callers of `_seedLocalDefaults` return before seeding. The callers are provisioning (line 1853) and "Download menu" / `syncCatalogue` (line 2129).
4. The seeder they would have called, `cloudDefaultsSeeder` (`apps/xorder_pos_cloud/lib/data/local/cloud_datastore.dart:92-98`), takes the password as `_` and never uses it.
5. `pos_reason_codes` (every scope) and order types are therefore never written. `reasonCodesProvider(ReasonScope.refund)` returns `[]`.
6. The refund sheet requires a picked reason: `refund_sheet.dart:635-642` → `ReasonPicker.isSatisfied` (`core/ui/widgets/reason_picker.dart:62-73`), where `required && reason == null` is false. The policy defaults to required (`SystemReasons.defaultRequirement`, `domain/models/reason_code.dart:397`).
7. A typed note cannot satisfy it, so the refund is refused for good.

**What is what:**
- **Cause:** the guard at `setup_controller.dart:2217`.
- **Symptom:** the refusal on the refund sheet.
- **Contributing conditions:**
  - The guard (3ce475a07) predates the file-based till (52d3e2972), which changed the seeder but not the guard.
  - `ReasonPicker` gives no "no reasons configured" message when the list is empty.
  - The note box is labelled as optional.

## 4. Evidence and alternatives ruled out

- **Evidence:**
  - The code path above, read line by line.
  - `git blame`: the guard is from 3ce475a07; the embedded branch and `cloudDefaultsSeeder` are from 52d3e2972.
  - Live, no reason list renders on the refund sheet.
- **Prediction checked:** every required scope should behave the same.
  - The discount sheet asks for a reason only when a discount is above the cashier's limit (`discount_sheet.dart:270-297`, the supervisor override). The owner has no limit, so a discount went through live. That fits.
  - A cashier's over-limit discount, a price override (`price_override_dialog.dart:347-352`) and a void would hit the same empty list. These are predicted, not seen.
- **Ruled out:**
  - **The platform bundle wiping reasons:** `apps/xorder_pos_cloud/lib/data/cloud/bootstrap_seeder.dart` (including its uncommitted diff) never touches `pos_reason_codes`.
  - **The reasons repository bound to "unconfigured":** `reasonsRepositoryProvider` (`app/providers.dart:216`) gates on `PosDatabase.hostFor`, the same as the 40 other repositories. Sales, orders and shifts work on this till, so the host is set.
  - **The seeder itself being wrong:** `apps/xorder_pos_cloud/test/data/cloud_datastore_test.dart:55` and `test/data/cloud_defaults_seed_test.dart:67` call it directly and assert that rows exist. The seeder works; it is just never called.
- **Why the tests missed it:** they test the seeder in isolation and the wizard without a bundle. Nothing asserts that a cloud setup with a bundle ends with reasons in the file.

## 5. Impact

- **Every cloud till set up since 52d3e2972, all venue models.**
  - **Refunds** (by item and by amount) cannot be issued.
  - **Predicted, not seen live:**
    - Discounts above a cashier's limit and price overrides cannot be approved, because the supervisor dialog needs a reason.
    - Voids that require a reason are blocked.
    - Pay-in and pay-out reasons (optional) show no list.
    - Order types are not seeded, but the till still showed صالة/تيك أواي/دليفري. Where those come from is UNVERIFIED.
- **Operator view:** a café or food truck with an unhappy customer can't give money back on the till. The cashier pays from the drawer by hand, and the drawer comes up short at close with nothing recorded.
- **Data already wrong:** none written, since the refund never happens. A cash refund done by hand outside the till leaves an unexplained variance.
- **Hides XORD-109** (refund by amount never syncs), which cannot be re-tested until this is fixed.
- **Tenancy and permissions:** no exposure.

## 6. Fix options (narrowest first)

1. **Drop the password condition for the file-based till.**
   - In `_seedLocalDefaults`, return early on an empty password only when there is no `embeddedDatastoreProvider`, or let the seeder decide whether it needs one.
   - One line. It also heals existing tills on their next "Download menu".
   - Keep the `isChild` and `businessId == null` guards.
2. **Seed at open:** also run `cloudDefaultsSeeder` when the cloud datastore opens. It is an idempotent upsert, `DO NOTHING` on SQLite.
   - This heals tills already in the field without the owner pressing anything.
   - It costs one write per start.
3. **UI safety net, in addition:** when the required scope has no reasons, let the typed note satisfy the requirement, and show "no reasons configured".
   - This weakens the audit rule a little.
   - The owner decides (domain: a refund reason is normally required).

**Must not change:**
- The seeding stays an upsert that keeps a business's edited names.
- The refund requirement default (SRS: required).
- No platform contract change; reasons are the till's own.

## 7. Tests the fix needs

- **In `cloud_setup_collapsed_test.dart`, group "a till whose data is its own file":** a case where the bundle lands (fake `_seedFromPlatform` success) and `defaults.calls == 1` with an empty admin password.
  - The existing offline case must keep `defaults.calls == 0` when there is no business id.
- **In `apps/xorder_pos_cloud/test/data/cloud_datastore_test.dart` (if option 2):** opening an existing file with no reason rows seeds them, and a second open creates none.
- **Run:**
  - `cd packages/shared_module && flutter test test/features/cloud_setup_collapsed_test.dart test/data/cloud_defaults_seed_test.dart`
  - `cd apps/xorder_pos_cloud && flutter test test/data/cloud_datastore_test.dart`
  - Then `scripts/check.sh`.
- **Live:** re-run the §1 steps, then re-test XORD-109.

## 8. Approvals the fix needs

- No migration, no API contract change, nothing reaching `xorder-cloud` `main`.
- POS release only, which ships through the Windows installer.
- Option 3 changes a money-audit rule and needs the owner's decision.

## 9. Open questions and what could not be verified

- Not reproduced by an automated test (see §2).
- The till's data file was not inspected, so "zero reason rows on terminal 4" is inferred from the UI and the code, not read from the file.
- It is UNVERIFIED where the till's order-type tabs come from when order types were never seeded.
- The over-limit discount, price override and void blocks are predicted, not observed.
- `/project-documentation context` was not run for this investigation, and the feature inventory has no "reason" entry (`grep -i reason docs/FEATURE_INVENTORY.md` returned nothing). The documentation gap is queued.
