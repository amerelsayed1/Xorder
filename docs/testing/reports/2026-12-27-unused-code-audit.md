# Unused code, assets and scripts audit — 2026-12-27

**Scope:** whole monorepo at HEAD `6d1c8246` (branch `feat/floor-sections-timers`), including the uncommitted work-in-progress files as consumers.
**Mode:** read-only. Nothing was edited, deleted, installed, formatted or migrated. No `.env` or `db-backups/` access.
**Method:** import and reference graphs built with `git grep` and small parsing scripts. `php artisan route:list --json` gave 320 routes and ran without a DB. `dart analyze` exited 0 with 499 issues and no unused or dead-code diagnostics. No knip or depcheck was available, so the JS side was checked with grep. I re-checked a sample of the HIGH items by hand (see "Spot checks").

Confidence: **HIGH** means zero references outside the definition. **MEDIUM** means the only references are in tests or docs, or a dynamic use is possible. **LOW** means cosmetic or needs a check in the running app.

## Headline

| Area | Dead files | Dead symbols / keys | Unused deps | Disk junk |
|---|---|---|---|---|
| Laravel API | 0 classes, 0 unrouted controller methods | ~10 enum/model helpers, 14 relations, 4 lang keys | `laravel/sanctum` (probably) | — |
| Vue (web/landing/menu/packages) | 5 files | 3 exports, ~306 i18n keys (mostly retired pages), 19 menu keys | `@vue/test-utils`, likely `flowbite` | `apps/xorder-cloud/.turbo` 40 MB |
| Flutter POS | 1 dead file, 4 test-only files in prod lib (one is 2,055 lines) | ~6 symbols incl. a dead branch-sales chain, 62 + 12 l10n strings | 6 pubspec deps | — |
| Root / scripts | 1 compose file, 2 example notes, archived skills | — | — | **~875 MB** of stray Flutter build output |

## 1. Repository root and scripts

| Item | Evidence | Conf. | Action |
|---|---|---|---|
| `apps/xorder_pos_cloud/` (660 MB), `apps/xorder_pos_offline/` (135 MB), `apps/xorder_pos_waiter/`, `packages/` (78 MB), `.turbo/` (2.4 MB) at the **workspace root** | Ignored by root `.gitignore` as "stray Flutter build output from runs started at the workspace root". They contain only `build/`, `.dart_tool/`, `macos/` and `windows/` output. The real code is under `apps/xorder-pos/`. | HIGH | Safe to delete locally (untracked, ignored). |
| `apps/xorder-cloud/.turbo/` (40 MB) | Turborepo cache | HIGH | Safe to delete; it is rebuilt when needed. |
| `apps/xorder-cloud/docs/video/*.mp4` (4 files, ~20 MB tracked) | 0 references in the whole repo | MEDIUM | Marketing material: move it out of git (or to LFS) if it is not needed in the repo. |
| `apps/xorder-cloud/docker-compose.doppler.yml` | No script, Makefile or CI uses it. Only its own comment and 2 QA docs name it, and those docs say it runs the local stack with the **prd** `JWT_SECRET` (XORD finding). | MEDIUM | Delete it or fix it as part of that QA finding. |
| `app-instructions/*.CLAUDE.example.md` | Mentioned only in `README.md` and the harness report | LOW | Keep as docs, or fold into README. |
| `.claude/skills-archive/2026-10-22/` (13 skills) | Archived on purpose (see `docs/harness/SKILL_CONSOLIDATION_2026-10-22.md`) | LOW | Delete once the archive is no longer wanted; it is in git history anyway. |
| `scripts/harness/route-index.py`, `web-route-index.py` | Not called by `verify.sh` or CI; run by hand to regenerate `docs/architecture/*-route-index.md` | LOW | Keep (manual tools). |
| `apps/xorder-pos/scripts/sync-coordination.sh` | Byte-identical to `apps/xorder-cloud/scripts/sync-coordination.sh`. Both still resolve their paths after the monorepo import. Nothing calls either one. | LOW | Keep one copy. |
| `apps/xorder-pos/scripts/check.sh:13` | The comment points to `test/data/pg_fixture.dart`, which has moved to `packages/xorder_pos_test_support/lib/pg_fixture.dart` | LOW | Fix the comment. |
| Root `package.json` `"lint": "turbo run lint"` | No workspace defines `lint`, so the command does nothing | LOW | Remove, or add lint scripts. |

Everything else at the root is live: the Makefile targets, `scripts/deploy/remote.sh`, the nginx confs, `issue-cert`, the cohost compose, `verify.sh`, `check-*.py`, `dev.sh`, the installer `.iss` and `provision.ps1`, and `package_macos.sh`.

## 2. Laravel API (`apps/xorder-cloud/apps/api`)

**The API is clean at the class level.** All 423 files under `app/` are referenced by production code. All 355 public controller methods are routed. The only view and every seeder, factory and fixture are used.

**Dead helpers (HIGH, 0 references, tests included):**
- `requiresNote()` in `app/Enums/InvoiceVoidReason.php`, `PaymentVoidReason.php`, `PurchaseCloseReason.php` and `StockAdjustmentReason.php`. Check whether the FormRequests duplicate this rule before you delete it.
- `OrderingMode::usesSystem()`
- `PurchaseStatus::isClosed()`
- `RoleEnum::isSuperAdmin()`, `RoleEnum::platformRoles()`
- `SupplierPaymentMethod::expectsReference()`
- `User::isSuperAdmin()`, `User::isRestaurantStaff()`
- `Notification::isRead()`
- `ActivityLogReader::pathForDate()`

**Unused model relations (HIGH, harmless):**
- `BillRequest::menuSession`, `seenBy`, `completedBy`
- `InternalReview::menuSession`, `billRequest`
- `Order::readyBy`, `menuSession`
- `ComboGroupItem::comboGroup`
- `PosLicence::supersededBy`
- `RestaurantFeature::enabledBy`
- `ReviewInternalNote::review`
- `Supplier::updatedBy`
- `Option::optionGroup`

These relations cost nothing at runtime. Removing them is optional.

**Medium:**
- `AuditLog::getCategoryAttribute()`: not appended and never read. The reader derives the category itself.
- `StockCosting::costOfGoods()`: only called from a parity unit test.
- `Order::waiterShift()`: only used by an untracked work-in-progress test, so it is about to be used.

**Lang keys:** en and ar `xorder.php` match exactly (413 keys each). Dead in both languages (HIGH): `xorder.messages.category_has_items`, `xorder.messages.review_not_found`. (The audit also listed `xorder.pos.default_tender_cash` and `default_tender_card`. That was wrong: they are built dynamically in `PosProvisioningService.php:677`; see the clean-up log.) `xorder.capabilities.purchase_manage` is used only by tests (MEDIUM).

**Commands:** `activity:backfill` is manual-only and was probably a one-off (LOW; ask before removing). The skeleton `inspire` command is still in `routes/console.php` (LOW).

**Packages:**
- `laravel/sanctum` is MEDIUM: auth uses the custom `jwt` guard, and there is no `auth:sanctum` and no Sanctum `createToken`. The 2 `createToken` hits are `Password::createToken` for password reset. What remains of Sanctum is the `HasApiTokens` trait, `config/sanctum.php` and the auto-registered `/sanctum/csrf-cookie` route. **The `personal_access_tokens` migration must stay** (it has already run in production).
- `mockery/mockery` (dev, LOW) is never used.
- The `postmark`, `resend`, `ses` and `slack` stubs in `config/services.php` are skeleton leftovers (LOW).

## 3. Vue apps and packages (`apps/xorder-cloud/{apps,packages}`)

**Dead files (HIGH, 0 imports, re-checked):**

| File | Note |
|---|---|
| `apps/web/src/pages/dashboard/CombosView.vue` (300 lines) | No route. The backend `api/dashboard/combos` and `CombosTest` still exist, so either the combos UI was retired or it was never linked (**product decision**). |
| `apps/web/src/lib/mapLink.js` (70 lines) | The backend `geo/resolve-map-link` (`MapLinkController`) has no frontend caller either. |
| `apps/landing/src/components/HeroPhone.vue` | Dropped in commit `ab508f83`. |
| `apps/landing/src/components/ShowcaseSection.vue` | `LandingView` now builds the section inline. |
| `apps/landing/src/components/DashboardIllus.vue` | Its only importer is the dead `ShowcaseSection`. |

**Dead exports:**
- `apps/menu/src/api.js` `saveCustomer()` (HIGH). The backend route `POST public/restaurants/{slug}/customers` is still live.
- `apps/web/src/pages/dashboard/qr/qrPrint.js` `SOURCES` (HIGH).
- `apps/web/src/lib/quantity.js` `isWholeMilli`: used only by tests.

**i18n:**
- `packages/ui/src/i18n/index.js`: en and ar match (2,693 keys each). **About 306 keys are unreferenced** (MEDIUM, because some keys are passed in variables). Clearly dead groups:
  - `my_plan.*`: 31 of 34 keys (the `plan` route is now a redirect)
  - `req.*`: 21 of 23 (the requests board was retired)
  - `landing.*`: 85 of 125 (copy from before the `lp.*` rewrite)
  - `landing_admin.*`: 33
  - `restaurant.*`: 21
  - `dashboard.*`: 14 (the old setup wizard)
  - `nav.*`: 12
  - `pos_money.*`: 12
- Menu `useLocale.js`: 19 of 204 keys unreferenced (MEDIUM; `App.vue` calls `t(v)` dynamically).

**Dependencies:**
- `@vue/test-utils` (root dev) is never imported (HIGH).
- `flowbite` in `apps/web` is only imported for its side effects, and there are 0 `data-modal-toggle` / `data-dropdown-toggle` attributes for it to act on. It probably does nothing (MEDIUM-HIGH; check in the browser before removing).
- `apps/menu` uses `tailwindcss` without declaring it, so it only resolves through hoisting. It also pins `@vitejs/plugin-vue ^5`, while the other apps use `^6` (LOW, consistency).

Assets, CSS and router: every asset, font and CSS file is referenced. Every nav target exists. `apps/menu/public/favicon.ico` is probably never served, because the menu lives under `/menu/` (LOW).

## 4. Flutter POS (`apps/xorder-pos`)

**Dead or test-only code in production `lib/`:**

| Path | Status | Conf. |
|---|---|---|
| `packages/shared_module/lib/domain/services/eta_signer.dart` (117 lines) | Imported by nothing. `docs/pos/production-readiness.md` calls it a deliberate placeholder. | HIGH (owner's call) |
| `packages/shared_module/lib/data/fakes/fake_repositories.dart` (**2,055 lines**) | Only tests and test_support use it, yet it ships in the production package. Move it to `xorder_pos_test_support`. | HIGH |
| `shared_module/lib/core/ui/widgets/failure_card.dart`, `permission_gate.dart`, `core/money/currency.dart` | Only tests use them. | HIGH |
| In-file fakes: `FakeConnectivityProbe`, `InMemoryLicenseStore`, `FakeTerminalFingerprint`, `InMemoryLicenceCheckStore` | They live inside production files. Move them to test_support. | MEDIUM |

**Dead symbols:**
- **The cloud branch-sales chain is dead at runtime.** `branchSalesSourceProvider` and `branchSalesAllowedProvider` (`shared_module/lib/app/branch_sales_providers.dart`) are named only in comments (I re-checked this). That leaves the cloud override `_platformBranchSales` (`xorder_pos_cloud/lib/wiring.dart:129`) and `branch_sales_api.dart` with no reader. **Decide whether this is unfinished POS-BE-029 work or dead code.**
- `operatorInitialsProvider`: only tests use it.
- `waiterMono()` and `waiterMonoFamily` (waiter `theme.dart`): 0 uses.
- `moneyText` (waiter `widgets.dart`): only tests use it.
- `app_strings.dart`: 62 strings are never used and 12 are used only by tests. Each one is 3 lines (abstract, en, ar). Examples: `aboutMode`, `enterYourPin`, `floorPlan`, `syncUnsent`, `paneInvoices`, `menuImportFailed`.

**Assets (HIGH, 0 references):**
- `shared_module/assets/icons/xorder_app_icon_1024.png`
- `xorder_adaptive_foreground_432.png`
- `xorder_logo_official.svg`

**Unused pubspec dependencies:**
- `shared_module`: `connectivity_plus` (a native plugin that is still linked into both apps), `intl`, `cupertino_icons`.
- `xorder_pos_cloud`: `excel`, `file_picker`, `flutter_localizations` (they come through shared_module), and the dev dependency `cryptography`.
- `xorder_pos_offline`: `dio`.

**Live, not dead:** `xorder_pos_offline` is still built by CI (`pos-windows-installer.yml` matrix), and all shared code is in `shared_module`. Every go_router route is reachable. All packages are depended on. The waiter app is not built by CI.

**Risk found along the way:** the untracked `shared_module/lib/core/ui/widgets/xorder_logo.dart` and `lib/features/branding/restaurant_logo.dart` are already imported by tracked, modified files. If you commit the modified files without them, the build breaks.

## Spot checks

I re-ran these myself with `git grep` after the agents reported:
- API: `requiresNote`, `usesSystem`, `isRead`, `pathForDate` and the 4 lang keys appear only at their definitions. Sanctum has no `auth:sanctum`.
- Vue: `CombosView`, `mapLink`, `HeroPhone`, `ShowcaseSection` have 0 hits. `DashboardIllus`'s only importer is `ShowcaseSection`. `saveCustomer` appears only in `api.js`. `@vue/test-utils` appears only in `package.json`.
- POS: `eta_signer.dart` and the 3 icons have 0 hits. `waiterMono` appears only in `theme.dart`. The branch-sales providers appear only in comments outside their own file. `connectivity_plus` and `intl` have 0 imports.

Not checked: unused CSS selectors, component props and emits, enum cases, FormRequest rule keys, unused native plugin size, and waiter `strings.dart`. Name-based checks would miss dynamic or string-built uses, so re-run `git grep -nw <name>` right before each removal.

## Clean-up log

- **2026-12-27, step 1 done:** deleted the ignored stray build folders at the workspace root and `apps/xorder-cloud/.turbo` (about 915 MB). Nothing tracked changed.
- **2026-12-27, step 2 done (Vue), not committed:**
  - `git rm` of `CombosView.vue`, `mapLink.js`, `HeroPhone.vue`, `ShowcaseSection.vue` and `DashboardIllus.vue`. The deletions are staged.
  - Removed `saveCustomer()` from `apps/menu/src/api.js`. It is obsolete, not a lost call: commit `bd74bab1` removed its last caller when WhatsApp-only menus started posting a pending order, and that order records the customer.
  - Removed `SOURCES` from `qr/qrPrint.js`.
  - `pnpm remove -w @vue/test-utils` deleted 157 lockfile lines. As a side effect pnpm moved Vite's `picomatch` from 4.0.4 to 4.0.7 (patch level).
  - Verified:
    - `pnpm test`: 18 files, 130 tests passed.
    - `pnpm --filter ./apps/{web,landing,menu} build`: all three built with no errors.
    - Not checked in a browser.
  - Left for later:
    - The i18n keys that only the deleted files used (`landing.phone_mock_note`, `landing.showcase_*`); they belong to the i18n clean-up.
    - The backend routes `POST public/restaurants/{slug}/customers`, `api/dashboard/combos` and `geo/resolve-map-link`, which now have no frontend caller (an owner decision).

- **2026-12-27, step 3 (POS), not committed:**
  - `git rm` of the 3 unused icons in `packages/shared_module/assets/icons/` (`xorder_app_icon_1024.png`, `xorder_adaptive_foreground_432.png`, `xorder_logo_official.svg`). The `.png` logo is still used and stays.
  - Removed `waiterMono()` and `waiterMonoFamily` from `apps/xorder_pos_waiter/lib/theme.dart`.
  - Removed **60** never-used strings from `app_strings.dart` (354 lines: the abstract declaration with its doc, the English and the Arabic override).
    - The list was re-derived: a name with 0 word matches in any other tracked or untracked Dart file, and exactly 3 in the file itself.
    - The agent's 62 used a looser rule. Test-only strings were kept.
    - The file already had uncommitted owner edits. Only whole entries were removed (backup in the session scratchpad).
  - Verification:
    - `scripts/check.sh` run 1: exit 1, 2,961 passed and 1 failed. The failure was `test/_scratch/xord151_probe_test.dart`, which another writer deleted mid-run ("Error when reading"). `shared_module` analyze: 0 errors, 0 warnings.
    - Run 2: exit 1, 2,957 passed and 1 failed. `follow_business_language_test.dart` could not find `screenLanguageFor`, because `providers.dart` was being edited by another writer at 15:52 during the run. Run alone afterwards it passed 5/5.
    - Because `check.sh` stops at the first failing member, the remaining members were run with the same commands from a scratch copy of the script:
      - test_support: analyze clean.
      - offline: 872 + 6 passed.
      - cloud: 251 + 188 passed.
      - waiter_link: 33 passed.
      - waiter: 25 passed.
      - SQLite stage: shared suites 422 passed (16 skipped), cloud `test/data` 363 passed (8 skipped).
    - The test databases were dropped afterwards (1 of 1).
    - **Every POS member and both SQLite stages are green with these removals.**
- **2026-12-27, step 4 (API), not committed:**
  - Removed `requiresNote()` from the 4 reason enums. The rule is enforced by `required_if:reason,other` in `VoidSupplierInvoiceRequest`, `VoidSupplierPaymentRequest`, `ClosePurchaseOrderShortRequest` and `StoreStockAdjustmentRequest`.
  - Removed `OrderingMode::usesSystem()`, `RoleEnum::isSuperAdmin()` and `::platformRoles()`, `SupplierPaymentMethod::expectsReference()`, `User::isSuperAdmin()` and `::isRestaurantStaff()`, `Notification::isRead()` and `ActivityLogReader::pathForDate()`.
  - **Kept** `PurchaseStatus::isClosed()`: its enum documents an isEditable / isOpen / isClosed mirror of the till.
  - Removed the lang keys `xorder.messages.category_has_items` and `review_not_found` (en and ar).
  - **Correction to the audit:** `xorder.pos.default_tender_cash` and `default_tender_card` are NOT dead. They are built as `'xorder.pos.default_tender_'.$kind` in `PosProvisioningService.php:677`. The first full run caught this (1,655/1,657, 2 failures in `PosDefaultTendersTest`), and both keys were restored.
  - Verification: `make test-cloud` (SQLite in-memory): **1,657/1,657 passed, 10,124 assertions**. Every changed PHP file passes `php -l`.

## Suggested clean-up order (each step needs approval, per CLAUDE.md)

1. **No risk, local only:** delete the ~875 MB of root stray build folders and the `.turbo` caches.
2. **Vue:** remove the 5 dead files, the 2 dead exports and `@vue/test-utils`. Then run `pnpm test` and a build.
3. **POS:** remove the 3 icons, `waiterMono` and the unused pubspec deps. Move `fake_repositories.dart` and the in-file fakes to `xorder_pos_test_support`. Then run `scripts/check.sh`.
4. **API:** remove the enum and model helpers and the 4 lang keys. Then run the full `php artisan test`.
5. **Owner decisions:**
   - Combos UI (retired or missing?)
   - Map-link endpoint
   - Menu `saveCustomer` and its route
   - POS branch-sales chain (POS-BE-029)
   - `eta_signer.dart`
   - Sanctum removal (needs a plan; the migration stays)
   - `flowbite` (check in the browser)
   - The i18n dead groups
   - `docker-compose.doppler.yml`
   - The tracked demo videos
