# Test execution report: Roles, capabilities and gates

Verified against: 2026-10-20 · cloud `main 06bc8e3` · POS `main d592db8` (uncommitted files in both repos are documentation, agent/script files and two POS files outside this feature; none is cited as evidence unless stated). Core state: `drafted` (author self-check, mechanical citation check; five independent passes (rounds 1-5), criterion not met: `docs/validation/2026-10-20-batch1-*-report.md`). Path prefixes: `C:` = `apps/xorder-cloud/apps/api/`, `P:` = `apps/xorder-pos/`, `W:` = `apps/xorder-cloud/apps/web/`, `K:` = `apps/xorder-cloud/packages/`, `A:` = `apps/xorder-cloud/apps/`.

## Date and environment
No feature-targeted run has been recorded for this feature. Whole-project runs from 2026-10-20 are cited below; they are not a substitute for a targeted `/feature-testing tenant-roles` run.

## Commands executed
None for this feature specifically.

## Results (passed / failed / blocked / not run)
| Evidence | Result | Scope |
| --- | --- | --- |
| `docs/testing/reports/2026-10-20-project-test-report.md` | cloud suite 1024 passed (4966 assertions); POS 2670 passed, 69 skipped (no database) | whole project; per-test results for this feature were not extracted |
| `docs/testing/reports/2026-10-20-project-test-report-pg.md` | POS with local PostgreSQL 3739 passed, 1 skipped | whole POS suite |
Feature-level status: **not run** (targeted).

## Evidence and logs (redacted)
See the two reports above.

## Known gaps and release risks
See the gaps column of the tests table in `FEATURE.md` and `TEST_PLAN.md`.

## 2026-12-28 — quick role presets (targeted run)
Local macOS checkout, working tree on `456542f0` with unrelated uncommitted work from other sessions present.

| Command (from `apps/xorder-cloud`) | Result |
| --- | --- |
| `pnpm exec vitest run apps/web/src/lib/rolePresets.test.js` | 31 passed (approved sets, server enum match, QR-2 to QR-4 logic, both languages) |
| `pnpm test` | 21 files, 182 passed |
| `pnpm --filter @xorder/web build` | built |
| `php artisan test --filter 'TenantRbacTest\|CapabilityVerbsTest'` (in `apps/api`) | 47 of 49 passed: 2 errors, no `APP_KEY` in the local environment; 49 passed with a throwaway key |

Manual, dev server on port 5180, signed in as an owner: all six presets, name filling, a typed name kept, ticks editable afterwards, none on the edit page (QR-1), Arabic RTL and English, desktop; phone width in English.
Not verified: saving a role from a preset (it would have written to the local database), a delegated manager in the browser (unit-tested only), keyboard use, and dark theme (`.app-dark` is configured in `W:src/main.js` but nothing in the dashboard switches it on).

### 2026-12-28 — local deploy on port 8080
Only the dashboard bundle in the `xorder-doppler` web container was replaced, built from `456542f0` plus the quick role files; the app container, database schema, guest menu and landing page were not rebuilt. Previous image kept as `xorder-web:before-quick-roles`.
Signed in as the owner in Chrome (Arabic): each of the six presets was chosen, saved through the page under a `ZZ-TEST` name and read back from the local PostgreSQL. All six stored exactly the approved permissions, `is_system = false`, in the right restaurant; the typed name was kept. The edit page of a saved role shows no quick roles. This closes the "saving a role from a preset" gap above. Still not verified: a delegated manager in the browser, keyboard use, and signing in as a user who holds one of these roles.
