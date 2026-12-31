# XOrder — QA Findings & Implementation Backlog

**Reported by:** Amer · **Last updated:** 2026-12-26 (full test run) · 2026-12-13 (tracker review) · 2026-10-25 (status review) · **Scope:** POS, Back Office, Admin, licences, staff, menu, tables, localization
**Current status (2026-12-26):** 148 tracker rows (XORD-001 to XORD-143, with the 022-A to 022-F sub-items): **74 ticked, 74 open**. Most fixes since 2026-12-02 are **uncommitted** on branch `feat/floor-sections-timers` (448 paths in `git status`); nothing is pushed. Full test run of that working tree on 2026-12-26: every suite green, no regressions (section 8.3, "2026-12-26"; report `docs/testing/reports/2026-12-26-project-test-report.md`). Use the tracker table below; the history line that follows is kept for the record and its counts are out of date.
**Status history (2026-10-26):** 33 findings (XORD-033 added 2026-10-26, the open-day notice moves to the status bar); (XORD-032 added 2026-10-26, section actions on the Sections page); (XORD-031 added 2026-10-26, table seats optional); (XORD-030 added 2026-10-26, the cashier's top bar); (XORD-029 added 2026-10-26, POS PostgreSQL suite fails at HEAD); (XORD-024 to 026 added 2026-10-26, described in `docs/features/receipt-logo-and-layout/FEATURE.md`; XORD-027 and 028 added 2026-10-26, `docs/harness/investigations/vat-box-zero-still-charges-14-and-inclusive-option.md`). **6 verified** (003, 004, 010, 017, 019, 020) · **16 implemented, awaiting QA** (001, 002, 005, 006, 007, 009, 016, 018, 021, 024, 025, 026, 027, 031, 032, 033) · **1 plan written** (011) · **2 investigated** (014, 022) · **6 not started** (008, 012, 013, 015, 023, 028). Nothing is committed or pushed. Evidence: section 8. **2026-12-13:** the counts and "nothing committed" above are out of date; the tracker table below is current (XORD-001 to XORD-097, checked against git that day).
**Source of truth:** this file (`docs/qa/`); copies in Downloads are superseded. It records user-observed problems and requested changes, and from section 8 what engineering has done about each.
**Tick rule:** `[x]` = implemented **and** verified by an automated check that was actually run; the tick says which. Never tick because code changed. A master line is ticked only when every criterion under it is ticked or explicitly caveated. Implemented-but-unticked items are explained in section 8.

**Contents:** 1 Instructions · 2 Findings (001–029) · 3 Shared requirements · 4 Verification matrix · 5 Open questions · 6 Output format · 7 New findings · 8 Status review

## 1. Instructions for Claude

1. Read this entire document, then inspect the actual XOrder repository and its existing architecture, project instructions, tests and coding conventions.
2. Locate the correct implementation across the Flutter POS/desktop client, Vue Admin/Back Office, Laravel APIs and PostgreSQL persistence **as applicable**. Do not assume every finding touches every stack layer.
3. For each item, first reproduce or verify the current behavior and document the relevant files. Distinguish a missing feature from a regression.
4. Propose a short implementation plan with dependencies, migration impact, affected permissions, feature/plan eligibility and tests. Resolve the **Open questions** below before making product decisions that alter behavior.
5. Reuse existing components, validation, localization, authorization and domain services. Avoid duplicate implementations across screens; preserve backwards compatibility and offline behavior.
6. Implement in small, reviewable changes, ideally one ticket per change or a coherent dependency group. Do not silently alter unrelated UI or schema.
7. Include unit, widget/component, API authorization and integration/regression tests where meaningful. Run relevant formatting, static analysis, tests and builds; report any checks that were unavailable.
8. Report per-ticket completion status with modified files, behavior, tests, migration notes, screenshots where useful, and outstanding questions. Do not claim a ticket resolved without verification.

### Findings tracker

Priorities are **proposed triage priorities**, subject to product confirmation (P1 = high/security or broken flow; P2 = standard feature; P3 = small polish). "Bug" = observed failure; "Enhancement" = requested change; "Localization" = text correction. **Done** is the master checkbox (see the tick rule above).

| Done | ID | Title | Classification | Pri | Module | Status (2026-12-13) |
|---|---|---|---|---|---|---|
| [ ] | XORD-001 | Select/create a customer during a POS order | Enhancement | P2 | POS / Orders | Cloud and POS halves in `main` (merged 2026-11-08); end-to-end run against a local cloud not done |
| [ ] | XORD-002 | Configurable, plan-eligible POS order types; at least one required | Enhancement | P2 | POS Home / Plans | Partial, in `main`: per branch; no POS Home buttons, no order-time check; drive-thru and licence policy wait on owner |
| [x] | XORD-003 | Arabic text: غير متصل → لوكال (Local licence label) | Localization | P3 | Admin / POS Licences | **Verified** |
| [x] | XORD-004 | Normalize Arabic numerals in phone/price inputs | Enhancement | P2 | Shared Forms | **Verified** (caveats in section 8) |
| [ ] | XORD-005 | Show translatable fields only for enabled content languages | Enhancement | P2 | Shared Forms / Settings | In `main`; only the form-refresh criterion open (no test) |
| [ ] | XORD-006 | Bulk-create tables | Enhancement | P2 | Table Management | In `main`; every criterion ticked; master box waits on a look at the cloud generator UI |
| [ ] | XORD-007 | Bulk-create menu categories | Enhancement | P2 | Menu Management | Cloud in `main`, dialog untested; POS Back Office not built |
| [ ] | XORD-008 | Permission-controlled Back Office top-menu entry | Security / Enhancement | P1 | POS Navigation / RBAC | Not started; owner decision: a second PIN on top of the Admin Mode password? |
| [ ] | XORD-009 | Edit/update an existing licence | Enhancement | P2 | Licence Management | In `main` (through renewal); form never opened in a browser |
| [x] | XORD-010 | Staff Management gesture throws Flutter TypeError | Confirmed runtime bug | P1 | Flutter Staff Management | **Verified** |
| [ ] | XORD-011 | Business owners create their own roles | Enhancement / Security | P1 | Staff / RBAC | Plan written; six owner questions open |
| [ ] | XORD-012 | Deleted menu items remain visible (make deletion permanent) | Observed functional bug | P1 | Menu / POS / Sync | Not started; cloud models still soft-delete |
| [ ] | XORD-013 | Physically delete a category and its exclusive products | Business rule / Data integrity | P1 | Menu / Databases | Partly 2026-12-14: each product deletion now audited (`CategoryDeleteTest`, 5 passed); still a soft delete (physical delete is XORD-012, awaiting approval); a cloud item has one category, so "unlink shared products" has nothing to act on |
| [ ] | XORD-014 | Verify and enforce the product–category relationship in both databases | Data integrity investigation | P1 | Databases / Sync | Investigated, guards in `main`; composite foreign key `(category_id, restaurant_id)` needs approval |
| [ ] | XORD-015 | Link payment methods to financial accounts | Financial integrity / Enhancement | P1 | Finance / Payments | Stage 1 and account-kind amendment in `main`; stage 2 and cashier override wait on owner |
| [ ] | XORD-016 | Local licence page shows which devices used the key | Enhancement | P2 | Licence Management | In `main`; not seen in a running app |
| [x] | XORD-017 | Refuse a new device once a local licence's seats are all in use | Security / Enhancement | P1 | Licence Management / Activation | **Verified** (caveats in section 8) |
| [ ] | XORD-018 | Licence page "Client" card values misaligned in Arabic | UI bug | P3 | Licence Management | One CSS rule; not seen on screen; commit not identified (UNVERIFIED) |
| [x] | XORD-019 | POS Orders screen misaligned in Arabic | UI bug | P2 | POS Back Office / Orders | **Verified** |
| [x] | XORD-020 | POS Orders search box is a thin strip beside the filter chips | UI bug | P3 | POS Back Office / Orders | **Verified** |
| [ ] | XORD-021 | Business logo: offline management, cloud storage, sync, POS display | Enhancement | P2 | Branding / Back Office / Sync | In `main`; not seen on screen, real-cloud end-to-end not run |
| [ ] | XORD-022 | Back Office navigation restructuring and UX (epic, A–F) | Epic / UI-UX, Security | P1 | POS Back Office / Navigation / RBAC | Stages 1–3 in `main` (`1965c537`); nine owner decisions open; E and part of F not started |
| [ ] | 022-A | Remove duplicate navigation entries | UI-UX | High | | In `main`; the Sales/order-history duplicate waits on owner |
| [ ] | 022-B | Reorganize the menu hierarchy | UI-UX | High | | In `main`; menu map and diff wait on owner review |
| [ ] | 022-C | Consistent labels and terminology (Arabic and English) | Localization | Medium | | In `main`; Arabic wording needs the owner's read |
| [ ] | 022-D | Separate Settings from user-account actions | UI-UX | High | | In `main`; toggles kept by decision; keyboard untested (XORD-040 would change it, unmerged) |
| [ ] | 022-E | Consistent dropdown design and keyboard behaviour | UI-UX | Medium | | POS dropdowns covered by XORD-041; the rest not started |
| [ ] | 022-F | Permission-based navigation visibility | Security | High | | Mostly built; 21 panes ungated, gating needs approval |
| [ ] | XORD-023 | Keep the dashboard interface language separate from the content language | Bug / design | P2 | Cloud dashboard / Settings | Fixed per browser 2026-12-14 (`dashboardLocale.test.js`, 8 passed); saving it on the user account needs a column and API change (owner) |
| [ ] | XORD-024 | Print the business logo on the receipt (header, switchable; XOrder only in the footer) | Enhancement | P2 | POS Receipt / Printing | In `main`; not seen on a real printer; queued-receipt criterion has no test |
| [ ] | XORD-025 | Receipt amounts do not line up on the decimal in Arabic; currency label under the total is centred | UI bug | P3 | POS Receipt | In `main`; not seen on paper |
| [ ] | XORD-026 | Receipt shows the currency only on the total; show it beside every amount | Bug / Enhancement | P2 | POS Receipt | In `main`; every criterion ticked; master box waits on a look at real-font width |
| [ ] | XORD-027 | VAT set to 0 in Management › Taxes still charged and printed at 14% | Confirmed bug (money) | P1 | POS Back Office / Tax | In `main`; not seen on a running till; repairing tills that already disagree waits on owner |
| [ ] | XORD-028 | "Prices include tax" switch (tax-inclusive pricing) on the till and for cloud tills | Enhancement | P2 | POS Back Office / Tax / Cloud bundle | Not started; needs `/develop-feature` first (no `tax_mode` anywhere) |
| [x] | XORD-029 | The POS PostgreSQL test suite (`scripts/check.sh`) fails at the committed revision on a fresh database | Test infrastructure (pre-existing) | P2 | POS tests | **Fixed 2026-11-07** (`effdffb0`, in `main`); master ticked 2026-12-26: `scripts/check.sh` on a fresh throwaway database (`xorder_pos_test_d0cb9620`, created and dropped by the run) ended "All checks passed." (PostgreSQL phase 1,188 passed, 1 skipped, 0 failed) |
| [ ] | XORD-030 | The window's top bar (Settings and the user-name menu) shows for a cashier | UI / permissions | P2 | POS shell | In `main`; not seen in a running app |
| [ ] | XORD-033 | The "business day is still open" notice belongs in the bottom status bar, not a banner on the start screen | UI | P3 | POS shell / Start | In `main`; not seen in a running app |
| [ ] | XORD-032 | Each section on the Sections/Menu page has three actions: an on/off switch, Edit, Delete | UI / Enhancement | P2 | POS Back Office / Menu | In `main`; not seen in a running app |
| [ ] | XORD-031 | A table's Seats box must not be required (Add several tables, and the single-table form); editing an existing table failed | Enhancement + bug found | P2 | POS Back Office / Floor / local DB | In `main`; migration 61 not applied to any real database; not seen in a running app |
| [x] | XORD-034 | Refund button shown to a cashier who cannot refund alone | UI / permissions | P2 | POS Orders / Sales | Owner rule pinned 2026-12-14 (supervisor asked on Issue inside the sheet); `refund_sheet_test` group, `order_history_test`, `back_office_sales_test` passed |
| [ ] | XORD-035 | One name box on every POS form, in the till's language | Enhancement | P2 | POS menu / settings forms | In `main` (`c67c754`); wizard call and screen not checked |
| [ ] | XORD-036 | Order number shared by every till, restarting each trading day (invoice number unchanged) | Enhancement | P2 | POS Orders / Receipt / History | **Rebuilt 2026-12-14 as migration 69** on this branch, uncommitted, with a SQLite mirror for cloud tills. Full `scripts/check.sh` green on 2026-12-14 (PostgreSQL 16 and SQLite phases, analyze gate run with `--no-fatal-infos`); not seen on a till or paper |
| [ ] | XORD-037 | Physical keyboard digits do not enter the PIN after a key is tapped (lock screen, sign-in and shift dialogs) | POS bug | P1 | POS Lock / Shift | Brought into this branch 2026-12-13 from `edc37fda` (three-way merge, uncommitted); `sign_in_test` and `sign_in_only_test` pass; not tried on a real keyboard |
| [ ] | XORD-038 | Identical items from later rounds print as separate receipt lines | POS bug | P2 | POS Receipt | Brought into this branch 2026-12-13 from `934ea8d1` (three-way merge, uncommitted); `receipt_merge_test` and `receipt_document_test` pass; paper not seen |
| [x] | XORD-039 | `excel_export_test` "Sales the owner's file holds every page…" fails when the date changes (file name `sales-<today>-<yesterday>.xlsx`) | Test (date-dependent), pre-existing | P3 | POS tests / Excel export | Fixed 2026-12-15, uncommitted (test pins the day; also fixed a product bug it exposed: `HistoryRange.window` day arithmetic gave an empty "Today" on Cairo's 25-hour DST day); re-run by coordinator: offline `excel_export_test` + `settings_bar_test` + `schema_gate_door_test` 34 passed, shared `history_range_window_test` passed |
| [ ] | XORD-040 | Dark-mode shortcut removed from the POS Settings menu (theme stays in Settings › Appearance) | UI / UX | P3 | POS Navigation | Brought into this branch 2026-12-13 from `963ba050` (applied cleanly, uncommitted); offline `settings_bar_test` 27 passed; menu not seen on screen |
| [ ] | XORD-041 | Dropdowns consistent: form dropdowns match text fields, one filter dropdown (POS; web `<select>` not started) | UI / UX | P2 | POS Back Office / History | Done 2026-12-14 (`select.input` 44 px in `packages/ui/src/theme.css`); no automated check; not seen on screen |
| [ ] | XORD-042 | Back Office offers Delete for a revoked POS device that has sales history; the refusal is titled "Something went wrong" | UI / UX | P3 | Back Office › Settings › POS devices (and Super Admin tenant page) | In `main`; pages and PostgreSQL not checked; index on `orders.pos_terminal_id` waits on owner |
| [x] | XORD-043 | Terminal delete can remove a shift's cash movements when the shift had no float, close or count | Bug (money record), found in review | P2 | Cloud POS terminals / shifts | Fixed 2026-12-14, uncommitted; 2 new `PosProvisioningTest` cases passed |
| [x] | XORD-044 | A second till silently overwrites a table's open check | Bug (order integrity) | P1 | POS / cloud table checks | Fixed and verified; in `main` (`749874b6`) |
| [x] | XORD-045 | A till can take payment from an outdated copy of a table's check | Bug (money) | P1 | POS / cloud table checks | Fixed and verified; in `main` (`749874b6`) |
| [x] | XORD-046 | Two tills can overwrite the same held (no-table) ticket | Bug (order integrity) | P2 | POS held tickets | Fixed and verified; in `main` (`749874b6`) |
| [x] | XORD-047 | The diner menu's line prices are trusted from the phone | Bug (security, money) | P1 | Cloud diner orders | Fixed and verified; in `main`, may already be deployed (production not checked) |
| [ ] | XORD-048 | Order details do not show the table | Enhancement | P3 | Cloud dashboard / Orders | 2 of 3 ticked; in `main` (`c2191fb`); UI only seen against a stubbed API |
| [x] | XORD-049 | Table orders have no Complete action on the Orders page, and no hint why | UX | P3 | Cloud dashboard / Orders | Fixed 2026-12-14, uncommitted (hint on running table orders); `orderActions.test.js` (5) passed (helper level); not seen in a browser |
| [ ] | XORD-050 | Dining areas are reachable only through Settings | UX | P3 | Cloud dashboard | Link added 2026-12-14 (`TablesView.vue`); no automated check; not seen |
| [x] | XORD-051 | Diner menu category pill out of sync after scrolling back up | UI bug | P3 | Diner menu | Fixed 2026-12-14 with XORD-095, uncommitted; `scrollSpy.test.js` (7) passed (helper level) |
| [ ] | XORD-052 | "؟T3": RTL punctuation in the table-service sheet | UI / RTL | P3 | Diner menu | Not started; needs a person to look |
| [x] | XORD-053 | The diner's Send order button looks disabled while it is enabled | UI | P3 | Diner menu / checkout | Fixed 2026-12-14, uncommitted; `sendButton.test.js` (4) passed (helper level); CSS not seen |
| [x] | XORD-054 | Setup blames table rights when the admin cannot create the till's database user | Bug (message) | P3 | POS setup | Fixed 2026-12-14, uncommitted (`ensureTillRole` raises `TillRoleRefused`); `local_bootstrap_test` CREATEROLE case passed in the worker's `scripts/check.sh` (PostgreSQL) |
| [x] | XORD-055 | A cashier added in the dashboard cannot sign in on a till until the next sync (up to 4 hours) | Design gap | P3 | POS cloud sync | Fixed 2026-12-14, uncommitted (unknown username runs a staff sync, at most once a minute per till); `sign_in_staff_refresh_test` (10) passed |
| [ ] | XORD-056 | The setup shortcut did not open the wizard on the welcome screen | Bug | P3 | POS setup | Not started; needs a person to press the keys |
| [ ] | XORD-057 | A branch with no code gets an invented one on the till | Bug | P3 | POS cloud sync | Owner decision: owners cannot set a branch code; format, uniqueness, mid-year change, refuse or warn |
| [x] | XORD-058 | A cloud till prints its own invoice number, not the one the cloud gives the sale | Bug (invoice integrity) | P2 | POS cloud receipt | Fixed and verified; in `main` |
| [x] | XORD-059 | "Try again" after a failed database open leaves the sale screen broken | Bug | P3 | POS start-up | Fixed 2026-12-14, uncommitted (`forgetTillDatabaseReads` on Try again); `start_database_unavailable_test` passed |
| [ ] | XORD-061 | Adding a menu item fails silently when the plan's item limit is reached | Bug (UX), live support case | P2 | Cloud dashboard / menu / plans | Silent failure fixed 2026-12-14 (`ItemForm.vue` shows the server message); owner decision: do items under inactive or deleted categories count against the plan? |
| [ ] | XORD-062 | Cloud till: an offline round replays onto a new visit after the table was paid or voided | Bug (order integrity) | P1 | POS cloud tables (POS-BE-034) | Owner decided 2026-11-29; free-table part built in the uncommitted tree; closed-visit refusal open |
| [x] | XORD-063 | Cloud till: one refused op, or more than 50 queued ops, drops a table's whole offline queue | Bug (order integrity) | P1 | POS cloud tables (POS-BE-034) | Fixed, uncommitted (50-op batching and op-by-op retry after a refusal, proven by mutation; new test "XORD-063: 60 queued ops with one refused…"); coordinator re-run 2026-12-15: `POS_TEST_ENGINE=sqlite platform_parked_store_test` 54 passed. Left: the cashier is told the table, not which items were refused |
| [x] | XORD-064 | Force reset reachable without a PIN | Bug (security) | P1 | POS reset | Fixed and verified 2026-12-02; **uncommitted** |
| [x] | XORD-065 | Voiding one sent line voids every same-item line from other rounds | Bug (money) | P1 | POS ticket engine | Fixed 2026-12-15, **uncommitted**: each ticket line has its own id (`scripts/check.sh` all green); single-line void on cloud tables is XORD-143 |
| [ ] | XORD-066 | Cloud drain closes a shift on the platform before that shift's remaining orders are sent | Bug (money record) | P1 | POS cloud drain | Fixed on the till 2026-12-02, **uncommitted**; box unticked: platform totals not checked |
| [x] | XORD-067 | Editing a line note drops free-option allowance and combo, and is allowed on sent lines | Bug (money) | P1 | POS ticket engine | Fixed, **uncommitted**: 2026-12-02 (allowance, combo, sent lines) and 2026-12-15 with XORD-065 (one draft of two) |
| [x] | XORD-068 | Waiter link: the PIN lockout is cleared by any successful sign-in | Bug (security) | P1 | POS waiter link | Fixed and verified 2026-12-02; **uncommitted** |
| [x] | XORD-069 | Cloud till: a lost reply makes later edits to a queued line vanish or come back | Bug | P2 | POS cloud tables (POS-BE-034) | Fixed, uncommitted: main fix from 2026-11-29 (review M1, `docs/testing/reports/2026-11-29-plan22-prerelease-fixes.md`) plus two gaps closed 2026-12-15 (a replay whose answer is lost marks its ops sent; throwing a ticket away after a lost answer takes its drafts back off the platform); tests "XORD-069: …"; re-run by coordinator 2026-12-15: `POS_TEST_ENGINE=sqlite flutter test test/data/platform_parked_store_test.dart` 49 passed |
| [x] | XORD-070 | Cloud till: a 401/403 replay blocks every other table's offline queue | Bug | P2 | POS cloud tables (POS-BE-034) | Fixed, uncommitted, 2026-11-29 (review M2); test "XORD-070: one table refused 403 on replay does not stop the others, and is named" added 2026-12-15 and mutation-checked; re-run by coordinator 2026-12-15: `POS_TEST_ENGINE=sqlite flutter test test/data/platform_parked_store_test.dart` 49 passed |
| [x] | XORD-071 | Cloud till: after an offline restart, a table void succeeds locally only | Bug | P2 | POS cloud tables (POS-BE-034) | Fixed, uncommitted, 2026-11-29 (review M3); two tests added 2026-12-15 (older-build queue never voided here alone offline; restarted offline the floor keeps the platform's rounds), mutation-checked; re-run by coordinator 2026-12-15: `POS_TEST_ENGINE=sqlite flutter test test/data/platform_parked_store_test.dart` 49 passed |
| [x] | XORD-072 | Cloud waiter sign-in: lockout cleared by any sign-in; missing `pos.operate` told apart | Bug (security) | P1 | Cloud waiter sign-in | Fixed 2026-12-14, uncommitted; `WaiterSignInLockoutTest` (11) passed; contract docs to update |
| [x] | XORD-073 | A table settles short after a diner's QR round | Bug (money) | P1 | Cloud table checks | Fixed and verified; committed on this branch (`a066a7ff`), not in `main` |
| [x] | XORD-074 | A table seated over 4 hours reads as free and its unpaid order is completed | Bug (money, order state) | P1 | Cloud table visits | Fixed and verified; committed on this branch (`a066a7ff`), not in `main` |
| [x] | XORD-075 | A till on a different build than the branch database fails with a raw SQL error | Bug (upgrade safety) | P1 | POS offline / migrations | Fixed 2026-12-15, uncommitted, offline tills (schema-version gate `/schema`, no sale until build and database match; Admin Mode door exempt; migrations `SET LOCAL lock_timeout = '5s'`); `schema_gate_test`, `schema_versions_reader_test`, `migration_lock_timeout_test`, `schema_gate_door_test` in; coordinator `scripts/check.sh` 2026-12-15: shared unit +2895, shared PostgreSQL +1187, offline +868 / +6; cloud stages re-run after tagging the two drain suites `integration`: unit +210, PostgreSQL serial +180, SQLite `test/data` +326, no-database +247 — all passed |
| [ ] | XORD-076 | Per-item size prices: a sale from a till that predates the feature is refused or underpaid | Release-order risk (money) | P1 | Cloud pricing / POS bundle | Fixed on the platform 2026-12-15, uncommitted: `POST /api/pos/orders` accepts an older till's line when its price equals the server's own library-price figure for the same options (marked `price_source: "library_price"`); `OldTillLibrarySizePriceTest` 8 passed (coordinator re-run 16 with 086/128). Not ticked: the rule needs owner sign-off (an old till selling a size priced higher loses the difference); platform deploys before `261c5d80` merges |
| [x] | XORD-077 | Deleting a branch silently deletes its shifts, cash movements, refunds and invoice counter | Bug (money record) | P1 | Cloud branches | Fixed and verified 2026-12-02; **uncommitted** |
| [x] | XORD-078 | Reordering tables fails on PostgreSQL | Bug | P2 | POS back office / floor | Fixed and verified 2026-12-02; **uncommitted** |
| [x] | XORD-079 | Migration 67's table may have no grant after an in-place upgrade | Upgrade risk (UNVERIFIED) | P1 | POS offline | Reported case disproved by `upgrade_grants_test` (door upgrade and `pos_migrate --grant-to` both grant migration 67's table); a proven related hole fixed 2026-12-15, uncommitted (`upgrade()` re-grants when `tillMissesAGrant`); in; coordinator `scripts/check.sh` 2026-12-15: shared unit +2895, shared PostgreSQL +1187, offline +868 / +6; cloud stages re-run after tagging the two drain suites `integration`: unit +210, PostgreSQL serial +180, SQLite `test/data` +326, no-database +247 — all passed |
| [x] | XORD-080 | Table void and ops accept an inactive user's id | Bug (authorization) | P1 | Cloud table checks | Fixed and verified; committed on this branch (`a066a7ff`), not in `main` |
| [x] | XORD-081 | Table idempotency keys not bound to the table; settle pays only the first open order | Bug (order integrity) | P1 | Cloud table checks | Fixed and verified; committed on this branch (`a066a7ff`), not in `main`; further uncommitted edits |
| [x] | XORD-082 | Tills, waiters and diners behind one address share one rate-limit bucket | Bug (availability) | P2 | Cloud routes | Fixed 2026-12-14, uncommitted (named throttle buckets); `RateLimitBucketsTest` passed; still per IP |
| [x] | XORD-083 | A diner's QR total has no tax or service; the till's bill adds them | Product gap (money) | P2 | Cloud diner pricing / table checks | Fixed 2026-12-14, uncommitted (`orders/quote`, cart shows service and tax); `DinerTableQuoteTest` (5) passed; not seen in a browser |
| [x] | XORD-084 | A till sale left unpaid on a seated table becomes a second open order of the visit | Bug (order integrity) | P2 | Cloud table checks | Fixed and verified; committed on this branch (`a066a7ff`), not in `main` |
| [x] | XORD-085 | The pager QR test fails in CI: it does not pin the menu port | Bug (CI gate) | P1 | Cloud tests | Fixed and verified 2026-12-02; **uncommitted**, and the next push to `main` fails CI without it |
| [ ] | XORD-086 | Login tokens not bound to their issuer; local stacks hold the production signing keys | Bug (security) + config | P1 | Cloud auth / local stack | Code half fixed 2026-12-15, uncommitted: tokens carry and are checked for `iss`/`aud` = app URL; tokens without them accepted only while `JWT_ACCEPT_UNBOUND_TOKENS` (default true) — switch off 7 days after deploy; `JwtIssuerBindingTest` 5 passed (coordinator re-run). Not ticked: ops half is the owner's — local Doppler stack still uses the `prd` `JWT_SECRET` and `LICENCE_SIGNING_KEY` |
| [x] | XORD-087 | The owner's price edit is silently reverted by a category- or restaurant-wide size group | Bug (money) | P1 | Cloud dashboard / menu pricing | Fixed 2026-12-14, uncommitted (422 + form lock); `InheritedSizeGroupPriceTest` (9) passed; form not seen in a browser |
| [ ] | XORD-088 | The "needs confirmation" card counts orders already accepted | Bug (wrong figure) | P2 | Cloud dashboard | Label fixed 2026-12-14, uncommitted (card hint now "open, not completed"); no automated check; owner may prefer counting PENDING |
| [ ] | XORD-089 | Order reference not isolated in RTL on the diner's confirmation | UI / RTL | P3 | Diner menu | Changed 2026-12-14 (`<bdi>` around the order number); no automated check; not seen |
| [x] | XORD-090 | Checkout gives no message for an invalid phone number | UX bug | P2 | Diner menu / checkout | Fixed 2026-12-14, uncommitted; `apps/menu/src/lib/phone.test.js` (5) passed; not seen on a phone |
| [ ] | XORD-091 | Arabic audit log shows English categories, entries and dates | Localization | P3 | Super Admin / audit log | Category labels and dates fixed 2026-12-14 (`labels.test.js` passed); owner decision: entry descriptions are stored in English (translation key per event, or rebuild in the browser) |
| [ ] | XORD-092 | A system order is stored and audited as a WhatsApp order | Bug (order record) | P2 | Cloud orders | Not reproduced 2026-12-14; owner decision: what `source` means, and the diner wording in WhatsApp mode |
| [x] | XORD-093 | Order ages shown as raw minutes | UI | P3 | Cloud dashboard / Orders | Fixed 2026-12-14, uncommitted (`lib/duration.js`); `duration.test.js` (4) passed |
| [ ] | XORD-094 | Columns cut off at 1280 px in RTL (Orders actions, Items availability) | UI / RTL | P3 | Cloud dashboard | Changed 2026-12-14 (actions and availability cells may wrap); no automated check; not seen at 1280 px |
| [x] | XORD-095 | Menu category tabs highlight the wrong section | UI bug | P3 | Diner menu | Fixed 2026-12-14 with XORD-051, uncommitted; `scrollSpy.test.js` (7) passed (helper level) |
| [ ] | XORD-096 | Restaurant name truncated in the mobile menu header | UI | P3 | Diner menu | Changed 2026-12-14 (fixed name caps removed); no automated check; not seen on a phone |
| [ ] | XORD-097 | The public menu is requested twice when the page opens | Performance | P3 | Diner menu | Not reproduced from code (one fetch, `useMenu.js:115`); needs a network trace on a running stack |
| [ ] | XORD-098 | A cloud till that cannot apply the platform's bundle says nothing and shows "synced" | Bug | P1 | POS cloud sync | Fixed in the working tree 2026-12-14 (uncommitted); till half only, dashboard visibility not built |
| [ ] | XORD-099 | A cloud till's SQLite file recorded migration 68 without its column; every bundle then failed | Bug (dev data, cause UNVERIFIED) | P2 | POS cloud datastore | Cause not provable (migrations 67-69 never committed); suggestion: check actual columns on open |
| [x] | XORD-100 | "Revoke device" dialog labels both buttons إلغاء | Localization | P3 | Cloud dashboard / POS devices | Fixed 2026-12-14, uncommitted (ar `pos_terminals.revoke`); `labels.test.js` passed |
| [x] | XORD-101 | Licence seat refusal shown in English in the Arabic setup wizard | Localization | P3 | POS setup wizard | Fixed 2026-12-14, uncommitted (till sends `X-Locale`; bilingual seat-limit fallback); `cloud_api_locale_test` (6), `cloud_provisioning_owner_test` passed |
| [x] | XORD-102 | Card/wallet payment can exceed the bill; till gives cash change | Bug (money) | P1 | POS payment | Fixed 2026-12-14, uncommitted (till refuses non-cash above due; platform already refused); `tender_cap_test` (6), `payment_non_cash_cap_test` (3), `PosNonCashTenderCapTest` (8) passed |
| [x] | XORD-103 | Line or order % discount not re-priced when quantity drops; bill can reach 0 | Bug (money) | P1 | POS ticket | Fixed 2026-12-14, uncommitted (`TicketEngine._repriced`); `discount_repricing_test` (13) passed; limit re-check on growth open |
| [x] | XORD-104 | Cloud till sync pill never shows offline | Bug | P2 | POS status bar | Fixed 2026-12-14, uncommitted (`SyncOutcome.platformReached` drives the pill); `platform_reachable_test`, `cloud_sync_behind_test`, `cloud_orders_wiring_test` passed |
| [ ] | XORD-105 | A table cannot be paid while the platform is unreachable | Bug / gap | P2 | POS cloud tables | Not started |
| [ ] | XORD-106 | Crash between platform settle and local write leaves no till order | Bug (record) | P2 | POS cloud tables | Owner decision: durable settle intent before the platform call, or record locally first and queue the settle (overlaps XORD-105); payment/order-state change |
| [x] | XORD-107 | A fully comped (0.00) bill cannot be closed | Bug | P2 | POS payment | Built 2026-12-15, uncommitted, both sides and for tables (owner rule: 0.00 closes only as a "free bill" with supervisor PIN, reason, recipient — staff member for a staff meal, else customer name + phone; platform records PAID with `pos_meta.free_bill`, shift/sales reports show "Free bills"; table discounts now live on the platform so comped tables close too). Cloud: `PosFreeBillTest`, `PosTableDiscountTest`, full API suite 1524 passed (coordinator). Till: `free_bill_*`, `platform_table_discounts_test` in; coordinator `scripts/check.sh` 2026-12-15: shared unit +2895, shared PostgreSQL +1187, offline +868 / +6; cloud stages re-run after tagging the two drain suites `integration`: unit +210, PostgreSQL serial +180, SQLite `test/data` +326, no-database +247 — all passed |
| [ ] | XORD-108 | No kitchen ticket printing or station routing | Enhancement | P2 | POS printing | Not started |
| [x] | XORD-109 | Refund by amount on a cloud till never reaches the platform | Bug (money record) | P1 | POS cloud refunds | Fixed both halves 2026-12-14, uncommitted (platform `PosRefundByAmountTest`; till drain sends `lines: []` + `amount_minor`, holds and retries on an old platform: `cloud_refunds_test` by-amount group); not run against a real platform |
| [x] | XORD-110 | Held (refused) sales invisible on a cloud till | Gap | P2 | POS cloud sync | Fixed 2026-12-15, uncommitted (status-bar pill shows "N held"; tap opens `HeldSyncDialog` with reason, code, attempts, platform message; Retry needs `terminal.manage`, read-only on Start/Lock; `FREE_BILL_*` codes now named); coordinator re-run 2026-12-15: `held_codes_test` + `till_status_bar_test` 39 passed |
| [ ] | XORD-111 | Items removed before payment leave no trace and need no reason | Gap (loss control) | P2 | POS ticket | Not started |
| [x] | XORD-112 | Waiter handheld drops a second tap while an add is in flight | UX bug | P3 | POS waiter app | Fixed 2026-12-15, uncommitted (taps during an in-flight add are queued and sent as one request; a failure says how many items were not added); re-run by coordinator: waiter `flutter test` 25 passed |
| [x] | XORD-113 | Barcode scan filters but never adds the item; no quantity keypad | Enhancement | P3 | POS sale | Fixed 2026-12-15, uncommitted (Enter on an exact barcode adds the product; box clears and keeps focus); no quantity keypad; coordinator re-run 2026-12-15: `barcode_scan_test`, `floor_poll_test`, `home_flow_test` 33 passed |
| [x] | XORD-114 | Floor polled every 5 s app-wide, also on the lock screen | Performance | P3 | POS cloud tables | Fixed 2026-12-15, uncommitted (floor polled only while the floor or sale screen is open, or table edits are queued); coordinator re-run 2026-12-15: `floor_poll_test` passed (in a 33-test run) |
| [ ] | XORD-115 | Cash-up shortage needs no reason | Gap | P3 | POS shift | Not started |
| [x] | XORD-116 | Arabic reprint prints English item names | Localization | P3 | POS receipt | Fixed 2026-12-15, uncommitted (reprint and history show the item's Arabic name while its English still matches the sale); `order_history_test`, `reprint_test` in; coordinator `scripts/check.sh` 2026-12-15: shared unit +2895, shared PostgreSQL +1187, offline +868 / +6; cloud stages re-run after tagging the two drain suites `integration`: unit +210, PostgreSQL serial +180, SQLite `test/data` +326, no-database +247 — all passed |
| [x] | XORD-117 | PIN keypad mirrored in Arabic | UI / RTL | P3 | POS lock screen | Fixed 2026-12-15, uncommitted (PinPad grid forced LTR); re-run by coordinator: shared `pin_pad_test` passed (in a 42-test run) |
| [x] | XORD-118 | Failed first-run menu download reported as missing licence | Wrong message | P3 | POS setup wizard | Fixed 2026-12-15, uncommitted (with no licence known, the wizard reports the menu download's real cause with Try again); re-run by coordinator: `cloud_setup_collapsed_test` passed (in a 42-test run) |
| [x] | XORD-119 | WhatsApp-mode table-QR order never joins the table's bill | Bug (money) | P1 | Diner menu / cloud tables | Fixed 2026-12-14, uncommitted (owner option b); `WhatsappTableOrderTest` (12) passed; till must still learn `pending_orders` |
| [x] | XORD-120 | Till shift and cash movements without acting user skip permission check | Security | P1 | Cloud POS API | Already meets the 2026-12-14 decision (a sent user is checked; none sent stays allowed); pinned by `PosShiftActorTest` (5) |
| [x] | XORD-121 | Unchanged Super Admin restaurant save resets features to the plan, unaudited | Bug | P1 | Super Admin / restaurants | Fixed 2026-12-14, uncommitted; `RestaurantSaveKeepsFeaturesTest` (4) passed |
| [x] | XORD-122 | Menu build omits Icon CSS chunk; request-bill button not rendered | Bug (release blocker) | P1 | Diner menu | Fixed 2026-12-14, uncommitted; build reference check passed; button not seen in a browser |
| [ ] | XORD-123 | Owner cannot list past shifts or cash-ups | Gap | P2 | Cloud dashboard / shifts | Not started |
| [ ] | XORD-124 | Onboarding issues a cloud POS licence by default without saying so | Bug | P2 | Super Admin / onboarding | Partly fixed 2026-12-14, uncommitted (no mode pre-ticked; review names the licence); no automated check; owner decision: may a client be created with no licence? |
| [x] | XORD-125 | Reports count unpaid orders, mix bases, split one dish by language | Bug (reports) | P2 | Cloud dashboard / reports | Fixed 2026-12-14, uncommitted (completed orders only); 3 new `ReportTest` cases passed; money-base and naming gaps remain |
| [ ] | XORD-126 | Platform table settle requires exact amount; no tendered/change | Gap | P2 | Cloud POS API | Not started |
| [ ] | XORD-127 | Dashboard and till floor disagree on table occupancy | Bug | P3 | Cloud tables | Timer part fixed 2026-12-14 (`TableTest` case passed); owner decision: does a scan-only QR visit make a table occupied? |
| [x] | XORD-128 | Floor API sends no seated time; no cloud table timers | Gap | P3 | Cloud POS API / floor | Fixed 2026-12-15, uncommitted, both sides (platform `seated_at` on `GET /api/pos/floor`, `PosFloorSeatedAtTest` 3 passed; cloud till shows the seated timer from it); coordinator re-run 2026-12-15: `platform_parked_store_test` 54 passed |
| [x] | XORD-129 | Table QR fallback URL 404s when MENU_DOMAIN is unset | Bug (config) | P3 | Cloud tables / QR | Fixed 2026-12-14, uncommitted (`/r/{slug}/t/{token}` route); 2 `MenuShellTest` cases passed |
| [ ] | XORD-130 | Plan feature edits do not reach existing subscribers | Bug | P3 | Super Admin / plans | Owner decision: push plan edits to subscribers (and how to treat per-restaurant overrides), or keep it manual |
| [x] | XORD-131 | Platform-check modifiers stored English-only | Localization | P3 | Cloud waiter checks | Waiter check fixed 2026-12-14, uncommitted (additive `order_items.options_ar`); `WaiterWireTest` modifiers case passed; diner rounds, dashboard views and till sales still English only |
| [x] | XORD-132 | Waiter round audited as Customer | Bug (audit) | P3 | Cloud audit log | Fixed 2026-12-14, uncommitted; `WaiterWireTest::test_a_waiter_round_is_audited_as_the_waiter_not_the_customer` passed |
| [x] | XORD-133 | Cloud till cannot complete any refund: reason must be picked from an empty list | Bug | P1 | POS refund sheet | Fixed 2026-12-14, uncommitted (setup seeds without admin password; cloud file seeds on open); `cloud_setup_collapsed_test`, `cloud_datastore_test` passed; not re-run on the live till |
| [x] | XORD-134 | Shift close blind count is inverted: expected shown before the count, hidden after | Bug | P2 | POS shift close | Fixed 2026-12-14, uncommitted (every cashier counts blind; `cash.blind_close` now hides the answer afterwards; owner sign-off on that rule pending); `close_shift_blind_test` passed |
| [ ] | XORD-135 | No counter/takeaway entry: New sale returns to the table map | Enhancement | P3 | POS floor/sale | Fixed 2026-12-15, uncommitted ("Sell without a table" / F3 on the floor wherever the branch has an order type needing no table, even with a Home screen); `home_flow_test` passed (coordinator re-run). Not ticked: reverses the 2026-10-26 owner decision (floor drops header buttons where Home exists) — owner to confirm |
| [ ] | XORD-136 | No cash rounding: bills end in .01 | Enhancement | P3 | POS payment | Not started |
| [ ] | XORD-137 | Owner shown as "no role" in the till status bar | Bug | P3 | POS status bar | Investigated 2026-12-15: cloud tills drop the platform's `role_id` for every user (XORD-142), so everyone shows "no role"; needs an owner decision on how to store "is owner" (migration on `pos_users`, or an explicit bundle field as a new POS-BE item). Not fixed |
| [x] | XORD-138 | Disabled "No printer" receipt button has an invisible label | Bug (UI) | P3 | POS receipt dialog | Fixed 2026-12-15, uncommitted (receipt-dialog, preview Close and reprint Cancel buttons use the slip's ink; same defect on the last two); contrast tests in `reprint_test`/`receipt_print_test`; re-run by coordinator on SQLite engine: 153 passed |
| [ ] | XORD-139 | POS payment against another tenant's order answers 422, not 404 | Bug (contract) | P3 | Cloud POS API | Not started; a deployed till may rely on the code |
| [x] | XORD-140 | Super Admin "Revoke licence" confirm: Arabic action button reads إلغاء, same as Cancel | Bug (i18n) | P3 | Super Admin licences | Fixed 2026-12-14, uncommitted (ar `licence.revoke` → 'إلغاء الترخيص'); `packages/ui/src/i18n/labels.test.js` "revoke buttons do not read the same as Cancel" passed (`pnpm test` 96 passed) |
| [x] | XORD-141 | Cloud till's SQLite file is never migrated after an app update (only the setup wizard migrates), so an updated till fails wherever it reads something new (e.g. migration 70 free bills) | Bug (upgrade safety) | P1 | POS cloud datastore | Fixed 2026-12-15, uncommitted: `openCloudDatabase` runs pending migrations (with `sqliteUpgrades`) on every open of a set-up file, in one transaction before seeding; a failed migration rolls back and the till shows "can't open its database" instead of selling on an old schema. Re-run by coordinator: `POS_TEST_ENGINE=sqlite flutter test test/data/cloud_datastore_test.dart` 9 passed (incl. upgrade 69→latest, failing migration rolls back, no-business file untouched). Risk: a migration that always fails blocks the till until a fixed build |
| [ ] | XORD-142 | Cloud till drops the platform's `role_id` (`BootstrapStaff` doesn't parse it, `_seedStaff` doesn't write it, no `pos_roles` on cloud tills): every user shows "no role" | Bug | P3 | POS cloud bootstrap | Found 2026-12-15 by code reading (XORD-137 investigation); owner decision needed with XORD-137 |
| [ ] | XORD-143 | Cloud till: voiding one sent line on a platform table is not sent to the platform | Bug (money) | P1 (proposed) | POS cloud tables | Found 2026-12-15 by code reading (XORD-065 work); not reproduced |
| [ ] | XORD-144 | Cloud till adds inclusive VAT on top: the platform marks `mode: inclusive` on each tax rule, the till read only a payload-wide `tax_mode` the platform never sends | Bug (money) | P1 | POS cloud tax | Fixed 2026-12-27, **uncommitted**: `MoneyConfigCodec` reads the rule's own `mode`; `money_config_codec_test` (11 passed; 3 fail on the old code); seen on the real till: a 15.00 takeaway sale accepted 201 PAID, `totals_mismatch: false` |
| [x] | XORD-145 | Held-sync list shows only "422 VALIDATION_FAILED the request is invalid": the till drops the platform's `details.errors` | Bug | P2 | POS cloud sync | Fixed 2026-12-27, **uncommitted**: `CloudReply.reasons`/`refusal` kept in `last_error`; `outbox_drain_test` (33 passed; 40 on SQLite); seen on the real till's held list |
| [ ] | XORD-146 | A cloud sale charged above the platform's total (stale or misread tax settings) is held forever: the platform refuses payments above its total by design, and a refund or void of it waits behind the sale | Bug (money) | P1 (proposed) | POS cloud sync | Found 2026-12-27 (XORD-144's two held sales); no in-app way out today; owner decision needed |
| [ ] | XORD-147 | The cloud till taxes every service charge: `money_config_codec.dart:21-41` keeps only the first percent charge and drops `taxable`, and the single-rate path treats service as taxable (`ticket.dart:524-532`), while the platform taxes a charge only when `taxable` is on (`PosPricingEngine.php:318`). A charge saved untaxed would make the till charge more VAT than the platform and every such sale would be refused (as XORD-144). The dashboard form ticks taxable by default (`PosMoneyView.vue:217`), so it bites only on a charge someone unticked or one created without the field (DB default false) | Bug (money) | P2 (proposed) | POS cloud money config | Found 2026-12-27 by reading the source; not reproduced. Fix planned in `docs/features/service-charge-inclusive/TECHNICAL.md` stage 6 |
| [x] | XORD-148 | A table check settles with a sale id the platform already holds for another order: Table 10's settle sent `client_transaction_id` 42c2ef9c…, which is order 22, a completed 15.00 counter sale of mineral water from 02:54; the platform answered 422 "Already used for another order" twice and the till showed "check the connection" | Bug (money) | P1 (proposed) | POS cloud till, table settle | Found 2026-12-27 on the local stack (till log lines 372-378). **Root cause:** the live ticket got a new id only when the receipt's New sale or Print was pressed (`receipt_dialog.dart` `_finish`, behind three `mounted` checks in `payment_screen.dart`, `sale_screen.dart` and the receipt). The idle lock and Switch user close the receipt without them, so the paid takeaway ticket stayed live under its id; the next items were seated on Table 10 and settled with it. **Fixed 2026-12-27 (uncommitted):** the payment screen clears the ticket the moment the order is recorded (`TicketController.resetIfStill`); the receipt's New sale only clears a ticket that is still the paid one. **Ticked by** `packages/shared_module/test/features/payment_new_sale_id_test.dart` (3 tests; all 3 fail with the fix switched off), shared suite 2961 passed / 84 skipped. A table already holding a reused id (the local Table 10) is not repaired by this. |
| [x] | XORD-149 | A custom amount (مبلغ مخصص) on a platform table is refused: the till sends `product_id: -1`, the platform answers 422 `unknown_product`, so the till's bill (2,308.32) includes lines the platform's check does not, and the table cannot be paid | Bug | P1 (proposed) | POS cloud till, table ops (POS-BE-034) | Found 2026-12-27 on the local stack (till log lines 789-793; platform log `WaiterCheckService.php:272`). **Root cause:** the platform's table check could only hold menu items (`WaiterCheckService::opAdd`), and the till sent a custom amount with its made-up negative id; the till also dropped any table line with no product when reading a check back. **Fixed 2026-12-27 (uncommitted), owner chose "support them":** POS-BE-034 amendment — an `add` op may carry `custom: {name, unit_price_minor}` (till wire only, needs `pos.price_override`); the till sends custom lines that way and reads them back. **Ticked by** `apps/xorder-cloud/apps/api/tests/Feature/Pos/PosTableCustomLineTest.php` (7) and `apps/xorder-pos/apps/xorder_pos_cloud/test/data/platform_table_custom_line_test.dart` (5); platform suite 1655 passed, cloud-till suite 287 passed. Not yet tried on the running till. |
| [ ] | XORD-150 | A combo meal on a platform table goes out with its made-up negative product id, as custom amounts did (XORD-149), and is presumably refused `unknown_product` | Bug | P2 (proposed) | POS cloud till, table ops (POS-BE-034) | Found 2026-12-27 by reading `platform_parked_store.dart` while fixing XORD-149; not reproduced. Needs a contract decision like XORD-149's |
| [x] | XORD-151 | Cloud till prices a platform table with its built-in default tax settings (12% service + 14% VAT **on top**) instead of the platform's rule (14% VAT **included**), so the platform refuses the table's payment as `payment_total` | Bug (money) | P1 | POS cloud till, tables (POS-BE-034) | Seen 2026-12-27 on the local till: Table 10 showed EGP 1,742.83, the platform's check and settle 1,528.80; settle refused twice with `payment_total` (with a new sale id, so XORD-148 itself was unstuck). **Root cause:** a table's ticket carries the tax settings of the floor read that built it. The first read after sign-in can run before the platform's settings load, so tables got the device default; an unchanged floor (304) or an outage then served those same tickets (`PlatformParkedStore.refresh`, `_lastTables`), and `TicketController.adopt` took the resumed ticket as-is, so the payment screen used them too. The codec and the totals were right (a counter sale this morning reported VAT 1.84 inside 15.00). **Fixed 2026-12-27 (uncommitted):** `PlatformParkedStore._repriced` re-applies the current settings on the 304 and offline paths; `adopt` re-applies them to a resumed ticket. **Ticked by** `apps/xorder-pos/apps/xorder_pos_cloud/test/data/platform_table_tax_settings_test.dart` (2) and `apps/xorder-pos/packages/shared_module/test/features/adopt_tax_settings_test.dart` (1), each failing on the old code with Table 10's numbers (174283 for 152880); shared suite 2962 passed, cloud-till 292, cloud-till on SQLite 431. Not covered: the till still prices tables itself rather than taking the platform's `total_minor` |
| [x] | XORD-152 | A dine-in order settled at a table can never be refunded from the cloud till: the platform answers `422 lines.0: This line is not on that order.` while the till tells the cashier the money went back and holds the refund | Bug (money) | P1 | POS cloud till, refunds ↔ tables (POS-BE-034, §010) | Seen 2026-12-28 in the cashier simulation (shift 2, F18), local Docker: refund of 1 × mango juice from MAIN-2026-000016 (cloud order 33) refused; no `pos_refunds` row; till status "1 محجوزة". **Root cause (confirmed):** table-round lines are created by `WaiterCheckService::sendRound` (`WaiterCheckService.php:775-791`) without `client_line_id`, and the till's later §006 report, which carries its line ids, is returned as a replay before any line is read (`PosOrderService.php:56-66`); the till names refund lines only by `client_line_id` (`outbox_drain.dart:510-519`), so `PosRefundService.php:259-279` never finds them. Reproduced in a throwaway feature test (refund by `client_line_id` 422, by `order_item_id` 201). Takeaway and delivery refund normally. Fix options and tests: `docs/harness/investigations/dine-in-refund-422-line-not-on-order.md`. Related, separate: the till's refund amount adds VAT on top (F8 in `docs/testing/reports/2026-12-28-cashier-simulation.md`) ; **Fixed (uncommitted), 2026-12-28.** Proven by `PosTableChecksTest` (6 XORD-152 tests: keys stamped and refund 201, rounds in order, mismatch keys nothing, never replaced, slim relink, other tenant untouched) and `cloud_refunds_test.dart` (table sale relinked before its refund; failed relink waits a pass); full cloud suite 1792 passed, `scripts/check.sh` all checks passed |
| [x] | XORD-153 | Cloud till sends each refund line's bare price as its `amount_minor` while the tender is the whole refund (service and any added VAT included), so the platform refuses every such line refund: "Refund tenders must equal the refund lines" | Bug (money) | P1 | POS cloud till, refund upload (§010) | Found 2026-12-28 while planning XORD-152: live request line 6000, tender 7545 (`PosRefundService.php:120-131`). The till read `pos_refund_lines.line_total_minor` into `amount_minor` (`outbox_drain.dart` `_refundLinesFor`). Fix (uncommitted): `OutboxDrain.spreadRefundTotal` spreads the refund's own total over its lines by bare price, half-up, last line takes the rest; unchanged numbers where nothing is added, so refunds already accepted replay with the same payload ; **Fixed (uncommitted), 2026-12-28.** Proven by `outbox_drain_test.dart` group "XORD-153: refund line amounts add up to the refund" (dine-in 6000→6720, sum exact, free last line never negative, bare prices unchanged) and `cloud_refunds_test.dart` (line and tender both 5600); `scripts/check.sh` all checks passed |
| [x] | XORD-154 | Till refund maths adds VAT on top where prices already include it: 1 × 60.00 of a 425.60 dine-in bill offered 75.45 (right: 67.20); a 30.00 takeaway item 33.68 | Bug (money) | P1 | POS refunds (`RefundEngine`) | Cashier simulation 2026-12-28, F8 (shift 1 quote, shift 2 refund of MAIN-2026-000016). `refund_engine.dart` `_finish` built the total as `subtotal - discount + service + vat`, which double-counts VAT when it is inside the subtotal. Fix (uncommitted): the total is the refund's share of the order's own total (right in either tax mode); the parts stay pro-rata shares ; **Fixed (uncommitted), 2026-12-28.** Proven by `refund_engine_test.dart` group "prices that include VAT" (67.20 of 425.60; takeaway 30.00) with the 33 existing exclusive-VAT cases unchanged; `scripts/check.sh` all checks passed |
| [x] | XORD-155 | A guest order sent twice (answer lost, guest tries again) becomes two orders, or doubles the table's bill: the public order route has no idempotency key | Bug (orders) | P1 | Guest menu, public orders | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-01) ; **Fixed (uncommitted), 2026-12-29:** each basket carries one key until confirmed, a repeat is answered with the first order; `docs/features/diner-order-safe-send/`. Proven by `RepeatedDinerOrderTest` (8), `DinerTableQuoteTest::test_a_table_round_sent_twice_is_billed_once`, `WhatsappTableOrderTest::test_a_whatsapp_order_sent_twice_waits_once_and_lands_on_the_bill_once`. Migration written, run on test databases only; PostgreSQL not exercised |
| [x] | XORD-156 | The guest sees "received", the cart empties and the order is counted before the server answers; a refusal can be missed | Bug | P1 | Guest menu | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-02) ; **Fixed (uncommitted), 2026-12-29:** the dialog says sending, received, refused or not confirmed, and the basket empties only on confirmation; `docs/features/diner-order-safe-send/`. Proven by `useOrderSubmission.test.js`; the basket and dialog seen in the browser at 390 px |
| [x] | XORD-157 | A table payment retried with another tender after a lost answer: the platform keeps the first, the till records the second | Bug (money) | P1 | Table settle, cloud till | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-03) ; **Fixed in the till (uncommitted), 2026-12-29:** the sale is recorded with the payment the platform holds and the cashier is told; no server change; `docs/features/till-payment-not-lost/`. Proven by `platform_settling_orders_test.dart` (group "a payment whose first answer was lost", 7) and `PosTableChecksTest::test_a_settle_retried_with_another_tender_answers_the_payment_it_holds`. Not tried on a real till with the network cut |
| [x] | XORD-158 | Card approved, then the save fails: card and approval number vanish from the bill with no warning that the card may be charged | Decision needed (money) | P1 | Till payment screen | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-04) ; **Fixed in the till (uncommitted), 2026-12-29:** the payment stays on the bill with its approval number, "do not charge again", save again; `docs/features/till-payment-not-lost/`. Proven by `payment_not_saved_test.dart`. A restart before it saves still forgets it (XORD-106) |
| [x] | XORD-159 | Two employees on one order: a stale screen silently reverses the other's decision, and the Orders page never refreshes rows it already shows | Bug (orders) | P1 | Dashboard Orders | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-05) ; **Fixed on the server and the dashboard (uncommitted), 2026-12-29**, no migration; `docs/features/order-changed-elsewhere/`. Proven by `OrderChangedElsewhereTest` (7) and `ordersOldScreen.test.js` (10). Not looked at in a browser; the same-moment case not run on PostgreSQL |
| [x] | XORD-160 | Cloud till: "Change table" does not move an order already sent; the next refresh puts it back on the old table | Bug (orders) | P1 | Cloud till floor | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-9) ; **Fixed on the server and the cloud till (uncommitted), 2026-12-29:** a real move, POS-BE-040, no migration; `docs/features/table-move/`. Proven by `PosTableMoveTest` (12), `platform_table_move_test.dart` (17) and `change_table_test.dart` (3). Not run on PostgreSQL, a real till or a phone |
| [x] | XORD-161 | Handheld: a note, quantity, removal or guest count saved while another change is being sent is lost without a word (an allergy note can be lost) | Bug | P1 | Waiter app | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-1) ; **Fixed in the waiter app (uncommitted), 2026-12-29:** these changes wait their turn like added items, the table closes only when they are saved, and what could not be saved is named until the waiter presses OK. Proven by `waiter_flow_test.dart` (group "a change saved while another is on its way", 10, and "a note the till refuses is named", 1). Not tried on a real phone. |
| [ ] | XORD-162 | Pickup and delivery: a price raised after the menu loaded is charged without telling the guest | Bug (money) | P2 | Guest menu, public orders | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-07) |
| [ ] | XORD-163 | The server accepts a delivery with no phone or address, and order types that are switched off | Bug | P2 | Public orders | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-08) |
| [ ] | XORD-164 | A refund that arrives after the shift closed changes that shift's report but not its expected cash (next to XORD-066) | Bug (money) | P2 | POS shifts, refunds | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-09) |
| [ ] | XORD-165 | A line refund is limited by the order total, not by what was paid: cash can be refunded on an unpaid sale | Bug (money) | P2 | POS refunds | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-10) |
| [ ] | XORD-166 | A paid till sale can be cancelled through the dashboard API and keeps its money | Bug (money) | P2 | Dashboard orders API | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-11) |
| [ ] | XORD-167 | Finishing a table from the dashboard completes an unpaid bill and writes no activity line | Bug (money) | P2 | Dashboard tables | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-12) |
| [ ] | XORD-168 | Offline till: tables opened from a handheld have no timers or warnings | Bug | P2 | Till floor, waiter link | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-5) |
| [ ] | XORD-169 | Change table leaves the order in memory only until the next park, and changes the guest count | Bug | P2 | Till floor | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-8) |
| [ ] | XORD-170 | Cloud till: "quiet" counts from seating, not from the last order | Bug | P2 | Cloud till floor | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-10) |
| [ ] | XORD-171 | Cloud till floor does not show that a guest asked for the bill | Bug | P2 | Cloud till floor | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-11) |
| [ ] | XORD-172 | After a lost answer the handheld says "changed on another device"; a waiter who obeys adds the item twice | Bug | P2 | Waiter app | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-2) |
| [ ] | XORD-173 | A used payment key answers 200 on another order, which stays unpaid | Bug (money) | P3 | POS payments | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-13) |
| [ ] | XORD-174 | The same waste or adjustment entry sent twice is taken from stock twice | Bug | P3 | Stock adjustments | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/G.md` (G-14) |
| [ ] | XORD-175 | Signing out of the handheld waits for the till, with no sign of work | Bug | P3 | Waiter app | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-4) |
| [ ] | XORD-176 | Arabic waiters on the cloud see English section names (by reading only) | Bug | P3 | Waiter app, platform | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/F.md` (F-12) |
| [ ] | XORD-177 | Saving any landing section drops `pricing.billing` and each plan's `cta`, `price_monthly`, `price_yearly` (nothing reads them today) | Bug | P3 | Super Admin landing | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/D.md` (D) |
| [ ] | XORD-178 | Pickup and delivery orders from the menu carry no tax or service on the platform, while a table order does (40.00 against 45.60 with a 14% test tax); on purpose in `PublicOrderController::quote` | Decision needed (money) | P2 | Public orders | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/H.md` |
| [ ] | XORD-179 | The guest menu goes back to Arabic after a reload when English was chosen; the order tracking pages do remember | Enhancement | P3 | Guest menu | Task review 2026-12-29, `docs/testing/reports/2026-12-29-xorder-tasks/H.md` |
| [x] | XORD-180 | An open bill on the till does not follow a waiter's change; paying it drops the waiter's unsent items and charges short (340.00 against 460.00). With a sent item it is refused, but blamed on the connection | Bug (money) | P1 (proposed) | Till sale and payment, both apps; the Offline till also charges short for sent items and saves over them | Reproduced 2026-12-29; plan in `docs/features/till-open-bill-follows-table/TECHNICAL.md`; `docs/testing/reports/2026-12-29-waiter-apksim/REPORT.md` ; **Fixed in both tills (uncommitted), 2026-12-29.** Proven by `open_bill_test.dart`, `open_bill_follows_table_test.dart`, `floor_two_tills_test.dart` (PostgreSQL and SQLite) and `platform_stale_bill_test.dart`. Not tried on two real tills |
| [x] | XORD-181 | Paid extras on a sent platform line have no name on the till or the receipt, only a higher price | Bug | P2 (proposed) | Cloud till tables | Reproduced 2026-12-29, `docs/testing/reports/2026-12-29-waiter-apksim/REPORT.md` ; **Fixed on the cloud till (uncommitted), 2026-12-29:** till only, no server change. Proven by `platform_parked_store_test` "the extras of a sent line", `receipt_merge_test` and `floor_two_tills_test`; seen in apksim. Not printed on paper. `docs/features/till-open-bill-follows-table/TEST_REPORT.md` |
| [x] | XORD-182 | The cloud till does not build for Android (Android Gradle Plugin 9.1.0, Flutter needs 9.1.1) | Bug | P3 (proposed) | Till builds, both apps | Fixed 2026-12-29 (uncommitted): `flutter build apk --debug` passes in `xorder_pos_cloud` and `xorder_pos_offline`; both open in apksim; not tried on a real device, release build not tried. `docs/features/till-open-bill-follows-table/TEST_REPORT.md`, `docs/testing/reports/2026-12-29-waiter-apksim/REPORT.md` |
| [x] | XORD-183 | On a WhatsApp-only plan the sidebar orders badge leaves out accepted orders not yet completed, so it is lower than "New orders" on Home and Orders; the pulse ETag also leaves out `pending_orders` | Bug | P3 (proposed) | Cloud dashboard, `Dashboard\PulseController` | Badge seen in the browser 2026-12-29 (badge 2, cards 3); the ETag part is read from code, not reproduced ; **Fixed (uncommitted), 2026-12-29:** `new_orders` is counted for `whatsapp_ordering` plans, the ETag covers `pending_orders`, and accepting an order does not ring (`orderArrivals`). Proven by `WhatsappPendingOrderTest::test_the_pulse_keeps_counting_an_accepted_order_on_a_whatsapp_only_plan` and `orderFigures.test.js` |
| [x] | XORD-184 | Dashboard "Close table" closes whatever bill is on the table now, not the one on screen: from an old screen it can complete, unpaid, a bill just moved or opened there | Bug (money) | P2 (proposed) | Dashboard tables, server | Found in the XORD-160 review, 2026-12-29, by reading; related to XORD-167. `Dashboard\TableController` status change, `TableVisitService::finish`. Suggested: the dashboard sends the visit it shows, the server refuses another one ; **Fixed on the server (uncommitted), 2026-12-29**, no migration. Correction: no current dashboard screen has this button (it went with the Live board); the risk was an old tab or a direct call. Proven by `PosTableMoveTest` and `OrderTableAssociationTest`. Locks not run on PostgreSQL |
| [x] | XORD-185 | A sent table item loses the cost of its extras when its bill becomes a held bill: 15.00 with an extra comes back at the menu's 10.00 | Bug (money) | P2 (proposed) | Cloud till, held bills | Found in the XORD-181 review, 2026-12-29. Reproduced in the code that saves and reads a held bill (`parked_ticket_codec.dart`, decode takes the live product's price before the saved one). Older than XORD-181. **Cause confirmed 2026-12-29:** the top bar lets a sent table order leave its table, then the held copy is priced from the menu; the table also stays open. Report `docs/harness/investigations/XORD-185-held-bill-loses-extras-cost.md`, **fixed 2026-12-29 (uncommitted)**, `change_table_test` and `parked_ticket_codec_test`, `docs/features/held-bill-keeps-price/TEST_REPORT.md` |
| [ ] | XORD-186 | A size chosen on a diner QR order has no name on the till: right price, no "Large" | Bug | P3 (proposed) | Server, table checks | Found in the XORD-181 review, 2026-12-29, by reading. The size is stored in `variant`; `WaiterCheckService` sends only `options`. Needs an additive server change. QR options are also stored in the guest's language only |
| [x] | XORD-187 | A menu price change moves the price of food already sent on an open table, up or down (15.00 became 17.00 or 13.00) | Bug (money) | P2 (proposed) | Offline till, table bills | Found with XORD-185, 2026-12-29. Reproduced in `parked_ticket_codec.dart`. Shows when the bill is next read (restart, another till, bill changed). **Fixed 2026-12-29 (uncommitted)**, `parked_ticket_codec_test` and `floor_two_tills_test`, `docs/features/held-bill-keeps-price/TEST_REPORT.md` |
| [ ] | XORD-188 | The dashboard can cancel an online order a cashier already accepted on the till, with no warning: the screen never shows that it was accepted | Gap, needs an owner decision | P2 (proposed) | Dashboard Orders, server | Found in the XORD-159 review, 2026-12-29, by reading. `OnlineOrderInbox` stamps `accepted_at` and leaves the status NEW; `OrderResource` does not send it. Only branches that take online orders on the till |
| [ ] | XORD-189 | On PostgreSQL, paying or voiding a table while a round is being sent to it can make one of the two requests fail (deadlock) | Bug (order integrity) | P2 (proposed) | Server, table bills | Found in the XORD-160 and XORD-184 reviews, 2026-12-29, by reading, not reproduced. `PosTableCheckService` settle and void and `TableVisitService::activeForTable` lock the table `FOR UPDATE`; move and the dashboard close already use `FOR NO KEY UPDATE` |
| [ ] | XORD-190 | A restaurant without a till has no way to finish a table order: the Orders page has no button for it, the server refuses it there, and no screen closes a table. It stays New until someone scans that table again after the time limit | Gap, needs an owner decision | P2 (proposed) | Dashboard Orders and Tables | Found with XORD-184, 2026-12-29, by reading. `orderActions.js`, `OrderController::updateStatus`, `TableVisitService::expire`. Follows from removing the Live board (`live-board-to-pos`, D5) |
| [ ] | XORD-191 | Change table, Back, Home, Dine in, then a free table: the bill on screen takes the new table without being moved there | Bug | P3 (proposed) | Both tills | Found in the XORD-185 review, 2026-12-29, by reading. Cloud: saving is then refused; paying not traced. Offline: both tables may show the bill. `router.dart` `onTablePicked` calls `attachTable` with no move |
| [ ] | XORD-192 | A held, unsent size loses the item's own price when the item is deleted from the menu: it comes back at the shared size price | Bug (money) | P3 (proposed) | Both tills, held bills | Found in the XORD-185 review, 2026-12-29, by reading; older than that fix. `parked_ticket_codec.dart` could use the saved `size_price_minor` |
| [ ] | XORD-193 | Switching a saved table bill to takeaway can leave a copy on the table: unsent items on a cloud till, any items on the Offline till until it is paid | Bug | P3 (proposed) | Both tills | Found with XORD-185, 2026-12-29, by reading, not tried. The price is right; the table looks busy |
| [x] | XORD-194 | Refund by amount records no VAT where prices include it (100.00 of a 380.00 bill: 0.00, right: 12.28), and some amounts of a bill with service can never be refunded | Bug (money) | P1 (proposed) | POS refunds (`RefundEngine`), both tills | Same double count as XORD-154, left in `quoteForAmount`. **Fixed (uncommitted), 2026-12-29.** Proven by `refund_engine_test` group "prices that include VAT" (every amount of three bills) and `cloud_refunds_test` "is saved with its VAT..." on SQLite and PostgreSQL; all failed before the fix (seen on SQLite). Refunds already stored are not corrected. Report: `docs/harness/investigations/refund-by-amount-loses-inclusive-vat.md` |
| [ ] | XORD-195 | The e-receipt document does not match the authority's published rules: refunds name their sale in the wrong field, a refund by amount lists the whole bill, VAT-inclusive prices are sent as net, and service is in no line | Bug (tax filing) | P2 (proposed); before e-receipts are switched on | POS e-receipts | By reading, 2026-12-29. No effect today: filing is off in normal builds. Proposal in section 10 of the XORD-194 report; needs the owner and the accountant |
| [x] | XORD-196 | Saving a menu item gives its typed-in sizes and add-ons new ids, even with nothing changed: a till with the old menu, and a guest with the item in the cart, are then refused (422) | Bug (order integrity) | P1 (proposed) | Dashboard item form, `MenuItemController` | Found 2026-12-30. **Fixed (uncommitted), 2026-12-30.** Proven by `ItemSaveKeepsOptionIdsTest` (6), `DinerOrderPricingTest` "a cart opened before the item was saved", `itemFormOptionIds.test.js` (3). Sales already refused are not cured. Not checked on a running server. Report: `docs/harness/investigations/item-save-renumbers-sizes.md` |
| [x] | XORD-197 | Cloud till: an order saved on its table with nothing sent can be moved with "Change table", but is then refused at the new table when saved, sent or paid ("the table does not match this bill"), with one till and nobody else involved | Bug (orders) | P1 (proposed) | Cloud till, tables | Found by hand 2026-12-30. The till kept the old table's visit for the ticket. **Fixed (uncommitted), 2026-12-30**, till only. Proven by `platform_table_move_test` group "an order saved on its table, with nothing sent" (3 of its 4 tests fail without the fix), run in a scratch copy because the shared till does not compile in place. Not seen on a real till after the fix. Report: `docs/harness/investigations/till-send-refused-after-moving-unsent-saved-order.md` |
| [x] | XORD-198 | Till calls that accept or reject an online order, or mark a table request handled, checked only the till: no staff member, no permission, no open shift and no audit record | Security (orders) | P2 (proposed) | Cloud API, POS-BE-033 | Found by the security review of the new routes, 2026-12-30. **Fixed 2026-12-30** (`1d2e6705`), cloud only, no migration: the calls need a staff member with `pos.operate` and an open shift, and are audited. Proven by `PosIncomingTest` (25 passed), tests `test_each_action_needs_a_named_staff_member`, `test_staff_without_the_cashier_permission_are_refused_and_staff_with_it_may_act`, `test_a_till_with_no_open_shift_is_refused_before_anything_is_read`, `test_each_action_is_audited_once_with_the_staff_member_till_and_shift_and_a_repeat_adds_nothing`. No till calls these routes yet |
| [x] | XORD-199 | Diner QR orders are priced at a fixed 100 units per currency unit, so a restaurant with a 3-decimal currency (KWD, BHD, OMR, JOD) is under-billed tenfold at the till: a 1.500 item is stored as 150 and settled as 0.150 | Bug (money) | P2 (proposed; P1 if any restaurant uses such a currency, not checked) | Cloud API, diner ordering | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. Older code (`apps/xorder-cloud/apps/api/app/Http/Controllers/Public/PublicOrderController.php:512-513`, `apps/xorder-cloud/apps/api/app/Services/DinerOrderPricing.php:220-227`), repeated by the new quote (`apps/xorder-cloud/apps/api/app/Services/WaiterCheckService.php:965`); the till check reads the value as real minor units (`:1194`). **Reproduced 2026-12-30** with a throwaway test on `1d2e6705` (a 1.500 KWD tea from the table QR is 150 on the till's bill, the same tea rung up on the till is 1500; settle accepts 1650 for both and refuses 3000). **Fixed 2026-12-31**, cloud API only, two conversions, no migration. Proven by `DinerTableQuoteTest` (12 passed), tests `test_a_three_decimal_currency_is_stored_quoted_and_billed_in_its_own_minor_units`, `test_in_a_three_decimal_currency_the_diners_line_and_the_tills_line_cost_the_same_and_settle_takes_the_sum`, `test_in_a_three_decimal_currency_the_quote_is_what_the_tills_check_bills_with_tax_and_service`; all three fail without the fix. Owner: no live restaurant uses such a currency. Report: `docs/harness/investigations/XORD-199-diner-qr-orders-underbilled-in-3-decimal-currencies.md` |
| [x] | XORD-200 | `GET pos/floor` skips the tables plan check every other till table route has, and builds the bill of every table of the whole restaurant before keeping the till's branch, on a route tills poll | Security (plan gating) / Performance | P3 (proposed) | Cloud API, till tables | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. **Fixed 2026-12-31**, cloud API only, no migration. Proven by `PosTableChecksTest` (51 passed): `test_without_the_tables_feature_the_floor_is_empty_and_still_a_200` and `test_the_floor_does_no_work_for_the_tables_of_another_branch`, both failing without the fix. The floor answers an empty list, not 403 (owner decision), so installed tills keep refreshing. Own data only, no boundary break. `apps/xorder-cloud/apps/api/app/Services/PosTableCheckService.php:44-66` never calls `table()`; `apps/xorder-cloud/apps/api/app/Services/WaiterCheckService.php:61-108` |
| [x] | XORD-201 | Till call that marks a table round as checked needs no open shift; saving, paying, voiding and moving a table all do | Bug (consistency) | P3 (proposed) | Cloud API, till tables | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. **Fixed 2026-12-31**, cloud API only, no migration. Proven by `PosRoundCheckTest::test_with_no_open_shift_the_round_is_not_cleared`, failing without the fix. On a till the refusal shows the generic failure message: not looked at on a till. It only clears a review flag and records who. `apps/xorder-cloud/apps/api/app/Services/PosTableCheckService.php:74-80` |
| [ ] | XORD-202 | Till table calls answer a repeated request id as a repeat without comparing what was sent: a table move repeated with another target table, a payment repeated with other tenders. Two simultaneous repeats of a payment give one success and one "already settled" | Bug (idempotency) | P3 (proposed) | Cloud API, till tables | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. **Partly fixed 2026-12-31; box left open.** Re-read: settle with other tenders and ops/void repeats are deliberate and correct. Fixed: a repeated move naming a table the party is not at is 422 (proven by `PosTableMoveTest::test_a_repeated_move_naming_another_table_is_refused_and_changes_nothing`); two simultaneous identical settles answer a replay (NOT proven: needs overlapping requests, which SQLite cannot produce). `docs/harness/investigations/XORD-202-203-fix-plan.md`. Money is not doubled; ids are per restaurant. `apps/xorder-cloud/apps/api/app/Services/PosTableCheckService.php:194-205` (settle, not re-checked under the lock), `:466-470` (move); ops and void store no payload hash. `PosTableChecksTest:355` suggests the settle answer is intended: confirm |
| [x] | XORD-203 | A waiter handheld signed in at one branch can act on a table of another branch of the same restaurant (for example clear its review flag): the waiter routes check the restaurant only | Security (branch boundary) | P2 (proposed) | Cloud API, waiter handheld | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. **Fixed 2026-12-31:** a waiter phone can be tied to a branch on the dashboard; closing the branch signs it out. One additive migration. Proven by `WaiterPhoneBranchTest` (20 passed), e.g. `test_a_phone_with_a_branch_works_only_that_branchs_tables`, `test_deleting_the_branch_signs_the_waiter_out_until_another_is_chosen`, `test_forgetting_the_phone_is_not_a_way_out_of_a_closed_branch_either`. Not tried on a real phone. `docs/features/waiter-handheld-branch/`. |
| [ ] | XORD-204 | Dynamic QR codes have no cap, no paging and no rate limit: a staff member who may edit settings can create thousands, and every later list then loads them all with their scan days and draws one image each | Security (resource limit) | P3 (proposed) | Cloud API, dashboard QR | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. Limited to the shared API workers; no data crosses restaurants. `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/DynamicQrController.php:31-36, 43-49, 86-107`; the cap is an open question in `docs/features/dynamic-qr/FEATURE.md` |
| [ ] | XORD-205 | The till-orders export with no day or month streams the restaurant's whole history, customer phone numbers included, and its rate limit shares one counter per user with the orders export, staff password reset and till pairing code: ten exports lock that user out of the others for a minute | Security (resource limit) | P3 (proposed) | Cloud API, dashboard orders | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. Same as the existing orders export. `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/PosOrderController.php:39-87`, `apps/xorder-cloud/apps/api/app/Services/PosOrderListService.php:28-29` |
| [ ] | XORD-206 | The QR templates list draws one image per table, and the pager QR list one per till, with no rate limit | Security (resource limit) | P3 (proposed) | Cloud API, dashboard QR | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. Cost grows with the restaurant's own tables. `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/QrDesignController.php:86-104` |
| [ ] | XORD-207 | Tests missing for several new dashboard routes: another restaurant's data on the till-orders export and its waiter filters; a staff member without the permission on the pager QR list; a lapsed subscription and another restaurant's account on the payment-method accounts save; the feature switched off on QR templates and dynamic QR | Test gap | P3 (proposed) | Cloud API tests | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. The code was read and found correct; only the tests are missing. `apps/xorder-cloud/apps/api/tests/Feature/Pos/DashboardPosOrdersTest.php:286-311`, `apps/xorder-cloud/apps/api/tests/Feature/Pos/FinancialAccountsTest.php:733-736` |
| [ ] | XORD-208 | Documentation behind the code: payment-method accounts is marked "not built" though it is committed, two inventory rows say "uncommitted" or name the wrong controller, and guest paging per till and tax-change safety have no inventory row | Documentation | P3 (proposed) | docs | Found by the security review of the new routes, 2026-12-30, by reading at `c72320b5`; not reproduced by a test. Open. 2026-12-31: the payment-method accounts part is corrected (inventory row and `FEATURE.md`); the rest is open. `docs/FEATURE_INVENTORY.md:58, 64, 129, 132`, `docs/features/payment-method-multiple-accounts/FEATURE.md:3` |
| [ ] | XORD-209 | The audit record of a till accepting, rejecting or handling is written to a file after the database change: a crash or a failed write between the two loses it for good, and accept and handled keep no staff member in the database. The staff member and shift are also checked before, not inside, the row lock | Security (audit) | P3 (proposed) | Cloud API, POS-BE-033 | Found by the review of the XORD-198 fix, 2026-12-30, by reading at `1d2e6705`. Open. Fixing it needs columns for who accepted and who handled (a migration). `apps/xorder-cloud/apps/api/app/Services/OnlineOrderInbox.php`, `apps/xorder-cloud/apps/api/app/Services/AuditLogger.php` |
| [x] | XORD-210 | An order a till rejected and the dashboard then corrects to completed still shows as rejected to the diner and on the till feed: the correction clears who cancelled but not the rejection | Bug (orders) | P3 (proposed) | Cloud API, dashboard orders | Found by the review of the XORD-198 fix, 2026-12-30, by reading; older code. **Fixed 2026-12-31**, cloud API only, no migration. Proven by `PosIncomingTest::test_a_rejected_order_corrected_to_completed_is_no_longer_rejected_for_the_diner_or_the_tills`, failing without the fix. `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/OrderController.php:566-567` |
| [ ] | XORD-211 | A paired till can name any active cashier of its restaurant as the one acting, and can tell an unknown staff id (422) from one without the permission (403): the staff id is a claim, not a proof | Security (attribution) | P3 (proposed) | Cloud API, all till calls | Found by the review of the XORD-198 fix, 2026-12-30. Open. Same on sales, shifts and tables (`PosOrderService::resolveActor`), so it is the current design: owner to decide whether the cashier's PIN or a signed token should prove it. `apps/xorder-cloud/apps/api/app/Services/PosStaffGuard.php` |
| [ ] | XORD-212 | In a 3-decimal currency a settled table's total is saved into a 2-decimal column, so 1.575 becomes 1.58: sales reports add the rounded figure and the dashboard's "table priced" mark compares 1575 with 1580 | Bug (money) | P3 (proposed; no live restaurant uses such a currency) | Cloud API, table settle and reports | Found by the code review of the XORD-199 fix, 2026-12-31, by reading; not reproduced, PostgreSQL not run. Open. Part of the wider question of whether the platform supports 3-decimal prices at all. `apps/xorder-cloud/apps/api/app/Services/WaiterCheckService.php:757, 884, 921`, `app/Services/PosOrderService.php:235`, `app/Support/OpenTableTotals.php:52-53` |
| [ ] | XORD-213 | The same settle key sent for two different tables at the same moment probably answers a server error (500) instead of a refusal | Bug | P3 (proposed) | Cloud API, table settle | Found by reading in the code review of the XORD-202 change, 2026-12-31; not reproduced (needs two overlapping requests). `PosTableCheckService::settle` does not catch the unique-key clash on `(restaurant_id, client_transaction_id)`. No money is taken twice. Open. |
| [ ] | XORD-214 | Finance › Accounts on the till: if the database drops during a save, the buttons come back with no message | Bug | P3 (proposed) | POS, back office | Found by reading in the code review of payment-method accounts, 2026-12-31; not reproduced. `management_accounts_pane.dart`, `_setDefault` and `_setLinks` have no `catch`. Open. |
| [ ] | XORD-215 | An account already linked to a payment method can be changed to a type that does not fit it; the link stays, marked "Does not match this method" | Owner decision | P3 (proposed) | POS (cloud not fully checked) | Found by reading in the same review, 2026-12-31; not reproduced. `postgres_financial_accounts_admin_repository.dart`, `saveAccount`. Refuse the change, or keep it as is. Open. |

---

## 2. Detailed Findings

### XORD-001 — Add/select customer while creating a POS order

**Problem:** Cashier needs the ability to add a customer during order creation instead of leaving the sale workflow.

**Expected behavior**

- From the active order, offer a customer selector/search and a **Create Customer** action.
- Search existing customers by supported identifiers (e.g. name or mobile) and link a selected record to the current order.
- Create a customer in a modal/side panel, validate required information, then select the newly created customer automatically.
- Preserve cart lines, modifiers, discounts, quantities, order type and unsaved order state while opening/closing customer UI.
- Permit an order without a customer if existing business rules allow walk-in customers. Do not make it mandatory without product approval.
- Prevent accidental duplicates as supported by the existing customer model; correctly handle offline creation/sync if the POS supports offline sales.
- Any user allowed to create an order may select an existing customer; quick-create additionally requires an assigned permission such as `customers.create`. Role grants are created by the owner under XORD-011.

**Acceptance / QA**

- [x] Customer can be searched and selected without leaving the active order. — *widget test `order_customer_picker_test`: opened from the cart on the sale screen*
- [x] Newly created customer is attached to the same order. — *widget test: created in the dialog, then attached; permission checked as the signed-in person*
- [x] Closing/cancelling the dialog does not clear cart state. — *widget tests: cancel and select both leave lines, order type and totals unchanged*
- [ ] Invalid fields and duplicate handling follow existing rules. — *duplicate phone selects the person already on file, tested; the required-field rule is unchanged and was not re-tested*
- [ ] Works under appropriate cashier permissions and online/offline configurations. — *permissions tested at screen and repository (`pos.operate` to choose, `customers.create` to add); the order's customer is NOT yet sent to the cloud with the order*

**Investigate:** Existing customer entities, order ownership, quick-create forms, local IDs and offline reconciliation.

### XORD-002 — Three order-type actions on POS home, according to plan

**Updated business decision:** Four order types reportedly exist in code. Back Office must allow the business to choose which plan-eligible types appear on POS Home. The original fixed-three requirement has been **superseded** by user configuration.

**Expected behavior**

- Show only order types enabled under **Back Office → Settings → POS Configuration → Order Types**, subject to subscription entitlements.
- Show from **one up to the plan-eligible count**; zero is invalid. Disable attempts to turn off the last enabled type and reject zero-enabled submissions on the backend.
- Hide disabled and unavailable types completely on POS Home; keep configuration visible to authorized managers with clear plan eligibility.
- Owner may change configuration; delegated users require a permission such as `pos.settings.order_types.manage`.
- Store the choice per business, synchronize to tills, and retain last valid offline configuration until sync. Configuration changes must not corrupt open orders.
- Selecting an available type opens its correct order creation/fulfilment flow and initializes that type reliably.
- Enforce the entitlement in business logic/backend as applicable; merely hiding a button must not unlock a restricted order type through another route.
- When licence/plan changes, refresh eligibility safely and preserve in-progress sales.

**Remaining question:** Confirm exact order-type identifiers from code and how plan changes with zero remaining eligible types are resolved. The UI must explain and prevent invalid configurations.

**Acceptance / QA**

- [ ] Eligible types appear exactly once, with correct Arabic/English labels. — *the sale-screen switch lists the branch's offered types; no POS Home buttons were built*
- [ ] At least one eligible order type is enabled at all times; zero is rejected by both UI and backend. — *backend verified (cloud 422 and POS repository refusal, both tested); the cloud checkbox that blocks unticking the last one is not browser-tested*
- [ ] Owner can enable/disable eligible types in Back Office; POS updates after configuration sync. — *cloud change bumps the till config version (tested); the POS pane works for offline installs (tested); the POS refresh on a cloud till was not exercised end to end*
- [ ] Selecting each opens the appropriate workflow. — *existing behaviour, not re-tested*
- [ ] A restricted type cannot be used through direct navigation or API bypass. — *NOT enforced at order time, by decision: a tenant with unset feature flags would be refused sales. Enforced when the list is saved*
- [ ] Plan change and temporary offline entitlement behavior follow approved licence policy. — *licence rule implemented (a licence naming no order types restricts nothing); policy not yet approved*

### XORD-003 — Correct Arabic licence translation

**Reported page:** `http://admin.localhost:8080/pos/licences/new` (developer-local URL; not a public endpoint).

**Confirmed clarification:** Replace the Arabic label **غير متصل** with **لوكال** only for the Local licence/deployment option. Do **not** replace the four sentences describing an "offline customer" or other genuine connectivity states.

**Acceptance / QA**

- [x] The target option on new-licence page displays **لوكال** in Arabic. — *runtime catalogue read: `licence.kind.offline` = لوكال; the rendered page was not viewed*
- [x] English text is unchanged. — *runtime catalogue read: still "Offline"*
- [x] The same semantic option is consistent in related licence edit/detail views, if any. — *list filter, details badge and chooser all use the same key; the operating-mode checkbox (`licence.mode.offline`) is deliberately unchanged*
- [x] Translation is sourced from the localization system, not duplicated as a hardcoded component string. — *all five changes are catalogue strings*

**Investigate:** Exact key and meaning (local deployment/licence vs connectivity status).

### XORD-004 — Convert Arabic digits in mobile and price inputs

**Scope:** All relevant mobile/telephone number and price/amount entry fields throughout POS and administration (including pasted text).

**Normalization:** Arabic-Indic `٠١٢٣٤٥٦٧٨٩` → ASCII `0123456789`; also consider Eastern Arabic/Persian `۰۱۲۳۴۵۶۷۸۹` if supported by the app's audiences. Support mixed-script input.

| Input | Expected normalized value |
|---|---|
| `٠١٠١٢٣٤٥٦٧٨` | `01012345678` |
| `١٢٥٠` | `1250` |
| `١٢٥.٥٠` | `125.50` |
| `١٢3٤٥` | `12345` |

**Implementation guardrails**

- Normalize while typing/pasting without jumping the caret or corrupting selection/composition; normalize again at form boundary/backend where appropriate.
- **Store phone numbers as strings**, preserving leading zeros and optional supported international prefixes. Never parse them as integers.
- Prices need a locale-aware policy for decimal marks (`.` and potentially `٫`) and thousands separators (`٬`, `,`); do not silently reinterpret an ambiguous number or lose precision. Use the project's monetary decimal/minor-unit representation, not floating-point rounding.
- Keep display formatting/localization independent from the canonical submitted numeric representation.
- Validate negatives, decimal scale, maximum amount and empty values according to each field's own rules.

**Acceptance / QA**

- [x] Typing and paste both normalize Arabic and mixed digits. — *POS formatter tests (typing and pasted mixed script); cloud requests fold digits before validation (tested)*
- [x] Leading zeros in telephone numbers remain intact. — *`foldDigits` and `Digits::latin` work on characters, tested with `٠١٠١٢٣٤٥٦٧٨` and `+٢٠…`*
- [x] Prices preserve the intended decimal value and currency precision. — *`Money.tryParse` and the API price rules tested, including `٫` and a refused `٬` thousands mark*
- [x] Editing mid-string, selecting/replacing text and IME composition remain stable. — *formatter keeps length, selection and composing range (tested)*
- [x] Existing validation and stored/submitted values are correct. — *full cloud and POS suites pass*
- [x] Shared reusable mechanism is used where suitable, with tests. — *POS `foldDigits` + `FoldDigitsFormatter`; cloud `Digits` + `NormalizesNumericInput`*

### XORD-005 — Only show fields for enabled content languages

**Business rule:** This refers to **languages enabled in business configuration**, not merely the current interface language (confirmation was requested previously; treat this as the working assumption).

**Configuration decision:** The business owner may change supported content languages. Delegated managers need a permission such as `settings.languages.manage`. Preserve translated data when switching configurations.

| Business content languages | Show in create/edit forms |
|---|---|
| Arabic only | Arabic input only |
| English only | English input only |
| Arabic + English | Both corresponding inputs |

**Expected behavior**

- Apply to translatable entity forms, including menu/categories and other relevant forms that currently expose paired name/description fields.
- Require/validate only the enabled language fields, respecting existing domain constraints.
- When a language is disabled, **do not delete existing stored translations**; hiding a field must not overwrite it with null/empty data on save.
- When re-enabled, the original translation should become available again.
- Keep the interface language separate from content-language availability; RTL layout remains correct.

**Acceptance / QA**

- [x] All three configuration combinations render correct fields. — *POS category, item, combo, extras/size groups, tax group, service charge, payment method, order type, unit, stock item and supplier dialogs tested in all three (`content_languages_dialogs_test` 61, `combos_ui_test`); cloud rules tested in all three. Not seen in a running app; cloud forms not browser-tested; POS stock-adjacent and other non-name screens not checked*
- [x] Create and edit use identical language-visibility rules. — *the same `ContentLanguages::checkName` serves store and update requests (tested both)*
- [x] Disabled-language fields do not block submit. — *API test (blank hidden language on update) and POS widget tests*
- [x] Editing an Arabic-only item does not erase pre-existing English translation. — *API tests fail without the guard (the translation is wiped) and pass with it; POS tests for both single-language modes*
- [ ] Forms loaded before a settings change handle configuration refresh safely. — *session is refreshed after the profile save; not tested*

### XORD-006 — Create multiple tables in one operation

**Expected behavior**

- Preserve the existing single-table create path.
- Add bulk mode with **start number/name prefix**, **quantity**, and supported shared settings (e.g. floor/area and capacity if the domain has them).
- Preview generated sequential names such as `Table 1` through `Table 10` before save.
- Detect duplicates against existing tables and within the generated set, using the relevant branch/area uniqueness rules.
- Use a bounded maximum quantity and atomic or clearly explained partial-failure behavior.
- Respect permissions, licence limits, local storage/offline sync and audit requirements.
- Proposed default naming: `Table 1`, `Table 2`, etc.; proposed batch limit **100**. Confirm this is compatible with existing branch/table number constraints.
- Manage it in Back Office (including when Back Office is opened from POS), not in the regular cashier order-entry flow.

**Acceptance / QA**

- [x] Creating 10 from start 1 produces exactly 10 uniquely numbered tables. — *POS: planner and database tests give `Table 1`…`Table 10`; cloud: the generator fills the same names and the existing endpoint saves them (generator UI untested)*
- [x] Conflicts/invalid quantity are identified before submission. — *POS: the dialog shows the run and names clashing tables, and Add stays off for a quantity outside 1–100, a bad first number or no seats (widget tests); the database check refuses the same again. Cloud: generator warns, untested*
- [x] Repeated clicks/retries do not create duplicate records. — *POS: a second press while the first is in flight sends one batch (widget test); repeating a finished batch is refused as a duplicate (PostgreSQL test). Cloud: API test; the double-click guard is UI, untested*
- [x] Common settings apply correctly; current single-create form still works. — *POS: seats and area apply to every table; the single "Add table" form is unchanged (widget test)*
- [x] Batch failure semantics are tested and user receives a useful outcome. — *all or nothing on both sides; POS names up to five clashing tables, including ones that are out of service, and the dialog stays open with what was typed*
- Decisions: default name `Table N`, limit 100 per batch (a first number from 1 and a last up to 9999); the same unique key `(branch, label)` the single form uses. Audit: one `table.created` row per table, each naming the batch size. Offline installs only, behind `settings.manage`, in Back Office (Settings › Floor); a cloud till's floor stays the platform's. The POS has no table limit in its licence, so none is checked there.

### XORD-007 — Create multiple menu categories in one operation

**Expected behavior**

- Add **Add Another Category** rows to the category creation UI; each row has its own name field(s) for enabled languages (XORD-005).
- Allow removing a pending row without affecting other rows.
- Validate each row, flag duplicate category names against existing data and duplicate names within the batch according to current uniqueness scope.
- Commit categories in one user action with clear success/failure feedback; keep entered values if validation fails.
- Respect menu/branch context, sort order, permission, API constraints and offline support (where applicable).
- Business decision: batch save is **all-or-nothing**; expose bulk creation in Back Office, not as a separate cashier workflow.

**Acceptance / QA**

- [ ] User can add, modify, remove and submit multiple distinct category rows. — *Vue dialog built; no UI test*
- [x] Single-category creation remains available. — *existing single-create tests pass; the dialog keeps the single form*
- [ ] Arabic-only, English-only and bilingual configurations render the expected fields. — *the batch API judges each row by the content languages (tested in all three); the rows' fields are not browser-tested*
- [x] Duplicate and invalid rows are identifiable; no accidental duplicates after retry. — *API tests: errors are keyed by row (`categories.N.name_xx`), duplicates against the menu and within the batch refused, nothing stored*
- [x] Batch persistence follows documented atomic/partial-failure behavior. — *all-or-nothing, including a forced failure on the third row that rolls everything back*

### XORD-008 — Show Back Office in the top app menu only to authorized users

**Location clarification:** The user explicitly means a **Back Office** option in the **top horizontal application navigation bar**, like the supplied screenshot of the Arabic POS/management UI. This is **not** a standalone launcher, bottom navigation item or merely a link buried inside Settings.

**Expected behavior**

- Business owner has Back Office access by default.
- Employees/users with an explicit permission can see and open the Back Office menu item.
- Users without permission do **not** see it at all; do not merely disable it.
- The destination itself and its APIs remain guarded against deep-link/direct URL access.
- Reuse existing RBAC policy or introduce an appropriately scoped permission such as `backoffice.access` if no equivalent exists.
- Resolve company/tenant context and permission updates; avoid granting cross-tenant access.
- Keep consistent top-menu placement and RTL/LTR behavior without disturbing current navigation groups.
- Also expose a Back Office action on authenticated Home for authorized users; **never show it on the lock screen**. An already authenticated/authorized session need not enter a redundant second PIN for navigation; sensitive operations may require reauthentication according to security policy.

**Acceptance / QA**

- [ ] Owner sees the Back Office option in the top bar.
- [ ] Authorized non-owner sees it and can navigate.
- [ ] Unauthorized user does not see it and receives access denial on direct navigation/API use.
- [ ] Permission changes take effect on the defined refresh/session policy.
- [ ] No privilege escalation between tenants, branches or roles.

**Reference:** Screenshot shared in conversation (2026-10-25, Arabic navigation bar). It shows top navigation categories such as الرئيسية، المبيعات، التقارير، المنيو، المخزون، المشتريات، المالية، الأفراد، النظام، الإعدادات. Use the repository's actual nav component; the image clarifies **placement** and layout, not the exact naming of a new route.

### XORD-009 — Add edit/update option for existing licences

**Problem:** Licence management has creation but the user reports that an option to update an existing licence is missing.

**Expected behavior**

- Authorized admin can open an existing licence and choose **Edit / Update Licence**.
- Prefill editable fields from the saved licence; validate and persist allowed updates with clear success/error feedback.
- Differentiate ordinary metadata edits from security-sensitive changes (plan, expiry, activation, device binding, deployment type) and enforce existing business rules/server permissions.
- Preserve immutable licence identifiers and activation metadata unless a separately authorized workflow explicitly changes them.
- Audit who changed what and when. Define propagation/revalidation policy for online and offline terminals.
- Divide the interface into **ordinary metadata editing** (e.g. notes/contact information) and **signed licence revision** (plan, expiry, seats/limits, licensed features). A signed-field edit must issue a correctly re-signed licence, not mutate signed payload bytes in place.

**Acceptance / QA**

- [ ] Edit action is discoverable in licence list/detail UI. — *the edit path is the Renew button on the details page (not on the list); UI not browser-tested*
- [ ] Existing values load correctly; authorized changes persist and display. — *persistence and signed claims tested; the prefilled form is UI, untested*
- [x] Unauthorized requests fail in UI and backend. — *backend: a restaurant owner gets 403 and nothing changes (tested)*
- [x] Device activation/binding is not reset unintentionally. — *fingerprints kept unless changed, the key's device history and the first-activation date carry over a renewal; a rotated key starts clean (all tested)*
- [ ] Changes are audited and safely delivered to entitled terminals. — *audited with before/after (tested); delivery is by the till re-fetching under the same key, not an automatic push*
- [x] Invalid or conflicting updates leave existing licence intact. — *refusals (bad plan, no mode, revoked or already replaced) write nothing; the old row is never edited (tested)*

**Remaining decision:** Confirm full editable field allowlist, who may issue a signed revision, and propagation/device-binding implications.

### XORD-010 — Staff Management tap throws Flutter `_TypeError`

**Classification:** Observed runtime bug. **Observed exception:** `Null check operator used on a null value` during an `onTap` gesture in Staff Management. The entire widget/app impact needs reproduction.

**Supplied stack trace — key frames:**

```text
The following _TypeError was thrown while handling a gesture:
Null check operator used on a null value

#0 StatefulElement.state (package:flutter/src/widgets/framework.dart:5951:44)
#1 Navigator.of (package:flutter/src/widgets/navigator.dart:2949:38)
#2 _ManagementStaffPaneState._report.<anonymous closure>.<anonymous closure>
   (package:xorder_pos/features/admin/presentation/management_staff_pane.dart:402:46)
#3 _InkResponseState.handleTap (package:flutter/src/material/ink_well.dart:1224:21)

Handler: "onTap"
Recognizer: TapGestureRecognizer
```

**Suspected mechanism, not confirmed:** The onTap callback calls `Navigator.of(context)` with a stale or unmounted `BuildContext`, perhaps after a dialog closes/rebuilds. Inspect line 402 and its surrounding `_report()` widget/dialog lifecycle before deciding on a fix. `StatefulElement.state` failing is consistent with accessing state on an unmounted element, but the actual cause must be verified.

**Investigation steps for Claude**

1. Open `xorder_pos/features/admin/presentation/management_staff_pane.dart`, especially `_report()` and line ~402, including parent navigator/dialog composition.
2. Reproduce the exact user action, note which control was tapped, whether a dialog was already dismissed and whether async work completed in between.
3. Check context ownership, `mounted`/`context.mounted`, `Navigator.of` vs root navigator, dialog-local builder context and any delayed callbacks.
4. Correct lifecycle/navigation use with the smallest valid change. Avoid a reflexive `mounted` check if the wrong context is structurally captured; choose the proper active navigator/context.
5. Add a widget regression test reproducing tap, dialog dismissal/navigation and rapid repeated taps where relevant.

**Acceptance / QA**

- [x] The specific Staff Management action works and no framework error occurs. — *regression test reproduced the exact `Null check operator used on a null value` before the fix and passes after*
- [x] Repeated taps, dismiss-before-callback, route changes and async completion are safe. — *three tests: pane removed while the dialog is open, plain dismiss, and three rapid taps*
- [x] Desired navigation/dialog result is preserved. — *Close dismisses the dialog and leaves the pane in place*
- [x] No `Null check operator used on a null value` from this flow in debug/test runs. — *full POS suite passes*

---

### XORD-011 — Business-defined roles, not automatically seeded business roles

**Decision:** XOrder exposes a **fixed system permission catalog**, but the owner defines the business roles and assigns permissions. Do not auto-create roles named Cashier, Manager, Waiter or Supervisor for each business. The verified owner retains administrative authority independently of a generated "Owner" role.

**Requirements**

- Owner can create, rename, describe, update and retire custom roles, with unique names within the business.
- Owner can assign permissions from grouped modules: POS, orders, customers, menu, inventory, finance, Back Office and staff administration.
- Staff may be assigned existing business roles; role changes affect all assigned staff according to session refresh rules.
- Enforce authorizations server-side and locally where offline actions must be authorized. Prevent privilege escalation and cross-business access.
- Do not delete a role assigned to active staff without safe reassignment. Migrate pre-existing role assignments without accidentally elevating or locking out users.
- Record role and permission changes in the audit log.

**Acceptance**

- [ ] A new business gets no auto-generated cashier/manager/waiter roles.
- [ ] Owner can define arbitrary role names with explicit permissions.
- [ ] Permissions govern actual API/actions, not just menu visibility.
- [ ] Active users with changed permissions are refreshed/revoked under documented policy.
- [ ] Migration retains existing staff access safely and is tested.

### XORD-012 — Deleted menu products continue to appear

**Observed:** After deleting a menu item, it remains visible in menu/POS. Source not yet diagnosed. Candidate causes include stale UI cache, filtering only `is_active`, local/offline copies or sync rehydration.

**Decision:** A user-triggered **Delete** must physically remove the product row; `is_active=false` is the **separate Disable** action, not a substitute for deletion.

**Requirements**

- Inspect UI action, database command, POS offline store, cloud persistence, caches and sync contract end-to-end.
- Delete the catalogue product row from its authoritative store using an audited, transactional path; propagate deletion through replication.
- A sync tombstone/deletion event may remain as **metadata** after the product row is removed, with retention sufficient to reach previously disconnected tills.
- Keep historical paid order lines, invoices and financial reports intact via immutable sale snapshots/references designed for deletion.
- Avoid accidental resurrection on retry, restart or device reconnection; distinguish disable/enable from delete in UI and APIs.

**Acceptance**

- [ ] Product row is physically absent after successful deletion.
- [ ] POS views and new-order search omit the product immediately and after relaunch.
- [ ] Offline till reconnecting later applies the deletion and does not recreate it.
- [ ] Historical invoice/order data remains correct.
- [ ] Disabled products remain persisted and may be enabled again independently.

### XORD-013 — Physically delete a category and its related products

**Decision:** Deleting a category should delete the category row and all product rows **exclusively owned by it**. Do not merely mark them inactive.

**Requirements**

- Show a confirmation naming the category and exact affected product count; warn of the removal.
- Validate dependencies/ownership first. If products may belong to multiple categories, confirm the approved policy before deleting shared products; do not remove products still used by other categories without explicit product approval.
- Delete related products and category in one transaction or equivalent fault-safe workflow; protect referential integrity.
- Publish reliable deletion events to sync offline and cloud replicas. Preserve sales history and audit identity.
- Prevent duplicate deletion events from causing misleading errors or old devices reintroducing deleted records.

**Acceptance**

- [ ] User sees actual affected count and explicit irreversible-action warning.
- [ ] Category and exclusive products physically disappear from the database on success.
- [ ] No partially deleted category/product group after failure.
- [ ] Historical transactions and multi-device sync remain valid.
- [ ] Shared-category/product edge cases follow an approved business rule.

### XORD-014 — Inspect `pos_products` / `pos_categories` relationship in both databases

**Observation from tester:** The database appears to have no relationship between `pos_products` and `pos_categories`; this is a claim to **verify**, not yet an inspected schema result.

**Requirements**

- Inspect migrations, current live schema, constraints, indexes and ORM/entity mappings in **POS local/offline** and **Cloud** databases. Determine if relation is one-to-many or many-to-many and whether association currently lives in a junction table or code.
- Audit existing rows for dangling references, mismatched tenant/branch IDs and category-less products.
- Plan safe forward-only migrations with preflight diagnostics, backups, ordering and rollback/recovery strategy. Do not run destructive cleanup blindly.
- Add foreign keys/uniqueness constraints as appropriate to the confirmed domain model. Define `ON DELETE` actions only after resolving XORD-013 and historical sale references.
- Verify cloud sync carries stable IDs, relation updates and deletion events without violating referential integrity.

**Acceptance**

- [x] Relationship model documented from actual schemas, not guessed. — *see section 8: both databases have the foreign key*
- [ ] Offline/cloud migrations enforce appropriate constraints without data loss.
- [ ] Existing valid associations are preserved; broken data is reported and handled deliberately.
- [ ] Category/product delete and sync tests pass across both databases.

### XORD-015 — Link payment methods to financial accounts

**Observed:** Payment methods have no associated financial account in the tested setup. Inspect actual schema and workflow before confirming root cause.

**Expected behavior**

- Back Office supports managing financial destination accounts, e.g. branch cash drawer, bank settlement account and electronic wallet.
- Each active payment method gets a **default destination account** valid for the same business/branch. Owners/authorized managers configure mappings; cashiers ordinarily cannot change mappings during payment without explicit permission.
- On payment capture, record an immutable financial movement linking order, invoice, payment, method, destination account, amount/currency, staff and time.
- Split payments produce a separate movement per captured tender. Refunds/reversals generate corresponding traceable compensating entries; never rewrite past payment history.
- Changing the default destination must not retroactively change earlier movements. Disabled accounts cannot receive new payments.
- Use idempotency keys/transaction boundaries to prevent double posting on retries or offline/cloud synchronization.
- Distinguish an **operational destination** (cash drawer/bank/wallet) from a formal ledger account; investigate current accounting model and map appropriately, rather than treating them as identical by assumption.

**Acceptance**

- [ ] Every enabled method used for payment has a valid configured account, or a clearly approved fallback rule. — *stage 1 lets a method have a default account (per branch, with a business-wide fallback); no payment reads it yet, and a method with none behaves as before. Not met until stage 2 or an approved fallback.*
- [x] Authorization and tenant/branch isolation enforced for mapping changes. — *stage 1, cloud `FinancialAccountsTest` (24: a `settings.update`-only role gets 403 on accounts and on defaults, another restaurant's account is 404, another restaurant's branch/method/account is 422); POS `data/financial_accounts_test` (PostgreSQL, 25: cashier and cloud till refused, another restaurant's branch refused) and `admin_grants_enforced_test`/`till_grants_enforced_test` against real roles. Mutation-checked: gating the writes on `settings.update` fails two cloud tests.*
- [ ] Cash, card and wallet payments post to their configured destinations.
- [ ] Split payment, refund, retry and offline sync have exact non-duplicated movements.
- [ ] Account setting changes do not rewrite historical payments/reports. — *true by construction in stage 1 (no payment or report reads an account, no payment table was touched), but no test proves it; stays open for stage 2.*
- [ ] Reconciliation totals match captured/settled amounts and known processing states.

**Amended 2026-10-26 (owner):** a payment method now offers, and accepts as its default, only accounts of its own kind (cash→cash, card and the platform's external→bank, wallet→wallet on both sides — the platform gained a `wallet` payment-method kind; other kinds any); enforced in the POS repository and the cloud API, hidden in both screens, a pre-existing mismatch kept and marked. See `docs/features/finance-account-kind-per-method/`. Tests: POS `account_kind_rules_test`, `management_accounts_pane_test`; cloud `FinancialAccountsTest` (28). The POS PostgreSQL repository tests were written but **not run** here; the dashboard panel builds but was **not viewed**.

**Decision still needed:** Can the cashier override the configured default destination during payment with a specific permission, or must the destination always be determined from Back Office? **Recommendation:** Back Office default, exception with elevated permission and audit log.

### XORD-016 — A local licence shows no sign that a device used the key

**Reported by:** Amer, while testing `http://admin.localhost:8080/pos/licences/24` (a local licence): *"even if it's local only it should show that the device used the key."*

**Actual:** the Devices card said a local licence's tills never reach the platform, so there was nothing to list. The platform kept one fact about use, the first-activation date.
**Expected:** the page shows that a device used the key, which device, when, and how many times.
**Classification:** Enhancement. **Priority:** P2.

**Acceptance / QA**

- [x] Each device that uses the key is recorded once, with first use, last use and count. — *`LicenceActivationsTest`*
- [x] History survives a renewal that keeps the key; a rotated key starts clean. — *tested*
- [ ] The local licence's Devices card lists them (and says so when the key was used before devices were recorded). — *built and compiled into the Docker web app; not viewed in a browser*

### XORD-017 — A one-device licence accepts a second device

**Reported by:** Amer: *"but it is for 1 device only"*, after being told a second device would simply be listed.
**Actual:** activation succeeded for any number of devices; `max_terminals` was advisory.
**Expected:** a licence sold for 1 device refuses a second one.
**Classification:** Security / Enhancement. **Priority:** P1.

**Acceptance / QA**

- [x] A new device is refused with `409 licence_seats_full` once every seat is in use; the refused device is not recorded. — *API tests, and the same request against the running Docker app*
- [x] A device already recorded can always come back (renewals re-fetch under the same key); a downgrade never locks one out. — *tested*
- [x] An upgrade renewal makes room. — *tested*
- [x] Cloud licences are not counted (their tills share one key; counting would refuse working tills). — *tested; owner decision still open*
- [x] An admin can release a device to free its seat. — *API tested (audited); the Release button is UI, not browser-tested*
- [x] The till shows a clear message for a full licence. — *`LicenceSeatsFull` is mapped from the 409 (`offline_licence_activation_test`), and `licence_seats_full_test` (4) drives the real Licence screen: the sentence appears in English and Arabic with the device count, a missing count still gives a whole sentence, and it is not shown as success. A till built before this change still shows a generic "server refused" until it is rebuilt*

### XORD-018 — Licence page "Client" card values are misaligned in Arabic

**Reported by:** Amer (screenshot of `/pos/licences/24`): *"Fix alignment here also."*
**Actual:** labels sat on the right but the identifier, phone and email sat on the left of their cells.
**Expected:** values on the same edge as their labels; the text still reads left to right.
**Classification:** UI bug. **Priority:** P3.

- [ ] Values align with their labels in Arabic and English. — *one style rule in `LicenceDetails.vue`; there is no front-end layout test, so it needs a visual check*

### XORD-019 — POS Orders screen misaligned in Arabic

**Reported by:** Amer (screenshot of the back-office Orders screen): *"Work on fix alignment for this screen."*
**Actual:** the time pressed against the order type (`07:15صالة`), the item quantity touched the item name, the Excel button floated in the middle of the header, and the reprint button read "إعادة طباعة الفا…".
**Expected:** every value under its heading on the language's start edge, readable labels, the export button at the end of the header.
**Classification:** UI bug. **Priority:** P2.

- [x] Time, invoice and quantity sit on the start edge under their headings in Arabic, and unchanged in English. — *10 widget tests with the bundled fonts; 8 fail on the old code*
- [x] The Excel button is at the end of the header in both languages. — *tested*
- [x] The reprint label is shown whole. — *tested with the real font*

### XORD-020 — POS Orders search box is a thin strip

**Reported by:** Amer: *"search input is so small, why this?"*
**Actual:** the field was given the chips' height but drew its border around one line of text, pinned to the top.
**Expected:** the same height as the filter chips, with the whole hint readable.
**Classification:** UI bug. **Priority:** P3.

- [x] The search field expands to the chips' height with its text centred, and is wide enough for the hint. — *2 widget tests; the height test fails on the old code*

### XORD-021 — Tenant / business logo management and synchronisation

**Reported by:** Amer, as "XORD-016" (that number was already taken by the licence-devices finding, so it is recorded here as XORD-021).
**Asked for:** (1) offline Back Office: upload, show, replace and delete the business logo, kept across restarts, PNG/JPG with size and dimension checks, only for the owner or `business.branding.manage`; (2) cloud: a database field, an API that stores and returns the logo, and the logo in the POS bootstrap so changes reach an offline POS by sync; (3) POS: show the logo from the restaurant settings, keep a local copy for offline use, refresh when it changes, show a default image when there is none, and never let a logo problem affect the POS. "Reuse existing branding; no duplicate fields or APIs; decide file reference, URL or binary asset."
**Classification:** Enhancement. **Priority:** P2.

**What already existed (investigated first):** cloud `restaurants.logo_url`, set by the dashboard profile through `POST /api/uploads/image` (re-encoded to WebP, 4 MB cap) and carried to tills in the bootstrap `branding.logo_url`. The POS ignored it and showed a bundled mark. So **no new cloud field, endpoint or upload path was added**; the gap was the bundle never telling tills the logo had changed, and the POS having nowhere to keep one.

**Decision (file reference vs URL vs binary):** cloud keeps the URL it already has; the **POS keeps the image bytes** in `pos_restaurants` on the branch database, because a URL is unusable offline and the branch database is already shared by every till on the LAN. Offline installs author the bytes directly; cloud tills download them after each bundle.

- [x] No second logo field or API on the cloud. — *the existing `logo_url` and upload endpoint are reused; the only cloud change is a config-version bump*
- [x] A logo change on the cloud reaches tills. — *`Restaurant::updated` bumps `pos_config_version` only when `logo_url` or `brand_color` actually changed; `PosBrandingVersionTest` (6: new logo, removed logo, same logo posted back, unrelated field, super-admin path)*
- [x] The POS stores the image locally and shows it with no network. — *migration 58 (`logo_bytes`, `logo_mime`, `logo_source`, `logo_remote_url`, `logo_fetched_url`, `logo_updated_at`), `businessLogoProvider`, `StartLogo`; PostgreSQL suite `test/data/business_logo_test.dart`*
- [x] Add, replace and delete in the offline Back Office, owner or `business.branding.manage` only, audited. — *`PostgresBusinessLogoRepository`; refused for `settings.manage` alone, for a cloud till and without the administrator credential; the audit row holds sizes and type, never the image*
- [x] PNG/JPG only, with size and dimension validation. — *`BusinessLogoRules.inspect` reads the file's own header (not its name): 2 MB cap, 64–4096 px per side, a real PNG/JPEG; 21 unit tests incl. truncated and mislabelled files*
- [x] The owner keeps authority on existing installs. — *migration 59 grants the key to the `owner` role only; idempotent; managers and custom roles do not gain it*
- [x] The POS downloads the platform's logo and keeps the old one if the download fails. — *`LogoSync` (after every bundle and every pass, so a failed download is retried); address as sent, then the same path on the platform the till talks to; refuses non-http(s), non-images and oversize; guarded against a newer bundle landing mid-download*
- [x] No logo (or a corrupt one) shows the default mark and never breaks the start screen. — *`StartLogo` falls back to the bundled mark on none, on undecodable bytes, and the provider never throws*
- [x] A platform that says "no logo" clears its copy but not one chosen on the till; an older platform that sends no `branding` block changes nothing. — *tested*
- [ ] Looked at in the running app (Settings › General card, start screen) in English and Arabic. — *the widget tests pass; not seen on screen*
- [ ] Sent to a real cloud, end to end (dashboard upload → bundle → till). — *each half is tested; the whole chain was not run*
- Not covered by "no cross-restaurant access": the cloud serves logos from the public disk under unguessable file names, and a bundle only ever names the caller's own restaurant. Nothing here changes that, and it is not new.
- Out of scope, noted: receipts still print no logo (`receipt_document.dart`); the cloud has no `business.branding.manage` capability, so on the dashboard the profile stays restaurant-admin only.

### XORD-022 — Back Office navigation restructuring and UX improvements

**Reported by:** Amer, as "XORD-018" (that number was already taken by the licence-page Client card finding, so it is recorded here as XORD-022; the sub-items are therefore 022-A to 022-F, reported as 018-A to 018-F).
**Module / platform:** XOrder POS — Back Office (Flutter, Windows/macOS). Not the cloud dashboard.
**Classification:** Epic, UI/UX enhancement with a security part (F). **Priority:** P1 for the epic (A, B, D, F High; C, E Medium as reported).
**Related:** XORD-008 (Back Office entry is permission-controlled), XORD-011 (business-defined roles), XORD-005 (language setting).

**Problem (as reported):** the Back Office top navigation has duplicated functionality, unclear menu classes, inconsistent dropdown structures and too many top-level items. It must be reorganised for usability, discoverability, consistency and maintainability **while keeping every existing function**, in Arabic (RTL) and English (LTR), responsive, and respecting role-based access.

**Scope:** remove duplicate entries; group features logically; improve labels; separate application settings from user-account actions; improve dropdown design and interaction; enforce permission-based visibility; **preserve all existing routes and functionality**. No business logic, database operation or workflow changes.

**Status of the facts below:** "Observed" and "Proposed" are the reporter's description. They were checked against the source on 2026-10-25; the result, including what could not be confirmed, is in section 8.3 (XORD-022) and `docs/features/back-office-navigation/NAVIGATION_INVENTORY.md`. The proposal is not to be built from this text.

#### 022-A — Remove duplicate navigation entries (High)

**Observed:** Payment Methods under both Reports and Finance; Employees under both Reports and People; Orders and Invoices settings more than once under Settings; Language and theme controls with overlapping entries.
**Expected:** each management feature has one primary location; where a subject exists in two modules the entries are told apart by purpose (for example Finance → Payment Methods = manage; Reports → Payment Methods Report = analyse).

- [ ] All existing navigation entries and their destinations are audited; duplicates and their intended function are documented. — *done as a written audit (`NAVIGATION_INVENTORY.md` sections 2–4); no automated check, so unticked*
- [ ] Genuinely redundant links are removed; management and reporting pages are clearly distinguished; all unique functionality stays reachable. — *Finance › Payment methods merged into Reports › Payment methods, its payment ledger kept (`finance_panes_test`, 2 tests); the till's "Orders & invoices" line renamed "Order history" so it no longer reads as the settings page; Employees/Staff made one word. Unticked: the Sales / order-history entries are still more than one and wait on your decision*
- [ ] Existing routes are kept or given safe redirects; direct navigation and deep links still work.
- [ ] No duplicated destination remains without a documented reason. — *labels: `back_office_shell_test` "every pane has a label…" allows only Sales, Payment methods, Employees to repeat (checked to fail without the allowance). Destinations: Switch user and Lock both open the lock screen on purpose (two intentions), documented in `app.dart` and `settings_bar_test`. Unticked: Order history is still reachable from Sales and from Settings*

#### 022-B — Reorganize the menu hierarchy (High)

**Observed:** Dining Areas sit under Menu; Customers and Employees share a generic People label; System and Settings overlap.
**Proposed structure (a proposal, not a decision):**

| Main menu | Sub-menus |
|---|---|
| Dashboard | Business Overview |
| Sales | Orders, Invoices, Refunds |
| Menu | Products, Categories, Modifiers, Combos |
| Inventory | Inventory Items, Stock Availability, Units, Stocktaking |
| Purchasing | Purchase Orders, Suppliers, Purchase Invoices, Supplier Payments |
| Finance | Financial Accounts, Cash Registers, Revenue, Expenses, Payment Methods, Settlements |
| People | Employees, Roles & Permissions, Shifts, Customers |
| Reports | Sales, Products, Employees, Payment Methods, Inventory |
| Management | Dining Areas & Tables, Devices, Synchronization, Backups, System Logs |
| Settings | General, Orders, Printing, Language, Appearance, Business Settings |

The existing routes and features are mapped **first**; destinations that do not exist (for example Refunds, Settlements, Supplier Payments, Revenue, Expenses may not) are reported as missing, **not built to fill a menu**. Several proposed entries lean on other findings that are still open (XORD-011 roles, XORD-015 financial accounts).

- [ ] A complete Current → Proposed mapping exists, and the structure is confirmed with Amer before significant structural change. — *mapping written (`NAVIGATION_INVENTORY.md` section 6); Amer's confirmation is pending (nine decisions, section 7)*
- [x] Every existing functional page is kept, each with one clear primary location; no duplicate pages are created. — *`back_office_shell_test` (every page the bar reaches lays out, en and ar; every pane has one tab and a label). Caveat: Finance's Payment methods page was merged into the report by your decision, with its ledger kept; Dining areas & tables moved to Management*
- [x] Navigation history and back behaviour are preserved; Arabic and English structures both work. — *`settings_bar_test` (a line opens its page and Log out returns to where Admin Mode began; entered by the chord from Orders it exits to Orders; the bar in Arabic; 1100 px fit in en and ar), `admin_entry_test` (Log out returns to where the till was)*
- [ ] No change to business logic, database operations or workflows; navigation documentation updated. — *no migration, no repository or cloud change; the full POS suite is green. Unticked until the review phase reads the diff, and the feature folder is brought up to date*

#### 022-C — Navigation labels and terminology (Medium, localization)

**Observed:** النظام (System) vs الإعدادات (Settings) is ambiguous; الأفراد (People) does not say what it holds; المنيو mixes Arabic and English-derived terms; some entries name an action and others a module.

- [ ] All Arabic and English labels are audited and made consistent, descriptive and natural for restaurant staff; the English carries the same meaning.
- [ ] Existing localization resources are reused; no hard-coded labels. — *new labels are `AppStrings` getters in both languages (`paneDining`, `tabAccount`); not yet checked for hard-coded labels across the whole bar*
- [ ] Labels stay readable (no clipping) at supported sizes; navigation, page titles and breadcrumbs agree. — *the bar fits at 1100 px in en and ar with the longer Arabic words (`settings_bar_test`); titles come from the same function as the bar's lines. Not seen on screen*

#### 022-D — Separate Settings from user-account actions (High)

**Observed:** the Settings dropdown mixes business configuration, system settings, user preferences and account actions: language, theme, Switch User, Order and Invoice settings, Printer and Cash Drawer, User Settings, About XOrder.
**Expected:** *Application settings* = General, Business Configuration, Orders & Invoices, Printing & Cash Drawer, Language, Appearance. *User account menu* = current user, Switch User, Lock POS, Sign Out, About XOrder. Language and appearance have **one canonical** configuration destination; a quick toggle is allowed only if it writes the same underlying setting.

- [x] Account actions are out of the Settings dropdown; a dedicated account menu shows the signed-in user's identity and holds Switch User and Sign Out (and Lock POS). — *`settings_bar_test`: a cashier gets the account menu (name, Switch user, Lock, About; no Log out) and Settings has no Switch user; the owner offline and on cloud: the account menu is last and lists exactly name, Switch user, Lock, Log out, About; the same in Arabic*
- [x] Existing session-switching and lock behaviour is unchanged. — *`settings_bar_test` "handing the till over" (Switch user and Lock both go to the lock screen, as Switch user did), Log out tests above; `admin_entry_test`*
- [ ] No duplicate language or theme entries; application settings stay permission-controlled. — *not done: per your decision the quick toggles stay in Settings beside the Language and Appearance pages*
- [ ] Account actions stay reachable without exposing restricted Back Office features; mouse and keyboard both work. — *a cashier reaches the account menu and sees no back-office line or Log out (`settings_bar_test`); mouse (tap) is tested, keyboard is not*

#### 022-E — Dropdown navigation design (Medium)

**Observed:** inconsistent widths, grouping and hierarchy; long lists with no separation; the active sub-menu is not clear.

- [ ] One reusable dropdown component with consistent width, spacing, typography, grouping and optional icons across all main menus.
- [ ] Hover, focus, selected (active sub-menu) and disabled states are distinct; labels are not clipped.
- [ ] Open and navigate by keyboard; Escape closes; menus close after navigation and on outside click.
- [ ] A dropdown never renders off the available screen; RTL and LTR alignment are both correct.
- [ ] Checked at the supported desktop resolutions and window sizes.

#### 022-F — Permission-based navigation visibility (High, security)

**Expected:** visibility follows the signed-in user's **effective permissions**; the verified owner keeps administrative access; custom roles are created by the owner; every destination has a permission; unauthorized entries are hidden and a parent with no accessible child is hidden; permissions are evaluated within the right business and branch scope. Hiding is not the control: direct routes, services and the API stay protected.

- [ ] A permission is defined for every navigation destination, reusing existing permission identifiers (for example `admin.enter`, `settings.manage`, `business.branding.manage`). — *current mapping documented; 21 panes have no gate beyond the door, none changed yet*
- [ ] Unauthorized entries and empty parents are hidden; owner access to the supported administrative functions is preserved.
- [ ] Direct route access by an unauthorized user is refused, and authorization is enforced at the repository/service/API boundary, not only in the menu.
- [ ] Updated role permissions take effect under the established session-refresh policy.
- [ ] Tested as owner, cashier, manager and a custom role; tenant and branch isolation verified; no existing security control weakened.

#### Work order requested

1. Inspect the current Flutter navigation and list every top-level and dropdown item with its route, permission, page title and localization key.
2. Produce the Current → Proposed mapping and the duplicate/ambiguous list; **confirm the hierarchy with Amer before significant structural change**.
3. Build the approved structure with reusable components, reusing existing routes and permission services; do not touch unrelated business logic.
4. Add navigation and widget tests; check Arabic RTL and English LTR, several window sizes, and the role scenarios above.
5. Document the change and update the navigation documentation.

**Definition of done (epic):** all six sub-items addressed; existing functionality still reachable by authorized users; no unintended duplicates; Arabic and English both correct; mouse and keyboard dropdowns; permissions enforced; no navigation regression; relevant automated tests pass; the final UI visually reviewed; documentation updated.

**Deliverables:** current navigation inventory; Current → Proposed mapping; list of modified components and routes; permission mapping; test results; before/after screenshots of the affected menus; remaining limitations and unresolved decisions.

**Leads already in this file (not a diagnosis):** the top bar shows the Back Office menus only after Admin Mode sign-in and the permission that fits is `admin.enter`, and Admin Mode now asks non-cashiers for a password (see XORD-008 in section 8). Any new menu gating has to be read against that and must not add a second path into Back Office. Venue-model note: a cloud-kitchen or food-truck branch has no dining areas, and several proposed entries (Dining Areas & Tables, Shifts, Cash Registers) depend on feature flags or plan, so "hide when not applicable" is a separate question from "hide when not permitted" and the mapping should record which one each entry needs.

### XORD-023 — Interface language follows the content language

**Found:** while closing XORD-005 (2026-10-25). **Classification:** Bug / design. **Priority:** P2.
**Actual:** for a restaurant whose content language is a single language, the cloud dashboard's interface language is forced to it (existing behaviour, not caused by XORD-005). Where it is forced is **UNVERIFIED** (not traced).
**Expected (XORD-005 rule):** the interface language is the user's own choice and stays separate from content-language availability; an owner of an Arabic-only menu can read the dashboard in English.
**Status:** not started. Cloud SPA behaviour change; needs owner approval of the intended rule (per user or per restaurant) before code.

- [ ] An Arabic-only restaurant can use the dashboard in English and an English-only one in Arabic, with RTL/LTR correct.
- [ ] Content forms still follow the content-language setting.
- [ ] A test or browser check proves both.

---

### XORD-024 — Print the business logo on the receipt
**Reported 2026-10-26 (owner, with a screenshot of the Arabic preview):** the logo should appear on the receipt; if XOrder is shown, it goes in the bottom footer. Specification, decisions and code references: `docs/features/receipt-logo-and-layout/FEATURE.md`.
**Decisions (owner, 2026-10-26):** prints automatically once a logo is set, with a per-till switch (Settings › Printer & cash drawer, on by default); a reprint uses the current logo; XOrder only in the footer.

- [x] The logo is the first block of the header, above the name and below any REPRINT or REFUNDED stamp. — *`receipt_document_test` "the logo (XORD-024)"*
- [x] Printed size is within the content width and 120 dots (80 at 58 mm), never enlarged, centred; the QR, name and the rest stay. — *`receipt_logo_raster_test`: "the logo alone", "the slip with a logo"*
- [x] No logo, an empty one, an undecodable one or the switch off prints exactly as before, and printing still succeeds. — *`receipt_document_test`, `receipt_logo_raster_test`, `receipt_print_test` ("and not when this till is set to leave it off", "a logo nobody can decode…")*
- [x] A light-coloured or transparent logo is not lost. — *`logo_bitmap_test`, `receipt_logo_raster_test` "what a bad or pale logo does"; mutation-checked*
- [x] The switch shows, defaults on, saves, survives other printer edits; an old config file reads as on. — *`printer_settings_test` "print logo on receipts (XORD-024)"; mutation-checked*
- [x] Offline and cloud tills read the same stored logo; a reprint prints the current one. — *`receipt_logo_provider_test`; `receipt_print_test` "a reprint prints the logo the till holds now"*
- [x] The preview shows the logo, and none when the switch is off or there is no logo. — *`receipt_print_test`, `receipt_amounts_test`*
- [x] XOrder is named nowhere above the footer. — *`receipt_document_test` "XOrder is only in the footer"*
- [ ] **The logo is legible on a real 80 mm and 58 mm thermal printer, in Arabic and English.** — *needs a person; not a test*
- [ ] A queued receipt keeps the logo it was first printed with. — *true by design (the queue stores the finished job bytes); no test of its own*

### XORD-025 — Receipt amounts do not line up in Arabic; currency label off-centre
**Reported 2026-10-26 (owner, screenshot):** "there is an alignment issue". Investigated: in Arabic the amount column's figures shared a left edge instead of a decimal point (`450.00` over `63.00`), and the currency under the total sat under the middle of the figure.

- [x] Amount rows, item prices and the items heading end at one dot, in Arabic and English, at 80 and 58 mm. — *`receipt_amounts_test` (bitmap measurement); the four old behaviours were put back and each made a test fail*
- [x] The code under the total ends where the figure ends. — *`receipt_amounts_test` "the currency under the total"; mutation-checked*
- [x] The preview agrees with the print. — *`receipt_amounts_test` "the preview" (Arabic and English). It found a real bug (the code wrapped); fixed*
- [x] Nothing is cut off with a long Arabic name and a seven-digit total. — *`receipt_amounts_test` "nothing is cut off"*
- [ ] Looks right on paper. — *the tests run in the test font; widths on a real roll differ. Needs a person*

### XORD-026 — Receipt shows the currency only on the total
**Reported 2026-10-26 (owner, screenshot):** "miss to show currency in some fields". The printed slip had left the code off on purpose (commit `a6f5fe5`, 2026-10-25); the owner reversed that.

- [x] Every amount (line prices, subtotal, discount, service, each VAT line, each tender line, paid, change) ends with the currency code. — *`receipt_document_test` "the currency is printed beside every amount (XORD-026)"; the change line shares the code path, no sale in the suite gives change*
- [x] Figures are unchanged to the minor unit; only their text changed; the total keeps its figure and code apart. — *same group*
- [x] The price column fits the longest expected figure and code (190 dots). — *by arithmetic and the "nothing is cut off" test in the test font; **not seen with the real font***

### XORD-027 — VAT set to 0 still charged and printed at 14%
**Reported 2026-10-26 (owner, receipt screenshot, order `MAIN-2026-000006`):** "it show taxes as %14 even i make it 0". Root cause (confirmed, reproduced to the piastre): the Taxes pane's VAT box saved only `vat_bp`, but a ticket is taxed at the **default tax group** whenever one exists, and every offline setup seeds one at 14% (`TaxConfig.defaultTaxGroup`). Full report: `docs/harness/investigations/vat-box-zero-still-charges-14-and-inclusive-option.md`.

- [x] Saving the VAT box moves the default tax group's rate (0, 15, 12.5%); other named groups are untouched; with no default group it still saves. — *PostgreSQL `postgres_catalog_admin_test` "money rules" (setting VAT to 0…, any other rate…, only the default group moves…, with no default group…); 6 new tests pass against the local test database; with the UPDATE neutralised they fail with `Expected: [0] Actual: [1400]`*
- [x] A rate over 100% is refused with a message, nothing written. — *same suite, "a rate over 100% is refused…"*
- [x] The audit event carries the default group's rate before and after. — *same suite, "the audit event records the group rate…"*
- [x] The VAT box shows the rate the till charges (the default group's), or the single rate when there is no group. — *`money_panes_ownership_test` (two tests); fails with the old seeding*
- [x] After saving, the running till re-reads the groups, so the next sale is priced at the new rate. — *`money_panes_ownership_test` "typing 0 over a 14% group…"; fails with the invalidation removed. The end-to-end sale after a save was not run*
- [x] A ticket is taxed at the default group, and `vatBp` alone is not enough (pins the mechanism). — *`tax_groups_wiring_test` "what a ticket is taxed at"*
- [x] The cart's VAT row names the rate actually applied, including 12.5% (it showed "13%"), and hides at 0%. — *`cart_totals_alignment_test` "the VAT row names the rate…" (3); fail with the old label*
- [ ] The printed receipt and the till screen show 0% after the owner types 0. — *needs a person on a running till; the receipt prints the tax line's own rate, so it follows from the tests above but was not exercised*
- [ ] Tills where the box and the default group already disagree (customers charged the group's rate) are reconciled. — *deliberately **not** done: nothing stored is rewritten; the pane now shows the group's rate. Owner decision needed if a one-off correction is wanted*

### XORD-028 — "Prices include tax" switch
**Reported 2026-10-26 (owner):** "i want to make option to make it inclusive if it there taxes". The engine, codec, parked tickets and reports already support inclusive pricing; **no screen sets it**, and a cloud till can never be inclusive (the bundle carries a per-rule `mode`, the till reads a top-level `tax_mode` that is never sent).
Needs a specification first (`/develop-feature`): wording so a bill does not read 1,050 + 126 + 144.42 = 1,176; whether the order records the mode (reports read the current setting); switching with open and parked tickets; whether service is taxed when prices are inclusive (owner/accountant); the cloud `tax_mode` (additive contract change, cloud first, `/release-check`).

- [ ] Offline Taxes pane switch. · [ ] Cart and receipt say the tax is included. · [ ] Cloud bundle delivers the mode. · [ ] Server and till totals agree for an inclusive rule. — *none started*

### XORD-029 — The POS PostgreSQL suite fails at the committed revision on a fresh database (fixed 2026-11-07)
**Already recorded in section 8.2 since 2026-10-25 ("about 476 tests, a combo-option foreign-key error, identically on an untouched copy of the last commit") but never given an id; filed here so it is tracked.** Re-measured 2026-10-26 (Claude, while testing XORD-015). `flutter test --tags integration --concurrency=1` against a **pristine `git archive` of `xorder-pos` HEAD a6f5fe5** (none of the uncommitted work, a new path so a new database, local PostgreSQL 16) ends `+677 ~1 -436`. Every failure is a foreign-key error raised by the suites' own `DELETE FROM pos_restaurants` cleanup, for example `update or delete on table "pos_products" violates foreign key constraint "pos_combo_options_product_id_fkey"` (239), `… "pos_staff" … "pos_orders_voided_by_fkey"` (149), `"pos_business_days" … "pos_orders_business_day_fk"` (22), `"pos_shifts" … "pos_orders_shift_id_fkey"` (3); once one suite leaves such rows behind, every later suite fails in `setUp`. The same run on the working tree with XORD-015 (and other sessions' uncommitted work) ends `+743 ~1 -456`: the same error kinds, no failure that is not also at HEAD apart from 20 tests that exist only in uncommitted work.
**Not known:** whether this is the local PostgreSQL version (cascade and `NO ACTION` ordering), the fixture, or a real schema ordering problem that would also stop a restaurant being deleted; whether it passed for the owner on another machine. **Expected:** `scripts/check.sh` green on a fresh database. **Needs:** `/bug-investigation`. Evidence: `docs/features/financial-accounts/TEST_REPORT.md`.
**Root cause (2026-11-07, Claude):** the test fixture, not the schema. (1) `pos_orders`, `pos_order_lines`, `pos_shifts`, `pos_business_days` and `pos_combo_options` reference users, products, days and shifts with **RESTRICT** on purpose (money history is never deleted with its cashier), so once any suite left a sale, shift or combo in the one shared database, every later suite's `DELETE FROM pos_restaurants` cleanup failed. (2) Suites that replay an old migration by deleting its `schema_migrations` row (55, 56) failed on `pos_staff`, which migration 62 renamed, and left the row deleted, so every later suite failed while migrating (`relation "pos_staff" does not exist`). (3) `installer_owner_test` and `pg_archive_restore_test` still named per-suite databases that `PgFixture.open` no longer creates.
**Fix (uncommitted → committed on `fix/xord-044-046-parked-check-versions`):** `PgFixture.open` rebuilds the shared database's schema once per test file (one isolate per file); the 55/56 replays run on a schema built up to just before them, as `pos_users_rename_test` already did; the two suites use `PgFixture.sharedName`; `pos_users_rename_test` accepts later migrations after 62.
- [x] `scripts/check.sh` is green on a fresh database. — *run 2026-11-07: analyze no issues; unit **3540 passed, 2 skipped**; PostgreSQL **1238 passed, 1 skipped, 0 failed**; "All checks passed."; test databases dropped (2 of 2)*

---

## 3. Shared implementation requirements

### Authorization and tenant isolation

- Centralize permission checks and enforce them at API/service boundary as well as UI; do not treat hidden buttons as security controls.
- Keep owner defaults, role grants, per-user grants, tenant/branch scope and audit logs consistent with the existing authorization model.
- Exercise least-privilege tests for cashier, owner, authorized manager and unauthorized staff.

### Localization, number entry and forms

- Reuse a single authoritative business content-language configuration for translatable forms; UI locale should not accidentally change persisted content requirements.
- Keep canonical numeric storage separate from localized display strings.
- Preserve translated values for disabled languages when editing.
- Check RTL layouts, Arabic numeral paste, keyboard composition and cursor behavior.

### Bulk operations and data integrity

- Confirm uniqueness scopes and batch limits. Decide atomic vs partial success intentionally, communicating results to the user.
- Protect against retries/duplicate submissions and preserve entered form data after a recoverable failure.
- Verify branch/tenant separation, offline queue behavior and conflict recovery where supported.

### Offline/licensing compatibility

- XOrder is intended to support both local/offline and cloud-related operation; **inspect actual deployed modes before assuming their storage topology**.
- Licence feature gating and updates should conform to the project's documented active plans and offline activation/update rules.
- Do not make critical POS order-taking depend unexpectedly on a live network request.

## 4. Suggested verification matrix

| Area | Core test coverage |
|---|---|
| POS order/customer | Existing selection; quick-create; cancel; cart retention; duplicate; offline |
| Order-type entitlements | All enabled; some disabled; expired/revised plan; direct navigation |
| Localization | Arabic UI; English UI; Arabic-only content; English-only; bilingual |
| Numeric forms | Arabic digits; ASCII; mixed; paste; decimals; leading zeros; caret |
| Bulk tables | 1, 10, max allowed, duplicates, invalid prefix/start, double-submit |
| Bulk categories | Multiple rows; duplicate names; mixed locales; failed validation |
| Back Office RBAC | Owner; granted employee; ungranted employee; direct route/API |
| Licence update | Authorized; denied; invalid values; audit; existing activation |
| Staff runtime exception | Exact tap; repeated tap; dismiss; route disposal; async transition |

## 5. Open product questions to resolve before implementation

1. **XORD-002:** Identify the four types from code and clarify handling of plan changes that invalidate all currently configured types. **Hide unavailable; allow only eligible selections and require at least one.**
2. **XORD-005:** Identify which forms are translatable and the canonical business content-language setting. **Owner can configure it.**
3. **XORD-006:** Confirm branch numbering scope, default naming and limit compatibility. Proposed `Table N`, max 100.
4. **XORD-007:** Confirm ordering/duplicate rules. **Batch must be all-or-nothing.**
5. **XORD-008:** Identify route and current permission key; include top menu and authenticated Home, never lock screen.
6. **XORD-009:** Confirm field allowlist, revision signing authority and offline delivery behavior.
7. **XORD-010:** Which exact Staff Management control triggered the trace, and what was UI state just before tap?
8. **XORD-013/014:** Confirm whether products can belong to multiple categories and resulting shared-product deletion policy.
9. **XORD-015:** Confirm destination account override policy and whether a formal general ledger already exists. **Answered 2026-10-26 (owner):** a cashier can pay into a different account than the method's default and an admin can transfer between accounts (both stage 2; whether the override needs its own permission is my recommendation, not confirmed); defaults are per branch with a business-wide fallback; accounts start from go-live. No formal general ledger exists in the code (searched cloud, web and POS).

If repository code or product documents answer these questions unequivocally, cite them in the implementation plan; otherwise ask Amer rather than inventing business behavior.

## 6. Definition of done / Claude output format

For each ticket, provide:

```markdown
### XORD-XXX — [Title]
- Status: Verified / Implemented / Blocked / Not reproduced
- Root cause or existing behavior: ...
- Files and modules affected: ...
- Design / business decisions: ...
- Implementation summary: ...
- Tests added or updated: ...
- Commands run and results: ...
- Offline / database / migration / permissions impact: ...
- Remaining risks or questions: ...
```

**Overall completion criteria:** All approved changes are reviewed; tests and builds pass or failures are documented; regression and security checks are performed; no unexplained data loss/permission widening; QA can verify each acceptance checkbox.

---

## 7. Future test findings

Continue numbering from **XORD-178**. Each new finding should record: module/screen, steps to reproduce, actual behavior, expected behavior, environment/build, relevant logs/screenshots, severity, and whether it is a bug or requested enhancement. Do not silently change IDs or merge distinct symptoms.

---

### XORD-086 — Login tokens are not bound to the platform that issued them; local stacks run with the production signing keys

**Found:** 2026-12-13, real-use audit on the local Docker stack (`xorder-doppler`), by reading the guard; not exercised against production, by design. **Type:** bug (security, authentication) plus configuration. **Severity:** P1, proposed. **Build:** working tree on `feat/floor-sections-timers` (`baacf5a6`). **Record:** `docs/testing/reports/2026-12-13-real-use-audit.md`, S1-1.

- **Module:** `apps/xorder-cloud/apps/api/app/Providers/AppServiceProvider.php:215-239` (the `jwt` guard), `app/Support/Jwt.php:46-53`, `docker-compose.doppler.yml`.
- **Actual:** `Jwt::issue` writes `iss = config('app.url')`, but neither `Jwt::parse` nor the guard checks it; the guard checks only the signature, `sub`, active status and `rid`. The local stack is started with the Doppler `prd` `JWT_SECRET` (and `LICENCE_SIGNING_KEY`), so a token minted or logged into locally, Super Admin included (`rid` null), would be accepted on https://xorder.io wherever the same `sub` and `rid` exist, and a licence issued locally would be valid for real tills.
- **Expected:** a token is accepted only by the platform that issued it, and no local or test stack holds the production signing keys.
- **Fix (proposed, needs `/security-audit` care):** check `iss` (and ideally an `aud`) against `config('app.url')` in the guard, with a test that a token signed with the right secret but another issuer is refused (401); give local stacks their own `JWT_SECRET` and `LICENCE_SIGNING_KEY` (generated in `docker-compose.doppler.yml` or a Doppler `dev` config). Rollout note: tokens issued before the change carry `iss` already, so live sessions are not logged out, unless `app.url` differs between issue and check (UNVERIFIED for production).
- [ ] A token with a valid signature but another issuer is refused. — *not started*
- [ ] The local stack starts without the production `JWT_SECRET` and `LICENCE_SIGNING_KEY`. — *not started*

### XORD-087 — The owner's price edit is silently reverted for an item priced by a category- or restaurant-wide size group

**Found:** 2026-12-13, real-use audit on the local Docker stack, reproduced in the dashboard as the owner. **Type:** bug (money, menu). **Severity:** P1, proposed. **Build:** working tree on `feat/floor-sections-timers` (`baacf5a6`). **Record:** `docs/testing/reports/2026-12-13-real-use-audit.md`, S2-1.

- **Module:** `apps/xorder-cloud/apps/web/src/pages/dashboard/ItemForm.vue:51` (`variantGroup` sees only `form.option_groups`, the item's own links), `apps/api/app/Services/VariantPricingService.php:30-46` (`syncItem` also applies `autoGroups` linked through `option_group_category` or restaurant-wide), `Dashboard\MenuItemController::update` (lines 116-138).
- **Steps:** tenant `mahsoub-restaurnt`, item 12 (Mint Lemonade, category 4; category 4 linked to the size group "حجم المشروب": صغير 0.00, وسط 5.00, كبير 10.00). Open the item: the form says it has no option groups and the price is editable. Set 15 and save.
- **Actual:** `PUT /api/dashboard/items/12` answers 200 and the form says it saved; the stored price stays 0.00. The audit log shows `price 0.00 → 15` then `15.00 → 0.00` in the same save, both credited to the owner. The public menu sells the small size at 0.00.
- **Expected:** the form shows the inherited size group and locks the price as it does for an item's own sizes, or the API refuses the price with a 422 that says a size group sets it. Owner decision: which (or both).
- **Related data, not code:** the 0 / 5 / 10 size prices look like surcharges typed into a field that holds absolute prices.
- [ ] An owner cannot save a price that a size group will overwrite without being told. — *not started*

### XORD-088 … XORD-097 — smaller findings from the 2026-12-13 real-use audit

**Found:** 2026-12-13, using the local Docker stack as diner (mobile 375 px and desktop), owner and Super Admin, in Arabic first. **Build:** working tree on `feat/floor-sections-timers` (`baacf5a6`), including the uncommitted UI polish of the same day. Evidence for each is in `docs/testing/reports/2026-12-13-real-use-audit.md` (the audit ID is given). **Status of all: proposed, not started.** Not filed: tenant data on the local stack (drinks at 0.00 with wrong photos, empty `description_ar`, shift #1 and ORD-4 open since 24 Nov).

| ID | Audit | Title | Type | Sev (proposed) | Module |
|---|---|---|---|---|---|
| XORD-088 | S4-1 | The "needs confirmation" card counts orders already accepted (1 → 2 after accepting ORD-13; the pending tab shows 0) | Bug (wrong figure) | P2 | Cloud dashboard / home and Orders |
| XORD-089 | S4-2 | The diner's confirmation shows "ORD-13 :رقم الطلب" (order reference not isolated in RTL) | UI / RTL | P3 | Diner menu / order success |
| XORD-090 | S4-3 | Checkout gives no message for an invalid phone number; the send button only looks faded (`CartDrawer.vue:85-106`) | UX bug | P2 | Diner menu / checkout |
| XORD-091 | S4-4 | Arabic audit log shows English filter categories, entry descriptions and dates | Localization | P3 | Super Admin / audit log |
| XORD-092 | S4-5 | An order placed through system ordering is stored with `source: whatsapp` and audited as a WhatsApp order | Bug (order record) | P2 | Cloud orders / diner menu |
| XORD-093 | S4-6 | Order ages shown as raw minutes ("10560 د") | UI | P3 | Cloud dashboard / Orders |
| XORD-094 | S5-1 | At 1280 px in RTL, the Orders row actions and the Items availability column are cut off | UI / RTL | P3 | Cloud dashboard / tables |
| XORD-095 | S5-2 | Menu category tabs highlight the wrong section (two at once on mobile; Arabic stays on Sweets over Drinks) | UI bug | P3 | Diner menu / category tabs |
| XORD-096 | S5-3 | Restaurant name truncated in the mobile menu header with room to spare | UI | P3 | Diner menu / header |
| XORD-097 | S5-4 | The public menu is requested twice when the page opens | Performance | P3 | Diner menu |

- [ ] XORD-088 — *not started*
- [ ] XORD-089 — *not started*
- [ ] XORD-090 — *not started*
- [ ] XORD-091 — *not started*
- [ ] XORD-092 — *not started*
- [ ] XORD-093 — *not started*
- [ ] XORD-094 — *not started*
- [ ] XORD-095 — *not started*
- [ ] XORD-096 — *not started*
- [ ] XORD-097 — *not started*

### XORD-098 … XORD-101 — found re-pairing ELMENZLAWY's cloud till on the local stack (2026-12-14)

**Found:** 2026-12-14, closing ELMENZLAWY's 4 Dec shift and testing a POS PIN change from the dashboard, on the local Docker stack (`xorder-doppler`) and the cloud till run with `flutter run -d macos` from `feat/floor-sections-timers` (`baacf5a6` plus the uncommitted work). **Status of all: proposed, not started.**

- **XORD-098 (P1, bug, POS cloud sync).** `CloudSync._refreshBootstrap` (`apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/cloud_sync.dart`) catches every exception from `BootstrapSeeder.seed` and returns false with no log and nothing on screen; the seed is one transaction, so nothing of the bundle is applied. Seen: the till fetched config 17, then 18, every 20 s and then backed off, while its status bar said "تمت المزامنة · 0 في الانتظار". A PIN set on the platform (and any menu, staff, price or tax change) never reached the till; the cashier only saw "wrong PIN". The exception, read with a temporary print (since removed): `SqliteException(1): no such column: default_language … UPDATE pos_businesses SET default_language = ?1` from `BootstrapSeeder._seedIdentity`. **Expected:** a failed apply is logged and shown (the badge must not say synced while the till runs on an old bundle), and the dashboard can see a till stuck on an old config version.
- **XORD-099 (P2, cause UNVERIFIED).** That till's SQLite file had migration 68 recorded but no `pos_businesses.default_language` column, although `sqliteUpgrades[68]` adds it. Migrations 67 and 68 are uncommitted; most likely an earlier draft used number 68 for something else and this till recorded it then. Not proven: the old file was moved aside, not opened (`~/Library/Containers/io.xorder.pos.cloud/Data/Library/Application Support/io.xorder.pos.cloud.bak-2026-12-14`). **Expected:** migration numbers are fixed once any till has run them; consider checking the column, not only the recorded version.
- **XORD-100 (P3, localization).** Dashboard → Settings → POS devices → revoke: the confirm dialog's red confirm button and white cancel button both read "إلغاء". **Expected:** the confirm button says what it does (for example "إلغاء الجهاز" or "سحب الجهاز").
- **XORD-101 (P3, localization).** POS setup wizard, step 3 (device), with the licence seat taken: "This plan covers 1 terminal(s) and 1 are already in use. Revoke a terminal you no longer use, or raise the plan, then try again" is shown in English inside the Arabic wizard (platform message passed through). **Expected:** Arabic, from the till's strings or the platform's `lang/ar`.

- [ ] XORD-098 — *fixed in the working tree on 2026-12-14, uncommitted; master box open: the dashboard still cannot see a stuck till.*
  - [x] A pass whose heartbeat names a newer version and whose apply fails (exception, refused reply, unparseable bundle or a seeder that declines) reports the till as behind and notifies the screen. — `apps/xorder_pos_cloud/test/data/cloud_sync_behind_test.dart` "a bundle the till cannot apply is reported, not called synced", "a seeder that declines the bundle counts as behind too" (SQLite and PostgreSQL)
  - [x] It stays behind through a pass that cannot reach the platform, and clears when an apply lands or the platform says the till is current. — same file, "stays reported while the platform cannot be reached", "clears itself when the next apply lands", "clears itself when the platform says the till is current". Mutation check: with `_behind = !reseeded` replaced by `_behind = false`, 4 of the 7 tests failed.
  - [x] The sync pill says "Settings not updated" / "لم تُحدَّث الإعدادات" in warning colours, never "synced", while behind; offline still wins. — `packages/shared_module/test/core/sync_pill_test.dart` "does not call a till behind the platform synced", "offline still wins over behind", "says every state in Arabic"; wiring `apps/xorder_pos_cloud/test/app/platform_bundle_behind_test.dart`
  - [x] The failure is written to the console with its reason, and without the statement's values (PIN hashes). — `cloud_sync_behind_test.dart` "the log line keeps the statement and drops its values"
  - [ ] The dashboard can see a till stuck on an old config version. — *not started*: needs a heartbeat field and a platform change (a new POS-BE item)
  - **Change:** `CloudSync` (`apps/xorder_pos_cloud/lib/data/cloud/cloud_sync.dart`) keeps a sticky "behind" flag, logs each failed apply (`sync ✗ bundle vN not applied: …`) and takes an optional `seedBundle` for tests; `SyncOutcome.behindPlatform` (`shared_module/lib/domain/models/sync_outcome.dart`); `platformBundleBehindProvider` set in `applySyncOutcome` (`lib/app/providers.dart`); `SyncPill.behindPlatform` and the string `syncSettingsNotApplied` (EN/AR). `SyncOutcome.settled` deliberately unchanged: an apply that fails the same way each time does not move the till to the 30-minute cadence; a sale, the lock screen and "Sync now" still retry.
- [ ] XORD-099 — *not started*
- [ ] XORD-100 — *not started*
- [ ] XORD-101 — *not started*

### XORD-102 … XORD-132 — real-user E2E on the cloud plan (2026-12-14)

**Found:** 2026-12-14 by two testers playing experienced operators on the local Docker stack (`xorder-doppler`, throwaway keys during the test, prd keys restored and checked after), `feat/floor-sections-timers` (`baacf5a6` plus the uncommitted tree). The cloud side was walked in the browser and through `/api/pos/*` and the waiter wire with curl. The POS side used the running locked cloud till (no sale driven), a probe against the real `TicketEngine`, test runs and code reading. **Record (steps, evidence, file:line for each):** `docs/testing/reports/2026-12-14-real-user-e2e.md`. **Status of all: proposed, not started.** Severities are proposed.

- **XORD-102 (P1, POS):** `addTender` accepts a non-cash tender above the amount due and shows change (engine probe: 171.00 total, card 1000 → change 829.00). The ledger trims the card row, so the drawer is short. **Expected:** non-cash tenders capped at the amount due; change only from cash.
- **XORD-103 (P1, POS):** a line or order % discount keeps the amount fixed when applied; lowering the quantity can take the bill to 0.00. **Expected:** re-price and re-check the limit on every change.
- **XORD-104 (P2, POS):** `PosUiState.online` is always true, so the pill never says offline.
- **XORD-105 (P2, POS):** table settle goes to the platform first; offline the guest cannot pay. **Expected:** take payment, queue the settle.
- **XORD-106 (P2, POS):** a crash between the platform settle and the local order write leaves no till order or receipt, and nothing prompts a retry.
- **XORD-107 (P2, POS):** a 0.00 bill cannot be closed (zero tender refused).
- **XORD-108 (P2, enhancement, POS):** there is no kitchen ticket, station routing or void/change slip.
- **XORD-109 (P1, POS):** refund by amount is offered on cloud tills but held forever as `REFUND_HAS_NO_LINES`.
- **XORD-110 (P2, POS):** held sales are not listed and cannot be released; there is no last-synced time.
- **XORD-111 (P2, POS):** removals before payment write no event and need no reason.
- **XORD-112 (P3, POS waiter):** a second tap during an in-flight add is dropped silently.
- **XORD-113 (P3, enhancement, POS):** a barcode scan does not add the item; there is no quantity keypad.
- **XORD-114 (P3, POS):** the floor is polled every 5 s app-wide (756 requests in about 2 h 10 min while locked).
- **XORD-115 (P3, POS):** a cash-up shortage needs no reason; open tickets do not block close.
- **XORD-116 (P3, POS):** an Arabic reprint prints English item names.
- **XORD-117 (P3, POS):** the PIN keypad is mirrored in Arabic.
- **XORD-118 (P3, POS):** a failed menu download says "no licence".
- **XORD-119 (P1, cloud):** a WhatsApp-mode table-QR order is stored with no table and visit, and the table was settled without it (ORD-15).
- **XORD-120 (P1, cloud):** `PosShiftService::actor()` returns null without `acting_user_id`, which skips the capability check for shift open and close and cash movements. A future `occurred_at` is accepted, and the device's `acting_user_id` is trusted for void and settle. This is the documented §006 v1 relaxation (`apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:180`), so it is an owner decision to revisit. Related: XORD-080.
- **XORD-121 (P1, cloud):** `RestaurantForm.vue` derives features from the plan, so an unchanged save removed `pos`, `purchasing`, `whatsapp_ordering` and `customer_tracking`, unaudited. Reproduced on one tenant.
- **XORD-122 (P1, cloud, release blocker):** the menu build references `Icon-*.css` but does not emit it, so `BillRequestButton` is not rendered. The trigger is the untracked `apps/menu/src/components/Icon.vue`. Reproduced by a scratch `vite build` of the working tree.
- **XORD-123 (P2, cloud):** there is no shift list for the owner, and no warning for long-open shifts.
- **XORD-124 (P2, cloud):** onboarding pre-ticks Cloud mode and issues a licence that the review step does not mention.
- **XORD-125 (P2, cloud):** reports count unpaid orders, use different bases, and group by order-language name.
- **XORD-126 (P2, cloud):** platform table settle needs the exact sum; there is no tendered amount or change.
- **XORD-127 (P3, cloud):** dashboard occupancy differs from `/api/pos/floor`; visits over 240 min lose their timer.
- **XORD-128 (P3, cloud):** the floor payloads carry no seated time.
- **XORD-129 (P3, cloud):** the `/r/{slug}/t/{token}` fallback has no route.
- **XORD-130 (P3, cloud):** plan feature edits do not propagate to subscribers.
- **XORD-131 (P3, cloud):** `WaiterCheckService` stores modifiers as `en` only.
- **XORD-132 (P3, cloud):** a waiter round is audited as "Customer".

**Live till session, 2026-12-14 (same day; cloud till terminal 4, owner signed in, local stack):**

- **XORD-119 — investigated 2026-12-14, needs an owner decision:** in WhatsApp mode a table-QR order is PENDING until staff accept it, and `Public\PublicOrderController.php:120-126` deliberately links no table session or visit while pending; accepting (`Dashboard\OrderController::decide`) only moves PENDING to NEW. Options: (a) table-QR orders skip PENDING even in WhatsApp mode; (b) stamp the table and visit while pending, join the bill on accept, and refuse settle while one is still pending; (c) offer no table ordering in WhatsApp mode and stop telling the diner they are at the table. **Owner decision 2026-12-14: (b)** — the order is linked to the table while it waits, joins the bill when staff accept it, and the table cannot be settled while an order is still waiting (the cashier sees why).
- **XORD-102 platform half — checked 2026-12-14:** the platform already refuses any tender above the amount due (`PosOrderService.php:140`, `:348`; `PosTableCheckService.php:190`); the till sends only the applied amount (`platform_settling_orders.dart:104-108`), so the 1000 never reached it. Pinned by `tests/Feature/Pos/PosNonCashTenderCapTest.php` (8 passed on unchanged code). The defect is the till's alone.
- **XORD-139 (P3, cloud):** `PosOrderService::resolveOrder` answers a payment against another tenant's order with 422 "Unknown POS order", not 404 as `BACKEND_TO_POS.md:651` promises; the answer is the same as for an unknown id, so nothing leaks. Left as is because a deployed till may depend on it.
- **XORD-133 (P1, POS):** on the cloud till no refund can be completed. The refund sheet (`features/refund/presentation/refund_sheet.dart` `_issue`) requires a reason code (`ReasonPicker.isSatisfied`, `ReasonRequirement.required`), but the till offers no refund reasons, so no picker appears; a typed note does not satisfy it and the sheet answers "اذكر سبب الاسترجاع." The field is labelled "ملاحظة" (note). Steps: Orders (F7) → MAIN-2026-000006 → استرجاع → by amount 10 → type a note → Refund. Root cause (investigated, confirmed by code path): `SetupController._seedLocalDefaults` returns when `adminDatabasePassword` is empty (`setup_controller.dart:2217`), and a file-based cloud till never sets it, so `cloudDefaultsSeeder` never runs and no reason lists exist. Report: `docs/harness/investigations/XORD-133-cloud-till-no-refund-reasons.md`. Blocks re-testing XORD-109.
- **XORD-134 (P2, POS):** shift close shows the expected drawer (1,785.46) above the counted box before counting, and after closing shows "مخفي حتى تُتم الجرد" with dots. The blind count is the wrong way round.
- **XORD-135 (P3, POS):** the till opens on the table map and "بيع جديد" returns there; a takeaway or counter sale needs a table opened first and then switched to تيك أواي. Slows cafés and food trucks.
- **XORD-136 (P3, POS):** a dine-in bill of 715.01 has no cash rounding; ask the owner whether cash totals should round.
- **XORD-137 (P3, POS):** the owner (RESTAURANT_ADMIN, `role_id` null) is shown as "المنزلاوي · بلا دور".
- **XORD-138 (P3, POS):** on the receipt dialog the disabled no-printer button renders as an empty box (label not visible on the light slip).
- **Live confirmations:** XORD-102 (card 1000 on 778.85 accepted; receipt prints change 221.15; the platform stored `order_payments.amount_minor` 77885 only; the shift's expected cash ignores the change, so the close showed −221.15), XORD-103 (10 → 1 left −525.00 on 105.00, total 0.00), XORD-107 (0.00 cannot be collected: "أدخل مبلغاً أكبر من صفر"), XORD-108 ("round sent to kitchen" with no printer or KDS), XORD-111 (cancel says it will not be recorded anywhere), XORD-115 (variance note optional; platform wrote "No cashier note"), XORD-116 (history shows "Soft drink"), XORD-117 (PIN pad 3-2-1; the payment keypad is 7-8-9). Sales on 2026-12-14 are booked to business day 2026-12-13 because that day was never closed.

- [ ] XORD-102 — *not started*
- [ ] XORD-103 — *not started*
- [ ] XORD-104 — *not started*
- [ ] XORD-105 — *not started*
- [ ] XORD-106 — *not started*
- [ ] XORD-107 — *not started*
- [ ] XORD-108 — *not started*
- [ ] XORD-109 — *not started*
- [ ] XORD-110 — *not started*
- [ ] XORD-111 — *not started*
- [ ] XORD-112 — *not started*
- [ ] XORD-113 — *not started*
- [ ] XORD-114 — *not started*
- [ ] XORD-115 — *not started*
- [ ] XORD-116 — *not started*
- [ ] XORD-117 — *not started*
- [ ] XORD-118 — *not started*
- [ ] XORD-119 — *not started*
- [ ] XORD-120 — *not started*
- [x] XORD-121 — fixed 2026-12-14 (uncommitted). Root cause: `Admin\RestaurantController.php:115` re-synced plan entitlements on every update (and `Admin\SubscriptionController.php:23` on every renewal), writing `false` for every feature the plan lacks. Now re-synced only when `subscription_plan` changes, and `PlanEntitlementService::sync()` audits `restaurant.features_changed` (plan, added, removed). Proof: `tests/Feature/Admin/RestaurantSaveKeepsFeaturesTest.php`, 4 tests failing before, passing after; re-run 2026-12-14 with `PosNonCashTenderCapTest`, `PlanEntitlementTest`, `RestaurantFeatureTest`: 28 passed. Full API suite with a throwaway `APP_KEY`: 1412 passed. Residual: `RestaurantForm.vue` still derives its preview and ordering-mode options from the plan (not changed). Side effect: an edited plan's features no longer reach a restaurant on re-save (the XORD-130 path); only a plan change or `restaurants:sync-entitlements` does that.
- [x] XORD-122 — fixed 2026-12-14 (uncommitted). Root cause: the `inlineEntryCss` plugin in `apps/menu/vite.config.js` inlined and deleted every stylesheet `index.html` links, including the shared `Icon-*.css` chunk that lazy components still fetch; the 404 fails the `BillRequestButton` import. Now a sheet still referenced by a chunk is kept on disk. Proof: `pnpm --filter @xorder/menu build`, then `node docs/testing/reports/2026-12-14-check-dist-refs.mjs apps/menu/dist`: "checked 107 references in 25 files / all referenced chunks exist" (before the fix it reported `MISSING: Icon-CVu5O0tH.css`). Not seen in a browser.
- [ ] XORD-123 — *not started*
- [ ] XORD-124 — *not started*
- [ ] XORD-125 — *not started*
- [ ] XORD-126 — *not started*
- [ ] XORD-127 — *not started*
- [ ] XORD-128 — *not started*
- [ ] XORD-129 — *not started*
- [ ] XORD-130 — *not started*
- [ ] XORD-131 — *not started*
- [ ] XORD-132 — *not started*
- [ ] XORD-133 — *not started*
- [ ] XORD-134 — *not started*
- [ ] XORD-135 — *not started*
- [ ] XORD-136 — *not started*
- [ ] XORD-137 — *not started*
- [ ] XORD-138 — *not started*
- [ ] XORD-139 — *not started*

### XORD-085 — The pager QR test fails in CI: it does not pin the menu port

**Found:** 2026-12-02, running the cloud suite in Docker on the `xorder-doppler` stack's production image. **Type:** bug (test isolation; blocks the deploy). **Severity:** P1 (CI gate). **Build:** `main` since `9aec07d4` (guest paging).

- **Module:** `apps/xorder-cloud/apps/api/tests/Feature/PagerQrTest.php`, `test_the_owner_gets_the_standing_qr_for_the_join_page`.
- **Actual:** the test sets `platform.menu_domain` and `menu_secure` but not `menu_port`. CI copies `.env.example` to `.env` (`.github/workflows/cloud-deploy.yml`), whose `MENU_PORT` puts `:8100` in the join URL, so the test expects `https://demo.xorder.io/menu/p` and gets `https://demo.xorder.io:8100/menu/p`. Passes on a machine with no `.env`, which is why the local suite never showed it. CI has not run since 2026-11-18, before this test existed, so the next push to `main` would fail its test gate.
- **Fix (2026-12-02, uncommitted):** the test also pins `platform.menu_port => null`. Test only; the app's URL building is unchanged.
- [x] The pager QR test passes with CI's `.env`. — **verified 2026-12-02** in Docker (image built on `xorder-app`, `.env.example` copied as CI does): `artisan test tests/Feature` 1301 passed; full suite 1400 OK; locally `PagerQrTest` passes too.

### XORD-084 — A till sale left unpaid on a seated table becomes a second open order of the visit

**Found:** 2026-12-02, while fixing XORD-081, by reading; not reproduced through the till. **Type:** bug (order integrity, money). **Severity:** P2. **Status:** fixed 2026-12-02 (option 1), uncommitted. **Build:** working tree on `feat/floor-sections-timers`.

- **Module:** cloud `PosOrderService::store` (`apps/xorder-cloud/apps/api/app/Services/PosOrderService.php`, the `table_visit_id` assignment and `completeIfSettled`), read by `WaiterCheckService::currentOrder`, `PosTableCheckService::settle`/`void` and `TableVisitService::finish`.
- **Actual:** a sale posted to `/api/pos/orders` with a `table_id` whose table has an open visit is linked to that visit. It is created `NEW` and only becomes `COMPLETED` when its payments cover the server's total. If they do not (no payments, or the server priced it higher than the till did), it stays `NEW` on the visit. Every table-check path treats "the visit's `NEW` orders" as the running bill: the check shows the lowest id, void cancels all of them (a partly paid sale included), and closing the visit completes all of them.
- **After XORD-081:** settle refuses such a visit (`multiple_open_orders`) instead of completing the second order unpaid, so the table cannot be settled until it is voided or the stray order is dealt with. Fails safe for money, but the cashier is stuck.
- **Expected:** a till sale is not part of a table's running bill. UNVERIFIED: whether any shipped till posts a table sale that is not fully paid, and whether production holds such rows.
- **Plan:** `docs/testing/reports/2026-12-02-xord-084-till-sale-on-visit-plan.md` (2026-12-02; the owner chose option 1: only a fully paid till sale is linked to the visit).
- **Fix (owner approved option 1, 2026-12-02, uncommitted):** `PosOrderService::store` links a till sale to the open visit only once it is `COMPLETED` (paid in full); an open till sale keeps its `table_id` but no `table_visit_id`. `PosTableCheckService::settle` refuses (`nothing_to_settle`) a visit whose only open order carries a till key (rows linked before the fix). Trade-offs: an unpaid till sale at a seated table is no longer cleared by voiding or closing the table; staff complete or cancel it from the dashboard. Existing linked rows are not repaired: where such a sale is a visit's only open order, settle and the dashboard both refuse it, so the table can only be voided (cancelling the sale with its payment) or closed (completing it unpaid).
- [x] An underpaid till sale on a seated table does not block or join the table's settle. — **verified 2026-12-02** by `PosTableChecksTest::test_an_underpaid_till_sale_at_a_seated_table_is_not_the_tables_bill` (failed first: sale linked to the visit), with `test_voiding_a_table_leaves_an_unpaid_till_sale_open`, `test_a_diners_qr_round_after_an_unpaid_till_sale_lands_on_the_visits_own_order`, `test_settle_refuses_a_visit_whose_only_open_order_is_a_till_sale` and `test_an_unpaid_till_sale_at_a_seated_table_can_be_completed_from_the_dashboard` (complete and cancel), each failed first; SQLite only, not run on a till or PostgreSQL

### XORD-083 — A diner's QR total has no tax or service, but the till's bill for the same table adds them

**Found:** 2026-12-02, while fixing XORD-073, by reading. **Type:** product gap (money shown to the guest). **Severity:** P2, proposed. **Build:** working tree on `feat/floor-sections-timers`.

- **Module:** diner menu pricing (`apps/xorder-cloud/apps/api/app/Services/DinerOrderPricing.php:34`, "Tax, service and discounts are not applied") and the table check (`WaiterCheckService::priced`, which runs every round through `PosPricingEngine` with the branch's tax rules and charges).
- **Actual:** at a branch with an exclusive tax or a service charge, a diner who orders 50.00 by QR sees 50.00; the waiter's and the till's check for that table shows 50.00 plus tax and service, and that is what is settled. The order's `total` on the dashboard is the diner figure until the table is settled.
- **Expected:** owner decision: show tax and service on the diner menu for table orders, or state on the diner's screen that the bill is finalised at the table.
- UNVERIFIED on a running system; no test (the fixtures have no tax rule).
- [ ] The diner's screen and the till's bill agree, or the diner is told they will differ. — *not started*

### XORD-073 … XORD-082 — filed from the 2026-12-02 production-readiness review

**Found:** 2026-12-02, by reading (four read-only reviewers, each Blocker/High re-read in source unless marked), none reproduced on a running system. **Build:** working tree on `feat/floor-sections-timers` (`1977033a`). Steps, evidence (file:line), expected behaviour and fixes for each are in `docs/testing/reports/2026-12-01-pos-waiter-release-readiness.md`, section "2026-12-02", which is the record for these ten. **Status (2026-12-13):** 073, 074, 077, 078, 080 and 081 fixed (boxes below); 075, 076, 079 and 082 not started.

| ID | Title | Type | Sev (proposed) | Module |
|---|---|---|---|---|
| XORD-073 | A table settles short after a diner's QR round (settle reads a stale `total_minor`); a QR-only table cannot be settled | Bug (money) | P1 | Cloud table checks |
| XORD-074 | A table seated over 4 hours reads as free and its unpaid order is marked completed | Bug (money, order state) | P1 | Cloud table visits |
| XORD-075 | A till on a different build than the branch database fails with a raw SQL error (renames 62, 64; no schema-version check; migration 64 has no lock timeout) | Bug (upgrade safety) | P1 | POS offline / migrations |
| XORD-076 | Per-item size prices: a sale from a till that predates the feature is refused or accepted underpaid | Release-order risk (money) | P1 | Cloud pricing / POS bundle (POS-BE-037, not in the contract ledger) |
| XORD-077 | Deleting a branch silently deletes its shifts, cash movements, refunds and invoice counter | Bug (money record) | P1 | Cloud dashboard / branches (class of XORD-043) |
| XORD-078 | Reordering tables fails: `t.restaurant_id` left behind by the rename to `business_id` | Bug | P2 | POS back office / floor |
| XORD-079 | Migration 67's table may have no grant after an in-place upgrade (menu would not load) — UNVERIFIED | Upgrade risk | P1 until checked | POS offline |
| XORD-080 | Table void and ops accept an inactive user's id as `acting_user_id` | Bug (authorization) | P1 | Cloud table checks |
| XORD-081 | Table idempotency keys are not bound to the table or visit; duplicate ids in one batch lose a round silently; settle pays only the first open order | Bug (order integrity) | P1 | Cloud table checks |
| XORD-082 | Tills, waiters and diners behind one address share one rate-limit bucket and can lock waiter sign-in out | Bug (availability) | P2 | Cloud routes |

- [x] XORD-073: a QR round after a waiter round settles for the full amount. — **fixed and verified 2026-12-02, uncommitted**: settle prices the bill under the lock (`WaiterCheckService::refreshOrderTotals`, called from `PosTableCheckService::settle`); a QR round bumps the visit's `check_version` (`PublicOrderController::store`). `PosTableChecksTest::test_a_qr_round_after_a_waiter_round_is_part_of_what_the_till_settles` and `::test_a_table_with_only_qr_rounds_can_be_settled` failed first, then passed; mutation-checked (trusting the stored total, and dropping the bump, each fail them). The QR path does **not** rewrite the order's money fields (smaller than planned: it would change stored totals at QR-only venues); they are written at settle
- [x] XORD-074: a table open for more than the limit with a sent round still has to be settled. — **fixed and verified 2026-12-02, uncommitted** (owner: option 1, narrowed): `TableVisitService::isStale` is the one rule, used by `activeForTable` and by the check read. The clock never closes a visit with a staff draft or a staff-sent round; where the restaurant has `pos`, nor one with diner QR rounds. A QR-only restaurant without a till keeps today's behaviour (the existing `OrderTableAssociationTest::test_new_scan_after_visit_ttl_starts_a_fresh_order` still passes), because there the limit is what stops the next party joining a forgotten bill. Tests: `PosTableChecksTest::test_a_table_with_a_bill_is_never_closed_by_the_clock`, `::test_a_table_with_only_a_staff_draft_is_never_closed_by_the_clock`, `::test_where_there_is_a_till_a_qr_only_bill_is_not_closed_by_the_clock_either`, `::test_an_old_visit_with_nothing_ordered_is_still_closed_by_the_clock`; mutation-checked. Cloud suite 1381 passed (SQLite; PostgreSQL locks reviewed by reading only). Orders the clock already completed unpaid are not repaired
- [ ] XORD-075: a till on an older or newer build than the database shows "update this till" and takes no sale. — *not started*
- [ ] XORD-076: a till without the feature cannot produce a refused sale. — *not started*
- [x] XORD-077: a branch with shifts, cash movements, refunds or orders cannot be deleted (409). — **fixed and verified 2026-12-02, uncommitted** (owner: option 1): `BranchController::destroy` also refuses (`409`, `branch_has_sales`) a branch with any order, POS shift, cash movement, refund, invoice counter or till; the dashboard shows the server's reason. `Pos/BranchDeleteGuardTest`: 6 guard tests failed first (200, branch deleted), each condition removed in turn is caught by its own test; an untraded branch still deletes and another tenant's is still 404 (both passed before and after). Cloud suite 1400 passed on SQLite. Not checked in a browser; PostgreSQL not run (no migration). Plan: `docs/testing/reports/2026-12-02-xord-077-branch-delete-plan.md`.
- [x] XORD-078: tables reorder on PostgreSQL. — **fixed and verified 2026-12-02, uncommitted**: `postgres_catalog_admin_repository.dart` (`t.business_id`); `test/data/postgres_catalog_admin_test.dart` "XORD-078: tables are put in the order the owner dragged them" failed first with `column t.restaurant_id does not exist`, then passed (suite 59 passed on PostgreSQL)
- [ ] XORD-079: an upgraded offline till loads its menu. — *not started*
- [x] XORD-080: an inactive user's id is refused. — **fixed and verified 2026-12-02, uncommitted**: `PosTableCheckService::actor` filters `status = ACTIVE`; `PosTableChecksTest::test_a_suspended_users_id_authorises_nothing_at_a_table` failed first (void answered 200), then passed (cloud suite 1375 passed, SQLite)
- [x] XORD-081: a replayed key on another table is refused; duplicate ids in a batch are a validation error. — **fixed and verified 2026-12-02, uncommitted**: `PosTableCheckService::settle` answers a replay only for this table's own settled order (`table_id` and `pos_meta.via = table_settle`), else `422 VALIDATION_FAILED`; `::opsSeen` refuses an op key logged for another table; `TableCheckController::ops` validates `ops.*.client_op_id` as `distinct`; the unique-violation catch answers `duplicate` only when every key of the batch is now logged on this table. Tests in `PosTableChecksTest`: `test_a_settle_key_already_used_on_another_table_is_refused_not_a_replay`, `test_a_settle_key_of_a_plain_till_sale_does_not_pass_for_a_settled_table`, `test_an_op_key_already_used_on_another_table_is_refused_not_a_duplicate`, `test_two_ops_with_one_id_in_a_batch_are_refused_not_answered_duplicate`; each failed first (200 instead of 422), then passed; the two halves of the settle rule mutation-checked. The catch's partial-overlap branch has no test (needs two concurrent requests) and PostgreSQL was not run
- [x] XORD-081: settle never completes a second open order unpaid. — **fixed and verified 2026-12-02, uncommitted**: a visit with more than one `NEW` order is refused (`REFUSED`, reason `multiple_open_orders`, additive to POS-BE-034); `PosTableChecksTest::test_settle_refuses_a_visit_with_more_than_one_open_order` failed first (201), then passed. The second order is seeded directly in the test. How such a visit arises and what should happen to it: XORD-084
- [ ] XORD-082: polling from one address does not block waiter sign-in. — *not started*

### XORD-072 — Cloud waiter sign-in: a colleague's lockout is cleared by any sign-in, and a right PIN without `pos.operate` is told apart

**Found:** 2026-12-02, while fixing XORD-068 (same weakness on the platform), found by reading, not reproduced. **Type:** bug (security, internet-facing). **Severity:** P1, proposed. **Build:** working tree on `feat/floor-sections-timers` (`1977033a`).

- **Module:** cloud waiter wire, `apps/xorder-cloud/apps/api/app/Http/Controllers/PosWaiter/AuthController.php` (`signIn`, `MAX_FAILURES = 5`, `LOCKOUT_SECONDS = 60`).
- **Actual:** failures are counted per device, or per IP for a new phone, never per username; a correct sign-in clears the count (`RateLimiter::clear`); the lockout is a flat 60 s. A correct PIN for a user without `pos.operate` answers `403 NOT_PERMITTED`, unlike a wrong PIN (`401 PIN_WRONG`), and is not counted. Anybody with the restaurant's slug can reach this endpoint.
- **Expected:** as XORD-068 on the till: per-username counts too, cleared only by that username's own sign-in, growing lockouts, one answer for both refusals.
- **Owner decision needed before fixing:** on a public endpoint, per-username lockouts let anyone who knows a username lock that waiter out (denial of service). Options: per-username lockout with a short cap (as the till: 15 min), or slower growth plus an alert on the dashboard.
- [ ] Interleaving a correct sign-in does not reset the failures counted against another username. — *not started*
- [ ] A correct PIN for a user without `pos.operate` gets the same answer as a wrong PIN. — *not started*

### XORD-071 — Cloud till: after a restart offline, voiding a table succeeds locally while the platform keeps the visit open

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, M3), found by reading, not reproduced. **Type:** bug (order integrity, cloud mode). **Severity:** P2, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted POS-BE-034 tree.

- **Module:** POS cloud till, shared tables (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`, `voidTable`).
- **Steps:** a table with sent rounds on the platform; go offline and queue an edit on it; restart the till while still offline; void the table.
- **Actual:** the queue is on disk but the platform checks (`_known`, `:169`) are memory-only, so `voidTable` sees no known check and takes the "never on the platform" branch (`:226-236`). It drops the queue, records no waste and reports success. The platform visit stays open and comes back on reconnect. The same state shows only the queued lines on the offline floor (`_view` with no base, `:581-638`).
- **Expected:** a table whose queue was made against a platform version (`baseVersion > 0`) is refused offline, as the void's own documentation says.
- [ ] Voiding a table after an offline restart is refused while the platform has the visit. — *not started*

### XORD-070 — Cloud till: a table whose replay is refused with 401/403 blocks every other table's offline queue

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, M2), found by reading, not reproduced. **Type:** bug (offline replay). **Severity:** P2, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted POS-BE-034 tree.

- **Module:** POS cloud till, shared tables (`platform_parked_store.dart`, `_retryable` `:564-572`, `_flushAll` `:502`).
- **Steps:** queue offline edits on T1 as a waiter, then remove that waiter's `pos.operate` on the platform; queue offline edits on T2…T9; reconnect.
- **Actual:** T1's replay gets `403 POS_CAPABILITY_MISSING` (`PosTableCheckService.php:366`). Every 401/403 counts as "try later", and `_flushAll` stops at the first table that cannot flush, so T2…T9 never replay. The floor only says "N changes waiting".
- **Expected:** a table that cannot replay does not hold the others back, and a permanent 403 is surfaced to the cashier instead of being retried forever.
- **Related:** each queued table keeps the first editor as `acting_user_id` for all its edits (`platform_ops_queue.dart:14`, `_enqueue` `putIfAbsent`), which is wrong attribution and makes this more likely (report M4).
- [ ] One table refused with 403 on replay does not stop the other tables' queues. — *not started*

### XORD-069 — Cloud till: a lost reply makes later edits to a queued line vanish or come back

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, M1), found by reading, not reproduced. **Type:** bug (order integrity, offline replay). **Severity:** P2, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted POS-BE-034 tree.

- **Module:** POS cloud till, shared tables (`platform_parked_store.dart` `save` `:430-433`, `_enqueue` `:451-497`); `packages/shared_module/lib/data/cloud/cloud_api.dart:352-353`.
- **Steps:** add a line on a table; the platform applies it but the reply is lost (for example a receive timeout); change that line's quantity or remove it; reconnect.
- **Actual:** any `DioException`, including a timeout after the server applied the batch, is treated as "offline", so the same ops are queued with the same `client_op_id`. The later edit is folded into the queued `add`. On replay the server answers that `add` as `duplicate` (`PosTableCheckService.php:65-72`) and ignores the new quantity. A removed line stays on the platform, and if the first batch held a `send` it was cooked.
- **Expected:** edits made after an unconfirmed batch are sent as their own ops against the platform's line, not folded into an `add` the platform may already have.
- [ ] After a lost reply, a later quantity change or removal reaches the platform. — *not started*

### XORD-068 — Waiter link: the PIN lockout is cleared by any successful sign-in

**Fixed 2026-12-02 (till side), uncommitted.** `packages/xorder_waiter_link/lib/src/server.dart`: failures counted per username, per device/address and till-wide (ceiling 20); each lockout in a row doubles from 1 minute up to 15; a sign-in clears only its own username's count; a right PIN without `operate` answers `PIN_WRONG` and counts. Same policy as the till's `AttemptLimiter`. The **cloud** waiter sign-in has the same weakness: XORD-072.

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H7), found by reading, not reproduced. **Type:** bug (security). **Severity:** P1, proposed. **Build:** `1977033a` (committed code, since `ba8913da`).

- **Module:** waiter handheld link served by the till (`packages/xorder_waiter_link/lib/src/server.dart`).
- **Steps:** from a registered handheld, try 4 wrong PINs for the manager's username, then sign in correctly as yourself; repeat.
- **Actual:** failures are counted per device or IP, never per username (`:185`); a success clears the count (`:205`); the lockout is a flat minute and then the count starts again (`:290-302`). Nothing ever locks, so a 4-digit PIN can be found in about 2,500 cycles. The right PIN from a user without `operate` answers `notPermitted` instead of `wrongPin` and is not counted (`:199-203`), which confirms the PIN.
- **Expected:** failures are counted per username as well as per device/IP, with a till-wide ceiling; only a success for that username clears its count; both refusals give one answer.
- [x] Interleaving a correct sign-in does not reset the failures counted against another username. — **verified 2026-12-02** by `packages/xorder_waiter_link/test/waiter_link_test.dart` "signing in as yourself between guesses does not reset a colleague's count (XORD-068)" (mutation-checked: clearing every count on success fails it)
- [x] A correct PIN for a user without `operate` gets the same refusal as a wrong PIN. — **verified 2026-12-02** by the same file, "someone who may not ring up orders cannot use a handheld, and is told only \"wrong PIN\"" and "the right PIN of a person without operate counts as a failure"

### XORD-143 — Cloud till: voiding one sent line on a platform table is not sent to the platform

**Found:** 2026-12-15, by reading the code during XORD-065; **not reproduced**. **Type:** bug (money and order integrity, cloud mode). **Severity:** P1, proposed. **Build:** `feat/floor-sections-timers` `baacf5a6` + uncommitted work.

- **Module:** POS cloud tables (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`: `save` → `_diff` emits only `guests`, `add`, `qty`, `remove`, `send`; `_lineFrom` never sets `voided`). The line void flow (`line_void_dialog.dart`) is not gated for cloud tables.
- **Steps:** on a cloud till, open a platform table with a sent round; void one sent line; let the table refresh or settle.
- **Expected (by reading):** the void is lost on the next platform read and the guest is charged for the line, or settle is refused on a total mismatch. UNVERIFIED which; the platform has no single-line void op (`WaiterCheckService.php` ops).
- **Needs:** an owner decision: block single-line voids on cloud tables until the platform has an op, or add a platform op (a contract change; next free `POS-BE` id, after the one reserved for guest-paging Stage 2).
- [ ] Voiding one sent line on a cloud table is recorded on the platform, or refused with a message. — *not started*

### XORD-144 — Cloud till adds inclusive VAT on top of prices that already hold it

**Reported by:** the owner, 2026-12-27 (screenshot of two held sales, MAIN-2026-000001/000002, "422 VALIDATION_FAILED"). **Steps:** dashboard Settings › Taxes & Fees, set VAT 14% to inclusive (done 01:38 UTC); on the cloud till ring a takeaway sale and pay it. **Actual:** the till added 14% on top (1,595.00 + 223.30 = 1,818.30, took 1,818.30); the platform priced it at 1,595.00 and refused: "Payments total 181830, which exceeds the order total of 159500". The customer is overcharged and the sale never reaches the platform. **Expected:** the till charges 1,595.00 with 195.88 VAT extracted, as the platform does. **Root cause:** `POST /api/pos/bootstrap` sends `money.tax_rules[].mode` (`PosBootstrapService.php:119-123`); `MoneyConfigCodec.toTaxConfig` read only `money['tax_mode']`, which only the offline back office writes, and fell back to exclusive. Exclusive rules were unaffected, which is why earlier sales went through.

- [x] The platform's inclusive rule decodes as inclusive. — *`packages/shared_module/test/data/money_config_codec_test.dart` "the platform's inclusive rule is read as inclusive"; fails on the old codec (mutation run 2026-12-27)*
- [x] The refused sale reprices to the platform's 1,595.00. — *same file, "the refused takeaway sale now totals what the platform priced it at"; fails on the old codec*
- [x] An exclusive rule, a rule with no mode and the offline back office's `tax_mode` keep their behaviour; an unknown mode is exclusive. — *same file, four tests*
- [ ] Seen on a real till. — *2026-12-27 by computer use on the local stack: MAIN-2026-000007, 15.00 with 1.84 VAT inside, platform 201 PAID, `totals_mismatch: false`. Not a test run, so not ticked*
- Open: the two sales already held carry payments of 1,818.30 and 535.80 against platform totals of 1,595.00 and 470.00; retrying cannot succeed. Owner decision needed (void and re-ring, or refund the difference).

### XORD-145 — Held-sync list drops the platform's reason

**Reported by:** the owner, 2026-12-27 (same screenshot). **Actual:** a refused upload kept `"<status> <code> <message>"` only; the platform's `details.errors` were thrown away, so a 422 read "the request is invalid" and the cause needed the debug network log. **Expected:** the reason the platform gave is on the held item. **Fix:** `CloudReply.reasons` (reads `details.errors` or a bare `errors`; lists or strings; blanks skipped) and `CloudReply.refusal` (status, code, message and reasons joined, capped at 1,000 characters), used by every `last_error` the drain and `platform_settling_orders` write.

- [x] The reasons are read and joined; a reply without them reads as before; a long one is capped. — *`apps/xorder_pos_cloud/test/data/outbox_drain_test.dart` group `CloudReply`, four tests*
- [x] A refused sale is held with the platform's reason. — *same file, "a sale the platform refuses is held with the platform's reason" (runs on SQLite: 40 passed)*

### XORD-067 — Editing a line note drops free-option allowance and combo, and is allowed on sent lines

**Fixed, uncommitted.** 2026-12-02: `setLineNote` keeps `includedAllowance` and `combo`, and refuses sent lines (`WrongStageForAct`). 2026-12-15, with XORD-065: it changes one line by its id, so of two *draft* lines of the same item with different notes only the chosen one changes.

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H6), found by reading, not reproduced. **Type:** bug (money). **Severity:** P1, proposed. **Build:** `1977033a` (committed code).

- **Module:** POS ticket engine (`packages/shared_module/lib/domain/services/ticket_engine.dart:802-829`, `setLineNote`).
- **Steps:** add an item with included free options, or a combo; add or change its note.
- **Actual:** the line is rebuilt with a new `TicketLine(...)` that leaves out `includedAllowance` (default zero, `ticket.dart:189`) and `combo` (`ticket.dart:214`). Free options start charging (`ticket.dart:263-272`) and the combo loses its components. There is no stage check, so it also changes sent lines and every line with the same item and options.
- **Expected:** a note edit changes the note only, on draft lines only, on the one line chosen.
- UNVERIFIED: that the waiter handheld reaches this on sent lines (`till_waiter_backend.dart:415-416`, `WaiterSetNote`).
- [x] Changing the note keeps the line's price, allowance and combo. — **verified 2026-12-02** by `test/domain/modifier_economics_test.dart` "a note (XORD-067)" and `test/domain/combo_test.dart` "XORD-067: a note on a combo…" (mutation-checked)
- [x] A sent line's note cannot be changed. — **verified 2026-12-02** by `test/domain/modifier_economics_test.dart` "a sent line's note cannot be changed" (mutation-checked)
- [x] Of two draft lines of the same item, a note change touches only the chosen one. — **verified 2026-12-15** by `packages/shared_module/test/domain/line_identity_test.dart` "two drafts of one dish with different notes › a note change touches one line", and through the waiter link by `test/features/waiter_link/till_waiter_backend_test.dart` "an op that names the id changes that line and not its twin"

### XORD-066 — Cloud drain closes a shift on the platform before that shift's remaining orders are sent

**Fixed on the till 2026-12-02, uncommitted** (see the checkbox below for what is and is not proven).

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H5), found by reading, not reproduced. **Type:** bug (shift and cash integrity, cloud mode). **Severity:** P1, proposed. **Build:** `1977033a` (committed code).

- **Module:** POS cloud sync (`apps/xorder_pos_cloud/lib/data/cloud/outbox_drain.dart:305-321`, `passLimit = 25` at `:53`).
- **Steps:** offline for a few hours with more than 25 sales; close the shift; reconnect.
- **Actual:** one pass sends customers, shift opens, at most 25 orders, cash movements/refunds, then the shift close, whatever is still queued. The platform attributes an order only to an **open** shift (`PosOrderService.php:523-533`), so the orders sent after the close find no shift and the platform's shift totals and expected cash are wrong.
- **Expected:** a shift's close is sent only after all of that shift's orders and cash movements are delivered.
- UNVERIFIED: that those orders are accepted with no shift and never re-sent, and that cash movements are refused with `SHIFT_NOT_OPEN`.
- [ ] With more than 25 sales queued, the platform's shift includes every sale. — **fixed on the till 2026-12-02, uncommitted**: the close waits until every sale, cash movement, refund and the opening of that shift are delivered (`outbox_drain.dart` `_shiftCloseWaiting`). Proven on the till side by `apps/xorder_pos_cloud/test/data/shift_close_drain_test.dart` "XORD-066…" (PostgreSQL and SQLite, mutation-checked): 26 sales, the first pass sends 25 and holds the close, the second sends the last sale then the close. **Not ticked:** the platform's shift totals were not checked against a real platform. A sale **held for a person** does not hold the close (owner decision: otherwise the shift stays open on the platform until somebody finds that sale)

### XORD-065 — Voiding one sent line voids every same-item line from other rounds

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H4), found by reading, not reproduced. **Type:** bug (money and order integrity). **Severity:** P1, proposed. **Build:** `1977033a` (committed code).

- **Module:** POS ticket engine (`packages/shared_module/lib/domain/services/ticket_engine.dart:471-474`, `voidLine`).
- **Steps:** send 2 burgers in round 1 and 1 burger in round 2 (same options); void the round-2 burger.
- **Actual:** all 3 are voided. The line key is only product id and option ids (`ticket.dart:239-244`), rounds are kept as separate lines (`ticket_engine.dart:498-512`), and the void marks every line with the key. The guest is not charged for food they ate, and waste is recorded for 3.
- **Expected:** only the chosen line is voided.
- UNVERIFIED: the same root cause in `cancelLine` (`:406-414`, a draft cancel refused because a sent twin is found first) and in line discounts keyed by `lineKey` (`ticket.dart:722-724`).
**Fixed 2026-12-15, uncommitted** (owner's go 2026-12-15; plan and as-built: `docs/testing/reports/2026-12-02-xord-065-line-identity-plan.md`). Each `TicketLine` has an `id`; every act on one line (void, cancel, quantity, note, price, discount) names it; void events and discounts carry `lineId`; settlement links rows by line id; parked tickets keep the ids (older payloads get `legacy-<position>`); cloud-table lines take `p:<platform key>`; the waiter wire adds `id`/`line_id` (additive). The UNVERIFIED items above held: `cancelLine` and line discounts had the same root cause, and so did settlement (`_insertLines` keyed rows by line key, last round wins).

- [x] Voiding one of two same-item sent lines voids only that one. — **verified 2026-12-15** by `packages/shared_module/test/domain/line_identity_test.dart` "voiding one round of a dish (XORD-065)" (3 tests; does not compile on the old code, which has no line id)
- [x] The void event and a line discount are written against their own line row. — **verified 2026-12-15** by `packages/shared_module/test/data/postgres_integration_test.dart` "a void and a discount on two rounds of one dish land on their own rows", on local PostgreSQL 16 and on SQLite (`POS_TEST_ENGINE=sqlite`); mutation-checked: with the old key lookup it fails (`Expected: <2> Actual: <1>`, the discount on round 2's row)
- [x] A line discount, price override, cancel and quantity change touch only the chosen line. — **verified 2026-12-15** by `line_identity_test.dart` groups "pricing one round of a dish" and "two drafts of one dish with different notes"
- Residual: a reprint matches stored discounts to lines by key for its merge rule only (`receipt_data.dart`, reprint path); an undiscounted twin round prints as its own row. Amounts unaffected.
- Not covered here: a single-line void on a **cloud** table never reaches the platform at all — XORD-143.

### XORD-064 — Force reset: the hard reset is reachable without a PIN after an unchecked soft reset, or from the wizard button

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H3), found by reading, not reproduced. **Type:** bug (security). **Severity:** P1, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted force-reset gate change.

- **Module:** POS force reset (`packages/shared_module/lib/features/setup/presentation/force_reset_dialog.dart`), `TerminalReset` (`lib/app/providers.dart`), setup wizard (`setup_wizard.dart:147`, `hard_reset_dialog.dart:20-28`).
- **Steps:** mid-shift, with unsent sales, make the database unreachable; press Cmd+Shift+R and do the ordinary reset (allowed with no PIN, `force_reset_dialog.dart:206-212`); press Cmd+Shift+R again and tick the hard reset. Or press the wizard's hard reset button.
- **Actual:** after the ordinary reset the till counts as not set up, so nobody is asked (`:46-57`). The unconfigured repositories report no open shift and nothing unsent (`unconfigured_repositories.dart:89,384`), so no refusal applies (`:94-100`) and the hard reset runs. The wizard button runs `runHard()` with no sign-in and no checks. The licence, device token and machine identity are erased with an open shift and unsent sales in the database.
- **Expected:** the hard reset needs a checked PIN, and refuses while a shift is open or sales are unsent, whichever route reaches it.
- UNVERIFIED: whether the unsent sales can still be sent after the identity is renewed.
- [x] An ordinary reset done without a PIN cannot be followed by a hard reset without one. — **verified 2026-12-02** by `packages/shared_module/test/features/force_reset_gate_test.dart` "unreachable, soft-reset, then the hard reset is refused" (18 passed; fix is the uncommitted 2026-11-29 work)
- [x] The wizard's hard reset applies the same checks. — **verified 2026-12-02** by the same file, "the wizard's own hard-reset button is refused while held"

### XORD-063 — Cloud till: one refused op, or more than 50 queued ops, drops a table's whole offline queue, sent rounds included

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H2), found by reading, not reproduced. **Type:** bug (order integrity, offline replay). **Severity:** P1, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted POS-BE-034 tree.

- **Module:** POS cloud till, shared tables (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`, `_flush` `:512-552`); platform `TableCheckController.php:53` (`ops` `max:50`).
- **Steps:** offline, ring up more than 50 adds, quantity changes and sends on one table; reconnect. Or queue an edit to a line another device then removes.
- **Actual:** the whole queue goes in one request. More than 50 ops gets `422 VALIDATION_FAILED`, which is not retryable, so every queued op for the table, sent rounds included, is dropped (`:543-552`). Any other permanent refusal drops the whole batch the same way. The floor shows only "N changes could not be applied", with no table or items named.
- **Expected:** the queue is sent in batches the platform accepts; one refused op does not discard the others; the cashier is told which table and items were not applied.
- [ ] A table with more than 50 queued ops replays them all. — *not started*
- [ ] One refused op on replay leaves the table's other queued ops applied. — *not started*

### XORD-062 — Cloud till: an offline round replays onto a new visit after the table was paid or voided elsewhere

**Found:** 2026-11-29, code review (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`, H1), found by reading the till and the platform, not reproduced. **Type:** bug (money and order integrity, offline replay). **Severity:** P1, proposed. **Build:** `feat/floor-sections-timers` `1977033a` + uncommitted POS-BE-034 tree.

- **Module:** POS cloud till, shared tables (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:524-531`); platform `WaiterCheckService.php:130-137`.
- **Steps:** cloud till offline; ring up a round (adds and send) on T4; meanwhile settle or void T4 from a waiter or another till (and optionally seat new guests there); reconnect.
- **Actual:** the replay gets `409 CHECK_CHANGED`. The till takes the version from the reply and sends the same ops again. For a closed visit the platform reports version 0, and at version 0 it opens a new visit. The round lands on a new visit, on the new guests' bill or on a phantom open table, and the kitchen cooks it.
- **Expected:** a replay whose table moved to another visit is not applied; the cashier is told and decides.
- [ ] A queued round is not applied after its visit was settled or voided elsewhere. — *not started*
- **Decision (owner, 2026-11-29):** a round queued on a table that was **free** when the till rang it joins whatever party is seated there by the time it replays (rounds only append; both devices are taken to be serving the same party). Only a queue made on a visit that has since closed is refused. As built in the working tree (`platform_parked_store_test.dart:269`).

### XORD-061 — Adding a menu item fails silently when the plan's item limit is reached

**Found:** 2026-11-27, support case for a cloud restaurant (`docs/support/co-coffee/2026-11-27-price-update/`, `ux-notes.md` items 1 and 2). **Type:** bug (no feedback on a refused action) plus requested enhancement (show usage against the plan). **Severity:** P2, proposed (a paying or trial client cannot add an item and is not told why).

- **Module:** cloud dashboard, Menu, "Add item" form (`apps/web/src/pages/dashboard/ItemForm.vue`); API `POST dashboard/items` (`MenuItemController::store`, `PlanLimitService::itemLimitReached`).
- **Steps:** on a restaurant whose plan has an item cap, open Menu, Add item, fill category, Arabic and English name and price, press Save.
- **Actual:** the request returns HTTP 422 and the page shows nothing: no message, no error, the form stays as it was. Observed five times on one tenant (browser network log: `POST /api/dashboard/items` 422). The 422 body, read on a sixth attempt by hooking the page's requests, is `{"message":"باقتك تسمح بحد أقصى 150 صنفاً. قم بالترقية لإضافة المزيد."}` ("Your plan allows up to 150 menu items. Upgrade to add more."), i.e. `xorder.messages.plan_limit_items`. The cause is the plan's 150-item cap; the page never displayed that message.
- **Expected:** the server's message is shown on the form (and for any other 422); the items page shows items used against the plan's limit before the owner reaches it.
- **Retried 2026-11-27 later the same day:** the message now says the plan allows **200** items (the limit had been raised from 150) and the create is still refused, so `MenuItem::count()` is at least 200; the dashboard card says 253, and the items page lists only 149. The page and the limit check count different things. UNVERIFIED which.
- **Related, not filed separately:** the dashboard card reported 253 items while the items page reported 149 (26 hidden); the cause was not found. UNVERIFIED which of them `MenuItem::count()` matches.
- [ ] A refused create shows the server's message in the Arabic and English interface. — *not started*
- [ ] The items page shows "used of limit" for a plan with an item cap. — *not started*

### XORD-059 — "Try again" after a failed database open leaves the sale screen broken

**Found:** 2026-11-07, manual re-test (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`, F5). **Type:** bug. **Severity:** P3, proposed.

- **Steps:** start a till build whose schema is newer than its database (or any boot whose first database read fails) → "تعذّر على الكاشير فتح قاعدة بياناته"; fix the cause (here: run the migration); press "حاول مرة أخرى"; sign in; open a sale.
- **Actual:** the start screen comes back, but the sale screen shows the original error ("relation pos_businesses does not exist") until the app is restarted.
- **Expected:** "try again" clears every failure cached by the first attempt (UNVERIFIED which provider holds it; likely the catalogue).
- [ ] After "try again" succeeds, the sale screen opens without a restart. — *not started*

### XORD-058 — A cloud till prints its own invoice number, not the one the cloud gives the sale

**Found:** 2026-11-07, owner comparing a till receipt with the local dashboard (manual test, `docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`). **Type:** bug (invoice integrity, cloud mode). **Severity:** P2, proposed.

- **Module:** POS cloud mode, receipt numbering (POS-BE-008: the server assigns the authoritative number).
- **Steps:** cloud till on `demo` branch 8, which already had 7 POS sales on the cloud; ring up and pay 5 sales.
- **Actual:** the receipts print `BR8-2026-000001` … `000005` as "رقم الطلب"; the cloud numbers the same sales `BR8-2026-000008` … `000012` (till outbox `server_invoice_number`). The paper a customer holds names a number the dashboard never shows; two tills on one branch would each start at 1 and print the same numbers. History and reprints on the till do use the server number once known (`postgres_order_history_repository.dart`, `coalesce(server_invoice_number, invoice_number)`).
- **Expected:** in cloud mode the first print shows the number the cloud will use, or prints PROVISIONAL with the till's local reference marked as such (`receipt_document.dart` already has the PROVISIONAL path for a sale with no number); the dashboard shows the same number the reprint does.
- UNVERIFIED: whether the local `invoice_number` is meant to be shown in cloud mode at all; behaviour with two tills.
- **Decision (owner, 2026-11-07):** the cloud's number is the invoice number; a cloud till's first print says PROVISIONAL.
- **Fix (branch `fix/xord-058-provisional-receipt`, `db3c2cd`, on top of `refactor/business-naming`, not pushed):** `PostgresOrdersRepository.submit` returns, on a cloud till, the platform's `server_invoice_number` (from `pos_outbox`) or null — and null is the receipt's existing PROVISIONAL path (`receipt_document.dart`); an offline till returns its own number as before. The till's local sequence still numbers the row. Voids are unchanged (the platform does not number them). This is what `SubmitOrderResult.invoiceNumber`'s own documentation already said.
- [x] A cloud till's printed receipt and the dashboard name a sale by the same number (or the receipt says provisional). — *`provisional_invoice_test` (3) passed, both cloud cases fail with the fix removed (mutation run); PostgreSQL pass 1244 passed; manual: receipt "مبدئية", cloud order 122 `BR8-2026-000013`, till history shows the cloud numbers (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`). The dashboard does not show invoice numbers at all yet (dashboard-order-receipt-parity).*
- **Follow-up (2026-11-07, commit `9f3d850`, merged into POS `development` `3052a53` on 2026-11-08):** the open receipt looks for the platform's number after every sync pass that delivered something and swaps it in (time kept, note becomes "synced"); a cloud till's history lists an unnumbered sale as PROVISIONAL / مبدئية in the row and the detail header. Offline tills unchanged.
- [x] The open receipt shows the platform's number once the drain brings it back. — *`receipt_platform_number_test` (3) passed; fails with the listener removed (mutation run); `provisional_invoice_test` "the open receipt finds the platform's number once it is back" (PostgreSQL) passed.*
- [x] Before delivery, a cloud till's history shows the sale as provisional, not its local number; an offline till shows its own number. — *`order_history_test` "a cloud till lists a sale the platform has not numbered as provisional" and "an offline till lists its own number" passed, the first fails with the label removed (mutation run); `provisional_invoice_test` "history says whether the platform has numbered a sale" (PostgreSQL) passed, fails with the flag forced (mutation run).*

### XORD-054 — Setup blames table rights when the admin cannot create the till's database user

**Found:** 2026-11-07, manual test of a cloud till against the local Docker cloud (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`), POS debug build `effdffb` on macOS, Claude driving the app. **Type:** bug (wrong message). **Severity:** P3.

- **Module:** POS setup wizard, step "جارٍ التجهيز" (local database).
- **Steps:** cloud till; enter a till database user that does not exist yet (`pos_till_cloudtest`) and an admin account without CREATEROLE (`pos_admin`, CREATEDB only); press "استخدم قاعدة البيانات هذه".
- **Actual:** "the server accepted `pos_admin` but refused: it has no permission to create tables in `xorder_cloudtest_db`… not a password problem". The database was owned by `pos_admin`, which could create tables (`has_schema_privilege(... 'CREATE') = t`). Creating the role by hand as a superuser made the same press succeed.
- **Expected:** the message names the real cause (the admin account cannot create the till's database user) and what to do (use an existing till user, or an admin with CREATEROLE).
- UNVERIFIED: which SQL statement failed (the wizard does not log it); the classification code that chose the message.
- [ ] Setup with an admin that lacks CREATEROLE and a new till user says the user cannot be created. — *not started*

### XORD-055 — A cashier added in the dashboard cannot sign in on a till until the next sync (up to 4 hours)

**Found:** 2026-11-07, manual test of a cloud till against the local Docker cloud (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`), POS debug build `effdffb` on macOS, Claude driving the app. **Type:** product question / UX. **Severity:** P3.

- **Module:** cloud staff and PINs → POS bootstrap (`PosConfigVersion`, `CloudSync`, `SyncSchedule`).
- **Steps:** add a cashier with a PIN on the cloud (the PIN path bumps `pos_config_version`); try to sign in on an already-running cloud till.
- **Actual:** "wrong username or PIN" until the till's next pass; idle passes are every 4 hours (owner decision 2026-09-27, `lib/data/cloud/cloud_sync.dart` `SyncSchedule.idle`). Restarting the app did not re-bootstrap; pressing the sync pill did, within 5 s.
- **Expected (proposal):** the dashboard says tills pick the change up on their next sync and how to get it now, or the till checks sooner after a staff change. Owner decision needed; the 4-hour rule is intentional.
- [ ] Decided: how fast a staff change must reach a running till. — *open*

### XORD-056 — The setup shortcut did not open the wizard on the welcome screen

**Found:** 2026-11-07, manual test of a cloud till against the local Docker cloud (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`), POS debug build `effdffb` on macOS, Claude driving the app. **Type:** bug, UNVERIFIED. **Severity:** P3.

- **Module:** POS welcome screen (`lib/features/setup/presentation/welcome_screen.dart`, `CallbackShortcuts` for Ctrl⇧S and ⌘⇧S).
- **Steps:** unconfigured till; click the window; press ⌘⇧S, then Ctrl⇧S.
- **Actual:** nothing; 12 taps on the logo opened setup.
- **Expected:** either shortcut opens setup.
- UNVERIFIED: the key presses were synthetic (computer control); a real keyboard may work. Needs a person to press the keys.
- [ ] A person confirms ⌘⇧S opens setup on macOS. — *not started*

### XORD-057 — A branch with no code gets an invented one on the till

**Found:** 2026-11-07, manual test of a cloud till against the local Docker cloud (`docs/testing/reports/2026-11-07-manual-pos-cloud-till-local.md`), POS debug build `effdffb` on macOS, Claude driving the app. **Type:** data / setup. **Severity:** P4.

- **Steps:** register a till on a cloud branch whose `code` is empty (local `demo` branch 8).
- **Actual:** registration succeeds; receipts are numbered `BR8-2026-000001`.
- **Expected:** a branch has a code before a till can register on it, or the dashboard asks for one; the till's fallback stays as a safety net.
- [ ] Registering a till on a branch without a code is refused or asks for one. — *not started*

Also seen (no id): the till's status bar shows a cloud cashier as "بلا دور" (no role); the till holds their permissions directly, so nothing is blocked.

---

### XORD-047 — The diner menu's line prices are trusted from the phone

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** bug (security, money), found by reading the source; **not exploited on production**. **Severity:** P1, proposed. **Status:** fixed on branch `fix/xord-047-server-priced-diner-orders` (`6e27fcd`, cloud repo, 2026-11-07), **not pushed, not deployed**.

- **Cause (from source):** `PublicOrderController::store` adds up the `line_total` each line submits; lines carry no item or option ids to price against (`apps/xorder-cloud/apps/api/app/Http/Controllers/PublicOrderController.php`, the total computation; the menu computes `line_total` on the phone, `apps/menu/src/App.vue:343`; `MenuItemPublicResource` sends no option ids).
- **Actual:** a modified request can set any price, including zero.
- **Expected:** the server prices every line from item and option ids (owner decision D2 in `docs/features/pos-incoming-cloud-orders/FEATURE.md`; stage S1 of its TECHNICAL.md).
- **Fix:** `App\Services\DinerOrderPricing` prices each line from `kind` + `menu_item_id`/`combo_id` + `option_ids` against `PublicMenuService::loadMenu()` (the menu the diner was shown), with the menu's arithmetic (`useCart.calculateLinePrice`: sale price; size replaces; add-on adds list price; combo base + extra), in minor units; names and labels from the menu in the diner's `lang`. Refused with 422 before any write: no ids ("please refresh", owner decision A5), another restaurant's item, unavailable, deleted, inactive-category or off-hours item, unavailable or foreign option, wrong choice count. `order_items` rows get `menu_item_id`, `unit_price_minor`, `line_total_minor`, `price_source = server`. Public menu adds option and combo-choice `id` (additive). Menu SPA sends the ids and `lang`; in system-only mode a refused order shows the server's reason and gives the basket back (it used to show success regardless). Tax, service and discounts still not applied to diner orders (unchanged).
- [x] A diner order with a tampered `line_total` is charged the server's price. — *`DinerOrderPricingTest::test_a_tampered_price_is_charged_at_the_menu_price` (cloud, SQLite); with pricing removed it and two more fail (mutation run)*
- [x] An unknown, foreign, unavailable or hidden item or option is refused and nothing is written. — *`DinerOrderPricingTest` (5 refusal tests)*
- **Checks run (worktree of the cloud repo, 2026-11-07):** the 9 suites that post orders, 70 passed before and after; `DinerOrderPricingTest` 9 passed; full suite `php -d memory_limit=2G vendor/bin/phpunit` **1157 passed** (with a throwaway `APP_KEY`, the worktree has no `.env`); `pnpm --filter @xorder/menu build` succeeds. **Not done:** the menu in a browser (the local Docker stack runs the main checkout, not this branch); PostgreSQL (tests are SQLite); merging with the other session's uncommitted guest-paging edits to the same `store()` method (a small manual merge); `/release-check` before any push.
- **Rollout:** a release day for every restaurant: a diner whose menu tab is older than the release is told to refresh once (A5).

### XORD-048 — Order details do not show the table

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** enhancement. **Severity:** P3.

- **Steps:** diner orders from T3's QR; admin opens Orders → ORD-61.
- **Actual:** list and details sheet show type "داخل المكان" but not "T3"; only the live board ties the order to its table.
- **Expected:** the table label shows in the list row and the details sheet.
- **Widened 2026-11-07 (owner: "this should be same as cashier recipet"):** the details sheet carries what the till's receipt carried. Spec: `docs/features/dashboard-order-receipt-parity/FEATURE.md`.
- **Status:** committed `c2191fb` and merged into cloud `development` 2026-11-08, **not pushed**.
- [x] The order API gives the table label on the list row and on the details request. — `tests/Feature/Pos/OrderReceiptSheetTest.php` (`test_a_till_sale_shows_what_its_receipt_carried`, `test_the_list_is_unchanged_and_the_sheet_keeps_every_list_key`)
- [x] The details request returns the receipt's facts from the stored order: invoice number, till, cashier, table and area, subtotal, discount, service, VAT, total, refunded and each payment; a diner order returns none of the till's fields; another business's order is 404; staff without order access are refused; every list key is unchanged. — `OrderReceiptSheetTest` (5 tests)
- [ ] The list row and the sheet show them on screen, in Arabic and English. — built (`pnpm --filter @xorder/web build`) and looked at in the built-in browser against a stubbed API (till sale and diner order, both languages); not an automated check, and not against a real API

### XORD-049 — Table orders have no Complete action on the Orders page, and no hint why

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** UX. **Severity:** P3.

- **Cause:** by design, `OrdersView.vue` `advanceActions` returns `[]` when `table_visit_id` is set; a table order completes when its visit is closed on the live board.
- **Actual:** staff on the Orders page see no action and no pointer to the live board.
- **Expected:** a short note with a link to the Live board.
- [ ] A table order on the Orders page says where it is completed. — *not started*

### XORD-050 — Dining areas are reachable only through Settings

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** UX. **Severity:** P3.

- **Actual:** the Tables page says "أنشئ منطقة جلوس أولاً" and disables Create; the sidebar has no Dining areas entry (`/admin/dining-areas` redirects to `/admin/settings/dining-areas`). Whether the hint is a link: UNVERIFIED.
- **Expected:** the hint links to the dining areas page.
- [ ] The Tables page's empty-area hint opens dining areas in one click. — *not started*

### XORD-051 — Diner menu category pill out of sync after scrolling back up

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** bug. **Severity:** P3. Seen once; not reproduced.

- **Actual:** after scrolling back to the top, "أطباق رئيسية" stayed highlighted while Drinks was on screen.
- **Expected:** the highlighted pill follows the visible category.
- [ ] Scrolling to the top highlights the first category. — *not started*

### XORD-052 — "؟T3": RTL punctuation in the table-service sheet

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** cosmetic. **Severity:** P4.

- **Actual:** "كيف نقدر نساعدك في الطاولة T3؟" renders with the question mark before T3.
- **Expected:** the Latin table label is isolated (`<bdi>` or U+2068/U+2069) so the mark stays at the end.
- [ ] The question renders "… الطاولة T3؟". — *not started; needs a person to look*

### XORD-053 — The diner's Send order button looks disabled while it is enabled

**Found:** 2026-11-06, production scenario test (`docs/testing/reports/2026-11-06-scenario-table-order-production.md`), tenant `scenario-cafe`, Claude in the built-in browser. **Type:** cosmetic. **Severity:** P4. Cause UNVERIFIED.

- **Actual:** in round 1 "إرسال الطلب" was pale although `disabled=false` and the form was valid.
- **Expected:** enabled and disabled look different.
- [ ] The enabled Send button has its full colour. — *not started; needs a person to look*

---

### XORD-045 — A till can take payment from an outdated copy of a table's check

**Found:** 2026-11-06, while fixing XORD-044. **Type:** bug (money and order integrity), found by reading, not reproduced. **Severity:** P1, proposed. **Build:** xorder-pos `c67c754` plus the uncommitted XORD-044 fix. **Status:** fixed, uncommitted (2026-11-06, owner go "Yes, fix XORD-045").

- **Module:** POS payment of a seated ticket, multi-till sites.
- **Cause (from source):** payment settles the ticket the till holds in memory and then removes the parked row by transaction id (`lib/features/payment/payment_screen.dart:209`, `OpenTicketsController.settle` in `lib/app/providers.dart`). Nothing checks that the copy being paid is the table's current version. The XORD-044 fix guards saving a check, not paying for one.
- **Steps (expected to reproduce):** till A and till B both have T3's check (same ticket). A adds a round and parks. B, before its floor refreshes (up to 5 s), opens the older copy and takes payment.
- **Actual (expected):** the order is recorded with the older lines only. A's round is never charged, and the parked row is deleted, so A's round disappears from the floor.
- **Expected:** payment is refused, with "changed on another till", when the copy is older than the table's current version; the cashier reopens the table and pays the current check.
- **Fix:** `OrdersRepository.submit` takes `tableVersion` (the version of the parked check the till pays from, `OpenTicketsController.versionOf`). `PostgresOrdersRepository.submit` locks the table's parked row (`FOR UPDATE`) before numbering or writing anything: this ticket at another version, or a parked copy that is gone → `CheckChangedElsewhere`, nothing recorded; otherwise it deletes the parked row in the same transaction, so a round parked after the payment is refused instead of being deleted unseen. A ticket never parked, and a sale on a table holding a different ticket, are not refused. Replays of a recorded sale still return it (idempotency unchanged). The payment screen puts the tender back off and says "Table T12 was changed on another till, so this payment was not recorded…" (en and ar), and refreshes the floor.
- [x] Paying an outdated copy of a seated check is refused and nothing is recorded. — *`parked_tickets_schema_test` group "paying it": "an outdated copy is refused and nothing is recorded", "a check voided or moved on another till is not paid" (both fail with the checks removed, mutation run); also "a round parked after the payment is refused, not lost", "paying the same sale again replays it", "a ticket rung up and paid without parking is not refused"; screen: `payment_check_changed_test`*
- UNVERIFIED: a payment repeated after another till already took the money for the same ticket returns the first order (the replay rule), so the second cashier is not warned that they collected twice. Not changed; a separate question.

### XORD-046 — Two tills can overwrite the same held (no-table) ticket

**Found:** 2026-11-06, while fixing XORD-044. **Type:** bug (order integrity), found by reading. **Severity:** P2, proposed. **Status:** fixed, uncommitted (2026-11-06, owner go "Yes, fix XORD-046").

- **Cause (from source):** held tickets are shown to every till on the branch, and saving one is still a plain upsert on its transaction id with no version (`lib/data/postgres/postgres_parked_tickets.dart`, `save`, the `tableId == null` branch).
- **Steps (expected):** both tills resume the same held takeaway; each adds an item and parks.
- **Actual (expected):** the second park replaces the first, and its item is lost.
- **Expected:** the same compare-and-swap as a table's check.
- **Fix:** a held save is a compare-and-swap on the row's version (migration 63's column): insert only if no held row has that transaction id (`DO NOTHING`), update only at the version the till last saw, otherwise `ParkedTicketChanged`. The till keeps a version per held ticket (`OpenTicketsController._heldVersions`, filled at boot, on refresh and on each park) and pays a held ticket with it (`submit(parkedVersion:)`, the XORD-045 guard, now also for a held row). The refusal messages have a held wording ("This held ticket was changed on another till… open it again from Held"), English and Arabic. `tableVersion` was renamed `parkedVersion`.
- [x] Two tills cannot replace each other's copy of a held ticket. — *`parked_tickets_schema_test` group "two tills on one held ticket": "both read it; the second to save an old copy is refused", "a till that never saw it cannot park over it", "a held ticket paid or voided elsewhere is not brought back"; `floor_two_tills_test`: "two tills cannot overwrite the same held ticket (XORD-046)"; the first and last fail with the version condition removed (mutation run). Paying: "paying it" under the same group (3)*

---

### XORD-044 — A second till silently overwrites a table's open check

**Found:** 2026-11-06, while planning `waiter-app` (owner: log it and fix it first). **Type:** bug (order integrity), found by reading, not reproduced. **Severity:** P1, proposed. **Build:** xorder-pos `c67c754`. **Status:** fixed, uncommitted (2026-11-06).

- **Module:** POS floor and parked tickets, multi-till sites (two or more tills on one branch PostgreSQL, either deployment mode).
- **Cause (from source):**
  - Saving a seated ticket upserts on `(restaurant_id, table_id)` and replaces `client_transaction_id` and `payload`, with no version check and no row lock (`lib/data/postgres/postgres_parked_tickets.dart:85-105`).
  - Each till loads parked tickets once at start and then works from memory; there is no NOTIFY or polling for the floor (`lib/app/providers.dart:952-1006`; `lib/domain/services/floor_overlay.dart:5-9` says multi-till consistency is not handled).
- **Steps (expected to reproduce):** till A and till B open; A seats T3, adds and sends items, parks; B (whose floor still shows T3 free) seats T3, adds an item, parks.
- **Actual:** T3's stored check is now B's ticket only; A's lines, including food sent to the kitchen, are gone from the check. Neither till is warned.
- **Expected:** B sees T3 occupied (or is refused with "this table was changed on another till") and A's check is never replaced.
- UNVERIFIED: reproduced on a real two-till site; whether any site runs two tills on one branch today.
- [x] Two tills on one database cannot replace each other's check (version or lock refuses the stale save). — *`floor_two_tills_test`: "a till whose floor still shows the table free cannot replace its check", "a stale copy of the same check cannot overwrite a newer one"; `parked_tickets_schema_test` group "two tills on one table" (4); fails with the version condition removed (mutation run, 2 tests, re-run 2026-11-06 after the simplification)*
- [x] A till sees another till's seating change without a restart. — *`floor_two_tills_test`: "another till sees a seated table without a restart" (the 5 s refresh timer, no manual call)*
- **Fix (2026-11-06, owner go "Approve, fix XORD-044"), uncommitted:** POS migration 63 adds `pos_parked_tickets.version`; the save moves it on by one (no trigger: no restaurant runs an older till, owner 2026-11-06). A seated save is a compare-and-swap: insert only if the table is free, update only at the version this till last saw, otherwise `ParkedTicketChanged`, shown as "changed on another till" with the ticket kept on screen. Clearing a table deletes another ticket's row only at a known version. Tills re-read the floor every 5 s (poll, not `NOTIFY`). Stage WS1 of `docs/features/waiter-app/TECHNICAL.md`. Not checked on two real tills by a person. Follow-ups: XORD-045 (paying an outdated copy), XORD-046 (held tickets).

---

### XORD-042 — Delete offered for a revoked POS device that has sales history

**Reported by:** the owner, 2026-11-03, while asking Claude to delete the revoked front cashier device on `demo.xorder.io/admin/settings/devices`. **Type:** UI / UX enhancement, not a data bug. **Severity:** P3.

- **Steps:** Back Office › Settings › POS devices → a revoked device that once traded → Delete → confirm.
- **Actual:** `DELETE /api/dashboard/pos/terminals/{id}` answers 422 `TERMINAL_HAS_HISTORY`; the page shows the server's message under the generic title "Something went wrong". The button is offered for every revoked device, because the device list does not say whether a device has history.
- **Expected:** the server rule stays (owner decision 2026-09-05: delete only a revoked device that never traded, `PosProvisioningService::delete`). The page offers Delete only when the server would accept it, and otherwise says the record is kept because it has sales history.
- **Environment:** production tenant `demo`, Chrome, 2026-11-03. The device was not deleted.
- **Fix (2026-11-03, owner go "Yes, log and fix"):** both terminal lists carry `has_money_history`, computed in the list query by `PosProvisioningService::withMoneyHistory` from the same predicate `delete()` uses; the pages show Delete only without history, otherwise "Kept: has money history" ("محفوظ: له سجل مالي"). Plan and evidence: `docs/features/pos-terminal-delete-visibility/`.

- [x] The dashboard list says which terminals have money history: an order, a float, a close or a count yes; an empty open shift or nothing no. — *`PosProvisioningTest::test_the_terminal_list_says_which_terminals_have_money_history`; fails with the order clause removed (mutation run)*
- [x] The flag agrees with what delete answers. — *`PosProvisioningTest::test_the_flag_agrees_with_what_delete_answers`*
- [x] The Super Admin tenant list carries the same flag with no tenant context. — *`TenantCreationTest::test_the_tenant_terminal_list_says_which_terminals_have_money_history`*
- [x] One query for the page, not one per terminal; other terminal responses keep their shape. — *`test_the_flag_costs_the_same_queries_for_one_terminal_or_many`, `test_provisioning_response_does_not_carry_the_flag`*
- [ ] Delete hidden and the kept note shown, both pages, English and Arabic; a refused delete titled "Not deleted". — *web builds; no JS tests exist; not seen in a browser*
- [ ] PostgreSQL returns the flag correctly. — *read, not run: tests are SQLite*
- **Review (2026-11-03, independent code review):** no blockers. SQL, bindings, boolean cast, tenant isolation and both templates checked. Wording changed from "sales history" to "money history", because a float or a count with no sale also keeps a terminal.
- **Risk, owner decision needed:** `orders.pos_terminal_id` has no index (foreign key only, `2026_09_02_000600_add_pos_columns_to_orders_tables.php:41`), and `pos_shifts` has no index that starts with `pos_terminal_id`. On PostgreSQL each list view may scan `orders` once per never-traded terminal. Proposed: an additive index migration (not written). Production row counts UNVERIFIED.

### XORD-043 — Terminal delete can remove a shift's cash movements

**Found:** 2026-11-03, in the review of XORD-042. **Type:** bug (money record), not investigated. **Severity:** P2, proposed.

- `PosProvisioningService::delete` treats a shift as untraded when it has no float, no close and no count. It does not look at `pos_cash_movements`.
- `pos_cash_movements.pos_shift_id` cascades on delete (`2026_09_02_000900_create_pos_shifts_and_cash_movements_tables.php:53`), and shifts cascade with their terminal (`:27`).
- So a revoked terminal whose only shift has a pay-in or pay-out, with zero float and still open, would be deleted and take those movements with it.
- UNVERIFIED: whether the POS allows a cash movement on a zero-float open shift, and whether any such row exists.
- Decision needed: count cash movements as money history (changes the delete rule, so XORD-042's flag follows automatically through `shiftTraded`), or accept it.



### XORD-038 — Identical items from later rounds print as separate receipt lines

**Reported by:** the owner, 2026-10-28 (README XORDER-008, problem B). Root cause: `docs/harness/investigations/xorder-issues-readme-2026-10-28.md` section B2; plan and as-built: `docs/features/receipt-merge-rounds/`. Sent lines never merge on the ticket on purpose (the printed round and the bill must agree), and the receipt copied lines one for one. Decisions (2026-10-28): merge at presentation only; history detail, refunds and the cart keep every row; a line with a discount of its own is never merged; no round markers.

- [x] Mango Juice 1 + 1 + 2 over three rounds prints as one line, 4 for 200.00; the ticket keeps its three rows and rounds. — *`test/features/receipt_merge_test.dart` ("three rounds…", "the ticket keeps every round…"); 9 of 15 fail with the merge disabled (mutation run)*
- [x] The money figures and the sum of printed line totals are unchanged. — *same file ("the printed lines add up…")*
- [x] Not merged when the modifier, note, unit price or hand-set price differs, for a voided line, or for a line with its own discount; a same-price hand-set line merges and keeps its star. — *same file*
- [x] Same on the slip (English and Arabic) and on a reprint from the stored rows. — *same file ("the slip", "a reprint")*
- [ ] Seen on paper or the thermal-printer raster by a person. — *not seen*
- Side effects: the history detail still lists every row. A reprint cannot see a hand-set price directly; an equal unit price decides.

### XORD-041 — Dropdowns consistent (POS)

**Reported by:** the owner, 2026-10-28 (README XORDER-007). Survey and plan: `docs/features/dropdown-consistency/` (the investigation's "about 27" was a miscount: there are 10 POS dropdowns). Form dropdowns were bare Material dropdowns (underline, no frame, shorter) beside framed text fields; the filter dropdown existed in three identical copies. Decisions (2026-10-29): form dropdowns take the text-field look; the staff-row role cell stays; the web step waits until the POS result has been seen.

- [x] A form dropdown is as tall as the text field beside it, in English and Arabic. — *`test/core/pos_dropdown_field_test.dart` "is as tall as the text field beside it" (en, ar); fails with the padding forced to zero (mutation run)*
- [x] The value starts at the start edge and the arrow ends at the other, mirrored in Arabic; picking calls `onChanged`; disabled shows its hint; the inline setting is the compact frame. — *same file*
- [x] The three filter dropdowns are one widget with the same size, border and keys. — *`order_history_test`, `shift_history_panes_test`, `users_section_test` pass unchanged*
- [x] Existing dropdown call sites keep their keys and behaviour. — *`combos_ui_test` (category, option product), users and terminal tests pass unchanged*
- [ ] Looked at on screen, English and Arabic, at 1440×900 (staff editor role, combo category and option product, terminal timeout and shortcut, the three filter bars). — *not seen*
- [ ] Cloud web `<select>`s: one height for `.fld` (44 or 46), `.lib-select`/`.filter-sel` left as compact variants. — *not started; needs the owner's choice and a look*
- [ ] The staff-row role cell, narrow widths and touch. — *unchanged / not checked*
- Side effects: none on behaviour. The inline variant needed `IntrinsicWidth` (an input frame cannot have unbounded width).

### XORD-040 — Dark-mode shortcut removed from the Settings menu

**Reported by:** the owner, 2026-10-28 (README XORDER-013). Investigation: `docs/harness/investigations/xorder-issues-readme-2026-10-28.md` section C; plan and as-built: `docs/features/settings-menu-no-theme-toggle/`. The row duplicated Settings › Appearance (light, dark, system). Decision (2026-10-29): remove it everywhere. Correction to the investigation: a cashier never sees this menu (XORD-030), so nobody loses their only way to change the theme.

- [x] The Settings menu has no theme row, with the till dark or light, in English and Arabic; no moon or sun icon; the other items remain. — *`test/features/settings_bar_test.dart` ("the Settings menu has no theme row when the till is dark/light", "and none in Arabic either"); all three fail with the old `app.dart` restored (mutation run)*
- [x] The theme is still chosen in Settings › Appearance. — *existing `test/features/settings_general_test.dart` "the theme offers system, light and dark…" (passes, unchanged)*
- [ ] No leftover gap or divider, RTL and LTR, seen on screen. — *not seen; by reading, no doubled divider*
- [ ] The setup wizard's later steps. — *the welcome screen keeps its own toggle; the steps after it were not checked*
- Side effects: changing the theme now needs Admin Mode (hidden chord and password) → Settings › Appearance. Labels and the `toggle` method stay because the welcome screen uses them.

### XORD-039 — `excel_export_test` fails when the date changes

**Found:** 2026-10-29 while testing XORD-038. `test/features/excel_export_test.dart` "Sales the owner's file holds every page of the filter, row for row, and the strip's four figures": expected `sales-2026-10-29.xlsx`, got `sales-2026-10-29-2026-10-28.xlsx`. Fails the same on untouched `main`. Not investigated.

### XORD-037 — Physical keyboard digits do not enter the PIN

**Reported by:** the owner, 2026-10-28 (README XORDER-012). Root cause: `docs/harness/investigations/xorder-issues-readme-2026-10-28.md` section A; plan and as-built: `docs/features/pos-pin-keyboard/`. The pad only hears the keyboard while it has focus; a tap on an on-screen key left focus in the name box, so the rest of a typed PIN went into the username. Decision (2026-10-28): fix the focus handoff and add a hint; a name followed by digits still needs Enter or Tab, because a username can contain digits.

- [x] After typing a name and tapping one key, the remaining digits typed on the keyboard finish the PIN and none land in the name box. — *`test/features/sign_in_test.dart` "tapping one key hands the keyboard to the pad"; `test/features/sign_in_only_test.dart` "one tapped key hands the keyboard to the pad"; both fail with the fix removed (mutation run)*
- [x] Tab (and Enter) from the name box reach the pad, and top-row and numpad digits type; Backspace takes a digit back; letters are ignored. — *`sign_in_test.dart` (Tab + numpad, letters, existing typed-PIN and Backspace cases), `sign_in_only_test.dart` (Enter)*
- [x] The lock screen and the sign-in dialog say how to get from the name to the PIN, in English; the lock screen also in Arabic. — *`sign_in_test.dart`, `sign_in_only_test.dart` hint cases*
- [x] The supervisor-approval pad takes keyboard digits. — *existing `manager_approval_test.dart` "digits type the PIN" (not changed)*
- [ ] Tried on a real Windows and macOS keyboard, Arabic layout, touch screen. — *not tried by a person*
- [ ] Arabic hint wording read by the owner. — *wording is mine*
- Side effects: a cashier who taps one key and then types their *name* would type into the pad (letters are ignored). Admin sign-in and force-reset show no hint (they use passwords).

### XORD-036 — Order number shared by every till, restarting each trading day

**Reported by:** the owner, 2026-10-28 (README XORDER-008, problem A). Spec and plan: `docs/features/shift-order-number/` (FEATURE, TECHNICAL, DATABASE, TEST_PLAN, TEST_REPORT); investigation: `docs/harness/investigations/xorder-issues-readme-2026-10-28.md` section B1. Decisions (2026-10-28): the invoice number `MAIN-2026-000001` is unchanged and stays in the database; a separate count 1, 2, 3 ... is shared by all tills of the branch, resets every business day, voided orders keep their number, and it is given at payment; offline mode first (cloud-mode branches with several tills keep one count per till until a later item).

**Rebuilt 2026-12-14** as migration 69 on `feat/floor-sections-timers`, uncommitted (the October build `09b47ec6` never shipped, so its ticks proved code that is not in the tree; they are re-earned below against the rebuild). Cloud tills (SQLite) get the number too (owner, 2026-12-13: "Go, mirror on cloud"). Plan: `docs/features/shift-order-number/TECHNICAL.md` section 0.

- [x] The first order of a business day is 1, then 2, 3; the invoice number is untouched. — *`test/data/day_order_number_test.dart`, on PostgreSQL 16 (2026-12-14) and on SQLite*
- [x] Two tills of one branch share the count, including at the same instant. — *same file on PostgreSQL 16: "every till…", "two tills settling at the same instant…" (12 concurrent inserts) and the repository case*
- [x] The next business day restarts at 1; another branch counts on its own. — *same file, on PostgreSQL and SQLite*
- [x] A replay returns the same number and spends none; a voided order keeps its number; no open day gives no number. — *same file, repository group, on PostgreSQL and SQLite*
- [x] The till role can stamp the number but cannot renumber a sale or delete counters. — *`till_grants_enforced_test.dart` "a sale takes the trading day's order number as the till…" on PostgreSQL 16 (UPDATE and DELETE refused with `42501`); `till_grants_test.dart`*
- [x] Old orders stay without a number after the migration; the number trigger fires after the day trigger. — *same file on PostgreSQL 16 ("orders that existed before migration 69…", "the number trigger runs after…")*
- [x] Cloud till (SQLite): the number is taken whichever AFTER trigger sees the day first. — *same file on SQLite; mutation-checked (UPDATE trigger disabled → 8 cases fail)*
- [x] Printed on the receipt beside the invoice number (en and ar), left off when none, carried to a reprint. — *`receipt_document_test.dart` group "the order number (XORD-036)"*
- [x] Shown in order history (`#` column, "—" when none) and in the opened order. — *`order_history_test.dart` (two new cases)*
- [ ] Cloud sync payload unchanged. — *no code change in the payload; no test pins it*
- [ ] Seen on a till, on paper (Arabic label «رقم الطلب اليومي», digits), at narrow widths and in RTL. — *not seen by a person*
- Side effects: a lost idempotency race can skip a number, as it already can for the invoice number. Every till of a branch must run the new build before migration 69 is applied. Migrations 67 and 68, below 69, are themselves uncommitted.
- The full PostgreSQL phase of `scripts/check.sh` fails on a fresh database at the committed revision (XORD-029, 507 tests); the failing set with this change is identical to the untouched revision.

### XORD-035 — One name box on every POS form, in the till's language

**Reported by:** the owner, 2026-10-27 (POS showed `Name` and `Arabic Name (Optional)` when creating a category). Root cause, decisions and plan: `docs/harness/investigations/XORD-035-pos-single-name-field.md`, `docs/features/content-languages/TECHNICAL.md`. Decisions (2026-10-27): the language is the restaurant's, stored by the wizard; the bilingual choice is removed; a stored `both` is read as the till's language; Arabic mode opens an English-only record with its English name.

- [x] Arabic: exactly one `الاسم` box, right to left, no translation box (category, default install). — *`test/features/single_name_field_test.dart` "Arabic till: one الاسم box…"; fails when the provider fix is removed (mutation run)*
- [x] English: exactly one `Name` box, left to right, no second-language box. — *same file, "English till…"*
- [x] The box and label follow the language they are written in even when the screen differs. — *same file, "chosen Arabic on an English screen" and "chosen English on an Arabic screen"*
- [x] Direction of every other small dialog, the combo and the option cells follows the language. — *`content_languages_dialogs_test.dart` (7 dialogs, new direction cases) and its option-row case; `combos_ui_test.dart` two new cases*
- [x] A stored `both` is never shown as two boxes; a stored `ar`/`en` wins over the screen. — *`test/domain/single_name_language_test.dart` (provider cases, 13 tests)*
- [x] Existing records stay accessible and lose nothing: an English-only record opens with its name; saving unchanged invents no Arabic name; renaming keeps the English one; a record with both names keeps both. — *`single_name_language_test.dart` and `single_name_field_test.dart` "records that already exist" (4); two of them fail with the pre-fill removed*
- [x] A new offline restaurant stores the wizard language; a later manager choice survives a re-run. — *`test/data/local_bootstrap_test.dart` against a real PostgreSQL (alone: 14 passed with `content_languages_test.dart`)*
- [ ] Name validation in both modes on every form. — *covered for order type (existing "the required name" cases); the other forms' required-name rules were not re-asserted*
- [ ] The wizard actually passes its language (`setup_controller.dart` `bootstrapDatabase`). — *the call is one line, analyzed, but no test drives it (needs an administrator database and the config store)*
- [ ] Every production call site reads the resolved setting. — *checked by reading (all callers use `contentLanguagesNowProvider`); no test asserts it for each form*
- [ ] Looked at in a running app (RTL alignment, labels in Arabic). — *not seen on screen*
- Side effects: older installs stored as `both` follow each terminal's language until a manager picks one; two tills in two languages can differ in that case. The extras forms use two new neutral labels. The full `scripts/check.sh` run exited 1 only from the PostgreSQL suites (see section 8.4).

### XORD-034 — Refund button shown to a cashier who cannot refund alone

**Reported by:** the owner, 2026-10-27, with a screenshot of the Orders screen (cashier signed in; Preview, Reprint and a red Refund shown). Root cause: `docs/harness/investigations/pos-refund-button-shown-to-cashier.md`. **Not fixed; awaiting a decision.**

- Finding: `order_detail_pane.dart:589` shows Refund when the decision is not `Denied`; refund is lendable, so a cashier gets `NeedsOverride` and the button is always drawn. Pressing it needs a supervisor's PIN (sheet) and the repository re-checks, so no refund happens without one. The pane's comment says "hidden", `permission_gate.dart` says "shown, with approval": the repo disagrees with itself.
- [ ] Decision: hide for roles that cannot refund alone, or keep with the approval prompt (and move it to the button press).
- [ ] Regression tests rewritten to state the rule (today `order_history_test.dart:1631` and `back_office_sales_test.dart:413` mirror the code).
- [ ] A widget test for a cashier reaching the refund sheet (none exists).
- Related: XORD-030 (top bar shown to a cashier) is the same family: controls offered to a role that cannot use them.

### XORD-033 — The open-day notice is in the status bar

**Reported by:** the owner, 2026-10-26, with a screenshot of the start screen's amber banner "يوم العمل بتاريخ 24-10-2026 ما زال مفتوحاً…": "this should be in bottom bar."
- [x] A day left open from an earlier date, and sales after a date was closed, show as a small warning in the status bar (`till-status-day-notice`), in English and Arabic, on every screen of a set-up till; the start screen no longer draws a banner for them. — *`till_status_bar_test` "a day left open… is said in the bar" (5 tests), `business_day_opening_ui_test` "the start screen carries no banner for it"*
- [x] The bar shows a short form ("Day 2026-10-24 is still open"); the full sentence is its tooltip. The full sentence said "close it from this screen", true only on the start screen, so it now says "from the start screen". — *`business_day_opening_ui_test` (both languages)*
- [x] It fits a 900 px window without overflow. — *`till_status_bar_test`*
- [ ] Looked at in the running app. — *not seen on screen*
- Side effect: the notice now also shows on the sale screen and the others, not only the start screen. Files: `lib/app/till_status_bar.dart`, `lib/features/start/start_screen.dart`, `app_strings.dart` (`dayStillOpenShort`, `dayClosedTodayShort`).

---

### XORD-032 — Sections: switch, Edit, Delete

**Reported by:** the owner, 2026-10-26, with a screenshot of the Sections page (it had Rename and "take off the rail" only): "this should have three options: Enable / Disable → should be toggle, Delete, Edit."
**Found while building it:** a section that was taken off the rail **vanished from the page** (the till's catalogue read is active-only), so it could never be put back — restore existed in the repository but nothing could reach it.
**Decision (made by Claude on the existing rule, not asked):** Delete is allowed only for a section that holds **nothing** — no item, live or archived, and no combo. `pos_products.category_id` and `pos_combos.category_id` are `ON DELETE RESTRICT` and every sale names its items, so a section that ever held one is turned off instead; the refusal says so. Its links to option groups cascade.
- [x] Each section shows a switch (on = on the till, off = hidden), an Edit button and a Delete button; the old archive icon is gone. — *`menu_sections_pane_test` "each section has three actions…"*
- [x] The switch turns an active section off and an off section back on, and a section that is off stays listed (dimmed) to be switched back on. — *`menu_sections_pane_test` "the switch is on…", "a section that is off is listed…"; PostgreSQL `postgres_catalog_admin_test` "a section that is off is listed for the switch, and not on the till"*
- [x] Delete asks first (Cancel deletes nothing); confirming deletes an empty section, audited as `category.deleted`. — *`menu_sections_pane_test` "Delete asks first…", "confirming deletes that section"; PostgreSQL "an empty section is deleted, audited, and gone"*
- [x] A section holding an item cannot be deleted, even when the item is archived, and the refusal is worded (English and Arabic); a cashier cannot delete. — *PostgreSQL "a section that holds an item cannot be deleted, even when it is off", "a cashier cannot delete a section"; widget "a section with items is refused…"*
- [ ] Looked at in the running app (Arabic and English). — *not seen on screen*
- Files: `management_menu_pane.dart` (`_CategoryList`, `_deleteCategory`), `postgres_catalog_admin_repository.dart` (`inactiveCategories`, `deleteCategory`), `admin_repositories.dart`, `catalog.dart` (`CatalogProblem.categoryHasItems`), `admin_messages.dart`, `app_strings.dart`, `providers.dart` (`inactiveCategoriesProvider`). Applies to an offline till only; on a cloud till the menu comes from the platform and the pane is not shown.

---

### XORD-031 — A table's seats are optional

**Reported by:** the owner, 2026-10-26, with a screenshot of *Add several tables*: Seats left blank showed "تتسع الطاولة لشخص واحد على الأقل" and blocked Add. "Seats should be not required."
**Decision (2026-10-26, asked and answered):** truly optional — a table with no seat count is stored with none and the floor shows none, rather than a placeholder number. The platform already allowed it (`seats_count` is nullable in the cloud schema and in its three table requests).
- [x] A blank Seats box is not a problem in the batch planner; a stated count below 1 still is. — *`table_batch_test` "a stated seat count is at least one", "seats are optional…"*
- [x] The Add several tables dialog creates ten tables with no seat count when Seats is blank, and says nothing wrong. — *`floor_bulk_tables_test` "seats left blank are allowed and sent as not stated"*
- [x] The database stores and reads back no seats, can give a table a size and take it away again, and still refuses 0. — *PostgreSQL `postgres_catalog_admin_test` "a table need not say how many it seats", "a batch with no seats stored…", "a stated count is still positive…" (54 passed in that suite)*
- [x] The cloud bootstrap's missing or non-positive `seats` now reads as "not stated" (null), not an invented 2. — *`cloud_bootstrap_test`*
- [ ] Looked at in the running app (the dialog, the floor tile with no seat count, the back-office table row). — *not seen on screen*
- **Migration 61** (`pos_dining_tables.seats DROP NOT NULL`): metadata-only in PostgreSQL, idempotent, additive; the `seats > 0` CHECK stays and passes for NULL. Exercised only on the test database `scripts/check.sh` creates; **not applied to any real branch database**. Cloud contract unchanged: `seats` may already be null in the bootstrap.
- **Side effects:** new tables now start with Seats blank (they were prefilled with 2); the cashier's floor tile shows no subtitle for a free table with no seats.
- **Found on the way, fixed here:** editing an *existing* table (the single-table form with a table that already has an id) always failed in the repository — the UPDATE was handed an unused `branch` parameter and the driver refused it. No test had ever edited a table. Fixed in `postgres_catalog_admin_repository.dart`; covered by the same PostgreSQL test (it edits a table's seats).
- Files: `lib/domain/models/dining_table.dart`, `lib/domain/services/table_batch.dart`, `lib/data/postgres/migrations.dart` (61), `postgres_catalog_admin_repository.dart`, `postgres_floor_repository.dart`, `lib/data/cloud/bootstrap_bundle.dart`, `lib/features/admin/presentation/management_floor_pane.dart`, `lib/features/floor/floor_screen.dart`.

---

### XORD-030 — The window's top bar shows Settings and the user's name to a cashier

**Reported by:** the owner, 2026-10-26, with a screenshot of the sale screen: "This cashier why it show the settings in top ?? it shouldn't appear."
**Decision (2026-10-26, asked and answered):** a cashier gets **no** window bar. It shows only in Admin Mode, for somebody holding `terminal.manage`, and while the till is being set up (the wizard's language switch). A cashier has the status bar, the sale screen's own Lock and Close shift buttons and its Orders button.
- [x] A cashier signed in sees no `MenuBar`: no Settings, no user-name menu. — *`settings_bar_test` "a cashier gets no window bar at all"*
- [x] The bar returns for a person who manages the terminal and leaves again when a cashier signs in. — *`settings_bar_test` "the bar is back when a manager of the terminal signs in…"*
- [ ] Looked at in the running app. — *not seen on screen*
- Side effects named: a cashier can no longer reach language, theme, sync now or the order history from the window bar (Orders stays on the sale screen, F7); **Reprint** is unchanged — it is the existing `receipt.reprint` permission (POS) / `pos.reprint` (platform), per role, on by default for Cashier, with supervisor approval for anyone without it. Files: `lib/app/app.dart`.

## 8. Status review — 2026-10-25

### 8.1 What "verified" means here

Ticked = an automated check that was run proves it, and the tick says which. **Nothing below was viewed in a browser or on a till by a person**, and the cloud front end has no JavaScript test setup, so every Vue screen change is "built and compiled, not exercised"; a criterion that depends only on such a screen stays unticked. **Nothing is committed or pushed.** Cloud dashboard changes are deployed to the local Docker stack (`http://admin.localhost:8080`); the POS runs as a local debug build.

### 8.2 Checks run

| Check | Result |
|---|---|
| Cloud API (`php -d memory_limit=1G vendor/bin/phpunit`) | 1115 passed. `php artisan test` runs its child at 128 MB and runs out of memory (environment limit, not a failure) |
| Cloud web, landing and menu builds (`pnpm build`) | succeed |
| POS `flutter analyze` | no issues (2026-10-25, after the XORD-022 stages 1–3 and XORD-005 dialog changes) |
| POS `flutter test` | **3170 passed, 79 skipped** (the PostgreSQL-tagged suites), 2026-10-25. A `settings_bar_test` failure in one earlier full run passed alone and did not recur; not investigated. Earlier the same day a run overlapped other sessions' edits and failed to load `postgres_catalog_admin_test.dart` (compile race, gone on re-run) |
| POS PostgreSQL suites for the work in this file (customers, order types, content languages, migrations 53, 56, 57) | passed against the fixture's own test database (content languages: not re-run in the 2026-10-25 dialog session, where `data/content_languages_test` was skipped for want of `POS_PG_HOST`) |
| POS full PostgreSQL suite | **fails (about 476 tests, a combo-option foreign-key error), identically on an untouched copy of the last commit**; `installer_owner_test` also fails there. Not caused by this work; not fixed |
| Harness (`bash scripts/harness/verify.sh`) | passes |
| XORD-015 stage 1 (2026-10-26) | cloud `php -d memory_limit=2G vendor/bin/phpunit`: **1148 passed** (1124 before; 24 new in `FinancialAccountsTest`); `pnpm build` 3 of 3; POS `flutter analyze`: no issues; POS `flutter test`: **3313 passed, 80 skipped**; PostgreSQL: `financial_accounts_test` 25 passed, and 92 passed across it, the grant-enforcement suites, `tender_types_schema_test` and `cloud_tenders_test`. Full PostgreSQL suite: `+677 -436` on a pristine copy of HEAD and `+743 -456` on the working tree, same error kinds (XORD-029). Details: `docs/features/financial-accounts/TEST_REPORT.md` |

### 8.3 Per ticket

#### XORD-001 — Select or create a customer during an order
- **Status:** Implemented, partial.
- **Existing behavior:** a search-and-add dialog existed, but only on the payment screen, with no permission on adding.
- **Files:** POS `features/payment/customer_dialog.dart`, `features/sale/widgets/cart_panel.dart`, `features/sale/sale_screen.dart`, `app/providers.dart` (`setCustomer`), `domain/models/permissions.dart` (`customers.create`), `domain/repositories/repositories.dart`, `data/postgres/postgres_customers_repository.dart`, `data/postgres/migrations.dart` (53).
- **Decisions:** choosing needs `pos.operate`; adding needs `customers.create`, checked again in the repository; a number already on file selects that person instead of overwriting their name.
- **Tests:** `order_customer_picker_test` (6), `customers_create_permission_test`, PostgreSQL `customers_repository_test`, `customers_create_migration_test`.
- **Migration 53:** gives the new key to the owner, manager, supervisor and cashier roles so nobody loses today's behaviour.
- **Remaining:** the order does not send its customer to the cloud (order payload and contract change, needs approval).
- **Cloud half built 2026-11-07** (commit `e134d9e`, on cloud `development` `c2191fb` since 2026-11-08): a till order naming this business's customer now also stores that customer's `customer_name` and `customer_phone`, which the Orders page reads; a walk-in stores neither. No contract change (the till already may send `customer_id`; `origin/main` `e9f9233` refuses another business's). Proved by `tests/Feature/Pos/PosOrdersTest.php` `test_the_order_carries_its_customers_name_and_phone_for_the_dashboard` (fails with the two lines removed, mutation run) and `test_a_walk_in_sale_has_no_customer_name_or_phone`; full cloud suite 1186 passed. - **POS half built 2026-11-07** (commit `90df643`, on POS `development` `3052a53` since 2026-11-08): `OutboxDrain` sends the customer's `platform_id` as `customer_id` (§006 field, POS-BE-014; never the local row id); a walk-in sends no key at all; a sale whose customer is still queued for upload waits a pass (`last_error` `CUSTOMER_NOT_YET_ON_PLATFORM`, deferred, not held); a sale whose customer was held for a person, or never queued, goes as a walk-in so the money is not held up. Proved by `test/data/outbox_drain_test.dart` "a sale for a customer names them by the platform id (G2)", "a sale names its customer by the platform id, a walk-in by none (G2)", "a sale waits behind a customer still on its way up, then names them (G2)", "a customer held for a person does not hold the money" (PostgreSQL); mutation runs (local id sent; wait removed) each fail them. Full `scripts/check.sh`: analyze no issues; unit pass **3539 passed, 2 skipped** (includes `outbox_drain_test`, run against PostgreSQL since `check.sh` sets `POS_PG_*`); PostgreSQL pass **1244 passed, 1 skipped**; test databases removed. **Not done:** the end-to-end check with the local cloud (both halves are uncommitted on separate branches).

#### XORD-002 — Configurable, plan-eligible order types
- **Status:** Implemented, partial.
- **Files:** cloud `Enums/TenantCapability.php` (`pos.settings.order_types.manage`), `Services/OrderTypeEntitlements.php`, `UpdateBranchRequest`, `BranchController`, `BranchResource`, `BranchForm.vue`; POS `permissions.dart`, `order_type_entitlement.dart`, `postgres_catalog_admin_repository.dart`, `management_order_types_pane.dart`, `pos_top_bar.dart`, migration 56.
- **Tests:** cloud `BranchOrderTypesTest` (13); POS `order_type_entitlement_test`, `order_types_manage_test`, `order_type_layout_test`, PostgreSQL `order_types_schema_test`, `order_types_manage_migration_test`.
- **Deviations from this spec:** stored **per branch** (the existing `supported_order_types` column), not per business; edited in the branch form and the POS Order Types pane, not "Settings → POS Configuration"; **no POS Home buttons** (the sale-screen switch adapts: one type shows a label); **no order-time check**, deliberately (a tenant whose feature flags were never set would be refused sales it has always taken), so a restricted type is blocked when saving the list, not when an order arrives; drive-thru follows the `pos` feature, which is a guess to confirm.
- **Migration 56:** gives the new key to every role and person who held `settings.manage`.
- **Cloud tills** keep a read-only pane (their types come from the platform).

#### XORD-003 — Arabic Local licence label
- **Status:** Verified. **Files:** `packages/ui/src/i18n/index.js` (5 strings), `apps/api/lang/ar/xorder.php` (1).
- **Evidence:** the runtime catalogue reads `licence.kind.offline` = لوكال, `licence.all_kinds` = سحابي ولوكال, English unchanged. The operating-mode label (`licence.mode.offline`, "غير متصل") and the API sentences about disconnected tills are intentionally unchanged. The page itself was not viewed.
- **Note:** `/pos/licences/new` is the card chooser (`ClientKindChoice.vue`), not the licence form.

#### XORD-004 — Arabic digits in phone and price fields
- **Status:** Verified, with caveats.
- **Files:** POS `core/text/digits.dart`, `core/ui/widgets/fold_digits_formatter.dart`, `core/money/{money,quantity}.dart`, five amount fields, rate fields and supplier/receipt phones; cloud `Support/Digits.php`, `Requests/Concerns/NormalizesNumericInput.php` (9 price requests), `ReceiptProfile`/`PosLicence` phone trait, two Vue phone inputs.
- **Tests:** POS `digits_test`; cloud `DigitsTest`, `ArabicDigitsInputTest` (fail without the fix).
- **Follow-up 2026-10-26:** the payment screen's authorisation / reference box was missed and stored `١١١٥…` as typed; it now folds digits (`payment_screen.dart`, test `payment_reference_digits_test`, which fails without the fold — mutation run). Other free-text boxes (order-history search, sale search, customer notes) were not audited.
- **Caveats:** supplier phone is stored as typed (an existing test records that decision); POS PIN fields still drop Arabic digits; the two Vue phone inputs rely on the existing browser-side fold and were not exercised.

#### XORD-005 — Content languages
- **Status:** Implemented. Cloud complete; POS category, item, combo, extras/size groups and seven further dialogs (2026-10-25).
- **Files:** cloud `Support/ContentLanguages.php`, `Requests/Concerns/PreservesDisabledLanguages.php`, `UpdateRestaurantProfileRequest`, `RestaurantProfileController`, `PosBootstrapService` (`bilingual`), `ProfileView.vue`, `UnitsView.vue`, 13 name checks; POS `content_languages.dart` (`resolveNames`, `hasRequiredName`, `codeFromName`), migration 57, bundle and seeder, `contentLanguagesProvider`, Settings › Language card, category/item/combo dialogs, `menu_editor_widgets.dart` (shared group editor), and the tax group, service charge, payment method, order type, unit, stock item and supplier dialogs.
- **Tests:** cloud `ContentLanguagesTest` (14; the preservation tests fail without the guard); POS `content_languages_test`, `content_languages_forms_test`, `content_languages_card_test`, **`content_languages_dialogs_test` (61; the preservation tests fail without the guard — mutation run)**, combos group in `combos_ui_test`, PostgreSQL `data/content_languages_test` (skipped without `POS_PG_HOST`). Whole POS suite `+3170 ~79` green. Feature docs: `docs/features/content-languages/`.
- **Deviations:** permission is `settings.update` (cloud) / `settings.manage` (POS), not `settings.languages.manage` (kept by owner decision 2026-10-25); the dashboard's interface language is still forced to the menu language for a single-language restaurant (now **XORD-023**); in an Arabic-only restaurant a new POS record's English column copies the Arabic name because that column is NOT NULL; a new unit or payment method with an Arabic-only name gets a generated code (`unit_…` / `method_…`).
- **Not checked:** receipts, kitchen tickets and reports reading `name_en` of a mirrored record; dialogs in a running app.

#### XORD-006 — Bulk tables
- **Status:** Implemented in the cloud and POS Back Offices.
- **Cloud:** the existing `POST /api/dashboard/tables/bulk` (max 100, all-or-nothing, 4 tests) plus a prefix, start number and quantity generator that fills an editable preview and warns about repeated names (`TablesView.vue`). The generator is not exercised by any test.
- **POS:** `TableBatch` planner (`domain/services/table_batch.dart`), `CatalogAdminRepository.createTables` (one transaction, audited per table), and an "Add several" dialog in Settings › Floor (`management_floor_pane.dart`) with a live preview. **Tests:** `table_batch_test` (9), `floor_bulk_tables_test` (10, incl. Arabic and the double press), PostgreSQL `postgres_catalog_admin_test` "adding several at once" (8).
- **Not done:** the dialog has not been looked at in the running app; the cloud generator UI is still untested.

#### XORD-007 — Bulk categories
- **Status:** Implemented in the cloud Back Office only.
- **Files:** `POST /api/dashboard/categories/bulk`, `BulkStoreCategoriesRequest`, `CategoryController::bulkStore`, `PlanLimitService`, `CategoriesView.vue`. **Tests:** `BulkCategoriesTest` (11).
- **Decisions:** all-or-nothing; up to 50 rows; the plan cap counts the whole batch; new rows append after the last. Not done: POS Back Office; the dialog is not exercised by any test.

#### XORD-008 — Permission-controlled Back Office menu entry
- **Status:** Not started.
- **Findings:** the top bar already exists but shows the back-office menus only after Admin Mode sign-in; the permission that fits is `admin.enter`. Since `origin/main` was merged, Admin Mode asks non-cashiers for a password, so "no second PIN" must be re-read against that before design.

#### XORD-009 — Edit/update licences
- **Status:** Implemented through renewal (owner decision 2026-10-25: renewing is where everything is edited and upgraded; no in-place edit).
- **Files:** `RenewLicenceRequest` (kind-aware), `LicenceIssuer` (a key sent as null clears; audit `changes`), `LicenceController::renew`, `LicenceDetails.vue` (prefilled form and a "this renewal changes" list). **Tests:** `LicenceRenewalUpgradeTest` (19). **Rule:** `.claude/rules/licences.md`.
- **Behaviour:** the client, kind and an offline customer's identifier never change; only the licence in force can be renewed (422 otherwise); the first-activation date and the key's device history carry over.
- **Remaining:** the form is not browser-tested; delivery to tills is by re-fetch under the same key, not a push; the "field allowlist" decision is now "everything the kind allows".

#### XORD-010 — Staff Management exception
- **Status:** Verified. **Root cause:** the refusal dialog's Close button asked the pane's own `BuildContext` for the Navigator, which is gone if the pane leaves the screen while the dialog is open. **Fix:** the dialog uses its own context (`management_staff_pane.dart`).
- **Tests:** `test/features/admin/staff_refusal_dialog_test.dart` (3): pane removed while the dialog is open (reproduced the exact error before the fix), plain dismiss, three rapid taps.
- **Not confirmed:** which control you tapped; any refusal dialog on that pane could raise it.

#### XORD-011 — Business-defined roles
- **Status:** Plan written, no code. **Plan:** `docs/features/tenant-roles/XORD-011-PLAN.md`.
- **Findings:** the cloud already satisfies most of it (one `Admin` role is seeded, the owner needs no role); the POS seeds Owner, Manager, Supervisor and Cashier and treats the owner as a role (11 code sites). Needs six decisions before code, starting with whether roles on cloud tills are platform-only.

#### XORD-012 — Deleted menu items remain visible
- **Status:** Not started; root cause not diagnosed.
- **Cloud findings (read-only, local Docker database):** `menu_items` and `categories` use soft deletes (rows stay with `deleted_at`); nothing in the application ever force-deletes; 10 soft-deleted categories are stored. That is the opposite of your decision that Delete removes the row. No orphan items; no live item under a soft-deleted category.

#### XORD-013 — Physically delete a category and its products
- **Status:** Not started. **Relevant:** POS `pos_products.category_id` is `ON DELETE RESTRICT` (a category with products cannot be deleted); cloud `menu_items.category_id` is `ON DELETE CASCADE`, which fires only on a physical delete the app never performs. A product belongs to one category (see XORD-014), so the shared-product question mostly applies to extras and combos.

#### XORD-014 — Product/category relationship
- **Status:** Investigated; **the reported missing relationship was not found.**
- **POS:** `pos_products.category_id → pos_categories(id) ON DELETE RESTRICT`, indexed. A later migration made it nullable with `CHECK (category_id IS NOT NULL OR is_stocked)`, so stock-only items may have no category. Combos reference a category the same way; extras attach through the junction table `pos_modifier_group_categories`.
- **Cloud:** `menu_items.category_id → categories(id) ON DELETE CASCADE`, confirmed in the migration and in the local Docker database. One-to-many (a product has one category).
- **Data audit (local Docker database only):** 0 items without a category row, 0 live items under a deleted category.
- **Cloud guards (re-verified 2026-10-25):** `StoreMenuItemRequest` and `UpdateMenuItemRequest` accept a `category_id` only if the category belongs to the caller's restaurant **and is not soft-deleted**. `Rule::exists` does not skip soft-deleted rows; that was the one real gap (an item parked under a deleted category would vanish from the dashboard and the POS bundle). Tests: `CategoryAndItemTest::test_an_item_cannot_be_created_in_or_moved_to_a_deleted_category`, `TenantIsolationTest::test_item_cannot_be_attached_to_another_restaurants_category`. Category delete (single and bulk) soft-deletes its items in one transaction; the menu import resolves categories through the tenant scope.
- **Sync (cloud side), tested:** `PosCatalogRelationTest` (3): every bundle item names a category in the bundle; deleting a category removes it and its items from the bundle together; the bundle carries no other restaurant's rows. The POS seeder (`bootstrap_seeder.dart`) replaces the catalog wholesale on a full sync and silently skips a product whose category is missing (read, not run).
- **POS guard added 2026-10-25:** `PostgresCatalogAdminRepository.saveProduct` wrote `category_id` with no check. It now refuses (`CatalogProblem.categoryUnavailable`, EN/AR wording) a category that is not this restaurant's, or that is archived when the item is new or moving into it; repricing an item already in a since-archived category stays allowed. Files: `catalog.dart`, `postgres_catalog_admin_repository.dart` (`_categoryUnavailable`), `admin_messages.dart`, `app_strings.dart`. Tests: `postgres_catalog_admin_test.dart` group "the category an item sits in" (3). **These 3 have NOT been run:** they are `integration`-tagged and need `POS_PG_HOST`.
- **Remaining gap, needs approval (schema change, so not done):** neither database ties `restaurant_id` on the product to `restaurant_id` on its category. The foreign key covers only `category_id`, so the database alone would accept a cross-tenant pair; only request validation prevents it. A composite foreign key `(category_id, restaurant_id)` needs a unique key on `(id, restaurant_id)` of the category table first. **UNVERIFIED:** whether any row on the real POS or production database already violates it (only the local Docker cloud database was audited).
- **Not done:** the POS database was not inspected live; POS category/product delete and the POS sync of deletions were not tested; no constraints or migrations were changed; the POS menu import was not reviewed for the same category check.

#### XORD-015 — Payment methods linked to financial accounts
- **Status:** **Stage 1 implemented 2026-10-26** (accounts, branch link, default account per payment method and branch); not committed, not deployed. Stage 2 (account on each payment and refund, cashier override, admin transfers, movements and balances) not started and not approved. Root cause of the gap and the plan: `docs/harness/investigations/XORD-015-financial-accounts-missing.md`, `docs/features/financial-accounts/`.
- **Files:** cloud migrations `2026_10_26_000100/000200`, `FinancialAccount`, `TenderAccountDefault`, `FinancialAccountController`, `TenderAccountDefaultController`, requests, `TenantCapability::FINANCE_ACCOUNTS`, `PosBootstrapService` (`money.financial_accounts`, `money.tender_account_defaults`), `PosConfigVersion`; web `FinancialAccountsPanel.vue`, `PaymentMethodsView.vue`; POS migration 60, grants, `financial_account.dart`, both Postgres repositories, `BootstrapSeeder`, `ManagementAccountsPane` (Finance › Accounts), `PosCapability.financeAccounts`. Contract `POS-BE-032` **PROPOSED**.
- **Tests (run):** cloud `FinancialAccountsTest` 24; POS `financial_accounts_test` (PostgreSQL) 25, `financial_accounts_bundle_test` 10, `domain/financial_accounts_test` 17, `management_accounts_pane_test` 15, grant probes in `till_grants_test`, `till_grants_enforced_test`, `admin_grants_enforced_test`. Whole-suite results are in `docs/features/financial-accounts/TEST_REPORT.md`.
- **Deviations from the finding:** the permission is `finance.accounts` (owner only by default; not `settings.update`), because whoever may rename a payment method must not be able to redirect the money; defaults are per branch with a business-wide fallback (owner decision 2026-10-26); the cashier override and transfers the owner asked for need recorded movements and so are stage 2. **Arabic wording is my proposal and needs your read.**
- **Not done / not seen:** the dashboard Accounts tab was built (`pnpm build` green) but **not opened in a running browser**; the Finance › Accounts pane was widget-tested but **not looked at on a running till**; no old POS build was run against the new bundle (argued by reading); not committed or pushed.

#### XORD-021 — Business logo
- **Status:** Implemented; automated tests pass, UI not looked at in a running app, whole chain not run against a real cloud.
- **Files (cloud):** `app/Services/PosConfigVersion.php` (logo/brand-colour bump), `tests/Feature/Pos/PosBrandingVersionTest.php`. **Files (POS):** migrations 58–59; `domain/models/business_logo.dart` (validation), `postgres_business_logo_repository.dart`, `data/cloud/logo_sync.dart`, `bootstrap_bundle.dart`/`bootstrap_seeder.dart`/`cloud_sync.dart`, `businessLogoProvider`, `business_logo_card.dart` (Settings › General), `StartLogo` on the start screen, capability `business.branding.manage`, EN/AR strings.
- **Tests:** cloud `PosBrandingVersionTest` (6); POS `BusinessLogoRules` unit tests (21) and PostgreSQL `test/data/business_logo_test.dart` (needs `POS_PG_HOST`). Acceptance criteria and evidence: section 2.
- **2026-10-26, discoverability:** the card sat under the whole company form in Settings › General and was not found on a till. It now opens the page: `ManagementReceiptPane` takes a `leading` list, `management_screen.dart` passes `BusinessLogoCard` there. Tests: `back_office_shell_test` "General opens with the business logo…" (fails with the card back under the form, mutation-checked) and `receipt_profile_ui_test` (leading above the form, sections below). `flutter analyze` clean; `flutter test` +3178 ~79 passed. **Still not seen in the running app** (a hot restart is needed).

#### XORD-022 — Back Office navigation restructuring
- **Status:** Stages 1–3 implemented 2026-10-25 (labels, moves, merge, account menu); stages 4 (dropdown design and keyboard) and 5 (permission gates) not started. Filed as "XORD-018", renumbered because 018 was taken. Full write-up, inventory and mapping: `docs/features/back-office-navigation/NAVIGATION_INVENTORY.md`.
- **Where it lives:** the bar is `app.dart` `_settingsBar` (`menu_bar` package); tabs, 46 panes, labels and gates are `management_screen.dart` (`BackOfficeTab`, `ManagementPane`, `_paneRequires`, `managementBarFor`). Back Office pages are not URL routes (one `/management` route, the pane travels in `extra`), so "preserve routes" means keeping the `ManagementPane` names, `/management` and `/orders`.
- **Reported problems checked against source:** confirmed — Payment methods in **three** places (Reports, Finance, Settings; only Settings manages them, the other two read the same report); "Orders & invoices" (→ order history) next to "Orders & invoices settings"; the same history screen reachable from Sales and Settings; Dining areas under Menu; Customers inside People; Switch user inside Settings; language and theme toggles beside their panes (deliberate: reachable without Admin Mode). Only a naming collision — Employees (Reports) vs Staff (People). Not a content overlap — System vs Settings. **UNVERIFIED:** dropdown width, active state, RTL placement and keyboard behaviour (not seen running).
- **Finding that changes the plan:** the current ten-tab structure is the owner's own map (14–15 Sep 2026, cited in the code) and the proposal is that map with a few renames, `floor` moved out of Menu, and a new account menu. Three proposed items have **no destination today** (Stocktaking, Financial Accounts, Reports › Inventory) and "Business Settings" is ambiguous; none should be built to fill a menu. The proposed "Finance → Payment Methods: manage" does not match the code: Finance is read-only by design.
- **Permissions (022-F):** most of it exists (`admin.enter` door, `_paneRequires`, empty tabs hidden, deep links refused, owner retained); **21 panes have no gate beyond the door**. The repositories already enforce `catalog.manage`, `staff.manage`, `settings.manage`, `pos.settings.order_types.manage` and `business.branding.manage`, which could gate those panes; the pane-by-pane trace is not done. No manager or custom-role navigation test exists.
- **Baseline:** `flutter test test/features/back_office_shell_test.dart test/features/settings_bar_test.dart` → 61 passed. Both files pin the current map and Arabic labels and will need deliberate edits.
- **Implemented (POS only; no cloud, migration or contract change):** `app_strings.dart` (Dashboard, Management, Order history, Employees, Products, Dining areas & tables, Account; Arabic لوحة التحكم، الإدارة، الموظفون والعملاء، قائمة الطعام، المنتجات، الصالات والطاولات، الحساب), `management_screen.dart` (new `BackOfficeTab.account`; `floor` to Management; `financePayments` removed; `user`/`about` out of Settings), `management_finance_panes.dart` (`PaymentLedgerSection`), `report_breakdown_panes.dart` (ledger under Reports › Payment methods), `app.dart` (account menu replaces the Log out button and the Switch user and About lines of Settings). **Arabic wording is my proposal and needs your read.**
- **Tests:** edited `back_office_shell_test`, `settings_bar_test`, `admin_entry_test`, `cloud_purchasing_hidden_test`, `finance_panes_test`; new `back_office_shell_test` "every pane has a label…". Results in 8.2. **Not seen on screen** (no screenshots yet).
- **Next step:** your reading of the Arabic words; decisions on Sales / order history, then stages 4 and 5.
- **Dependencies:** XORD-008 (Admin Mode and `admin.enter`), XORD-011 (roles; "Roles & Permissions" and custom-role tests), XORD-015 (Financial Accounts, Settlements), XORD-005 (language setting that 022-D must make canonical).

#### XORD-024 / 025 / 026 — Receipt logo, alignment, currency
- **Status:** Implemented 2026-10-26, POS only (no cloud, migration or contract change). Description, plan, test plan and report: `docs/features/receipt-logo-and-layout/`.
- **Checks:** `flutter analyze` clean; whole POS suite `+3269 ~79` passed (2026-10-26, final run after review fixes). New: `receipt_amounts_test` (18), `logo_bitmap_test` (6), `receipt_logo_raster_test` (11), `receipt_logo_provider_test` (5), plus additions to `receipt_document_test`, `receipt_print_test`, `printer_settings_test`; `reprint_test` updated for the currency code. Seven mutation checks, all caught (list in TEST_REPORT.md).
- **Found on the way:** the preview wrapped the currency code under the figure (theme letter spacing not in the measurement) and the printer form would have reset any new setting on the next edit; both fixed and pinned by tests.
- **Not done / not proved:** a real print on 80 mm and 58 mm; the real-font width of the 190-dot price column; the running app (needs a hot restart). Format-only churn in `receipt_printing.dart`, `reprint_dialog.dart`, `receipt_dialog.dart` was left because the sandbox declined `git checkout` to revert it.

#### XORD-027 — VAT 0 still charged at 14%
- **Status:** Implemented 2026-10-26, POS only, offline tills (no cloud, migration, schema or contract change). Plan and as-built: `docs/features/tax-rules/TECHNICAL.md`.
- **Files:** POS `data/postgres/postgres_catalog_admin_repository.dart` (`saveMoneyConfig` also sets the default group's rate in the same transaction; over-100% refused; audit carries the group's rate), `features/admin/presentation/management_taxes_pane.dart` (box seeded from the default group; groups re-read after save), `features/sale/widgets/cart_panel.dart` (VAT label from the applied rate via `receiptPercent`). Edits are mixed with other uncommitted work in the same three files.
- **Tests:** new — six PostgreSQL tests in `postgres_catalog_admin_test`, three in `money_panes_ownership_test`, three in `tax_groups_wiring_test`, three in `cart_totals_alignment_test`. Mutation-checked: the old seeding, the old label, a no-op UPDATE and the removed invalidation each make a test fail.
- **Not done:** repairing tills that already disagree; the stale "VAT 14%" line on the setup review screen (`setup_panes.dart:1778`, `vatValue`); the service row's label (`toStringAsFixed(0)`, same rounding of fractions); a running-app or on-paper check.

#### XORD-042 — Delete offered for a revoked device with sales history
- **Status:** Implemented 2026-11-03, uncommitted. Details and ticks in section 7.
- **Files:** cloud `app/Services/PosProvisioningService.php`, `Http/Controllers/Dashboard/PosTerminalController.php`, `Http/Controllers/Admin/RestaurantTerminalController.php`, `Http/Resources/PosTerminalResource.php`, `apps/web/src/pages/dashboard/PosTerminalsView.vue`, `apps/web/src/pages/admin/RestaurantDetails.vue`, `packages/ui/src/i18n/index.js` (three keys, en and ar).
- **Tests:** 4 new in `PosProvisioningTest`, 1 in `TenantCreationTest`. Full suite: 1189 of 1191 pass; the 2 failures are the untracked `GuestPagingTest`, unrelated.
- **Not done:** browser check of both pages; PostgreSQL run.

#### XORD-016 to XORD-020
Described under section 2.
- **016, 017:** cloud `pos_licence_activations` table (migration `2026_10_25_000100`, additive), `LicenceActivator::activate`, `GET` and `DELETE …/activations`, POS `LicenceSeatsFull`. Tests: `LicenceActivationsTest` (23), `offline_licence_activation_test`; re-run 2026-10-25 (cloud licence group 111, POS licence tests 35 passing).
- **017 verified, with caveats:** the Release button is not browser-tested; the owner decision on counting cloud devices is still open; the platform trusts the device id the till reports (a locked `fingerprints` list is the stronger control); a till built before this change shows a generic refusal.
- **018:** `LicenceDetails.vue` (one style rule; visual check pending).
- **019, 020:** POS `MonoCode` alignment, `order_history_screen.dart`, `history_widgets.dart`, `order_detail_pane.dart`; tests in `order_history_test.dart` (10, run against the original code to confirm they fail there).

#### XORD-044 — A second till silently overwrites a table's open check
- **Status:** Implemented 2026-11-06, uncommitted. Both boxes ticked in section 7.
- **Files:** POS `lib/data/postgres/migrations.dart` (63), `lib/data/postgres/postgres_parked_tickets.dart`, `lib/app/providers.dart` (`OpenTicketsController`, `ParkOutcome`), `lib/app/router.dart`, `lib/features/sale/sale_screen.dart`, `lib/core/l10n/app_strings.dart` (`tableChangedElsewhere`, en and ar); tests `test/data/floor_two_tills_test.dart` (new, 3), `test/data/parked_tickets_schema_test.dart` (4 new, 1 rewritten: it asserted the overwrite), `test/features/open_tickets_test.dart` (2 new).
- **Checks run:** `flutter analyze` no issues; `scripts/check.sh` unit pass **3539 passed, 2 skipped**; the two parked-ticket PostgreSQL suites alone **18 passed**, and **17 passed** after the simplification (the older-till test removed; analyze clean, `open_tickets_test` + `park_ticket_test` 20 passed); full PostgreSQL pass **698 passed, 514 failed**, the shared-database cleanup failures of XORD-029 (`pos_staff` missing, foreign keys blocking `DELETE FROM pos_restaurants`); `parked_tickets_schema_test` fails there at its setup for the same reason, `floor_two_tills_test` passes there. No pristine-HEAD baseline re-run today. Test databases dropped (3 of 3).
- **Not done:** XORD-045, XORD-046; a person checking two real tills; `NOTIFY`-driven refresh.

#### XORD-045 — A till can take payment from an outdated copy of a table's check
- **Status:** Implemented 2026-11-06, uncommitted. Box ticked in section 7.
- **Files:** POS `lib/domain/repositories/repositories.dart` (`submit(tableVersion:)`, `CheckChangedElsewhere`), `lib/data/postgres/postgres_orders_repository.dart` (`_takeParkedCheck`), `lib/data/cloud/outbox_drain.dart` and `lib/data/eta/filing_orders_repository.dart` (pass it on), `lib/data/fakes/fake_repositories.dart`, `lib/data/unconfigured/unconfigured_repositories.dart`, `lib/app/providers.dart` (`versionOf`), `lib/features/payment/payment_screen.dart`, `lib/core/l10n/app_strings.dart` (`paymentCheckChanged`); tests `test/data/parked_tickets_schema_test.dart` (6 in "paying it"; setup now truncates orders first), `test/features/payment_check_changed_test.dart` (new), `test/data/filing_orders_test.dart` (signature).
- **Checks run:** `flutter analyze` no issues; parked-ticket PostgreSQL suites 23 passed; mutation run 2 failures as expected; `payment_check_changed_test` 1 passed. Full `scripts/check.sh` (2026-11-06, after XORD-044 and XORD-045): analyze no issues; unit pass **3540 passed, 2 skipped**; PostgreSQL pass **721 passed, 496 failed**, all in other suites (the XORD-029 shared-database failures; 698/514 before this change). `parked_tickets_schema_test` now passes in the full run too, because its setup truncates orders first; `floor_two_tills_test` passes. Test databases dropped (3 of 3).
- **No schema change.** No cloud contract change (the outbox payload is untouched).

#### XORD-046 — Two tills can overwrite the same held ticket
- **Status:** Implemented 2026-11-06, uncommitted. Box ticked in section 7.
- **Files:** POS `lib/data/postgres/postgres_parked_tickets.dart` (held compare-and-swap, `ParkedFloor.heldVersions`, `ParkedTicketChanged.tableId` nullable), `lib/data/postgres/postgres_orders_repository.dart` (held row in `_takeParkedCheck`), `lib/domain/repositories/repositories.dart` (`CheckChangedElsewhere.tableId` nullable, `parkedVersion`), `lib/app/providers.dart`, `lib/core/l10n/app_strings.dart` (held wording), callers in `router.dart`, `sale_screen.dart`, `payment_screen.dart`; tests `parked_tickets_schema_test.dart` (6 new, 1 updated to pass its version), `floor_two_tills_test.dart` (1 new).
- **Checks run:** `flutter analyze` no issues; `flutter test test/features` 1919 passed; parked-ticket PostgreSQL suites 30 passed; mutation run 2 failures as expected. Full `scripts/check.sh` (finished 2026-11-07; the Mac slept mid-run, so its clock reads 185 min): analyze no issues; unit pass **3540 passed, 2 skipped**; PostgreSQL pass **719 passed, 505 failed**, none in `parked_tickets_schema_test`, `floor_two_tills_test`, `filing_orders_test` or the payment and parking suites; the failures are the XORD-029 shared-database ones (721/496 on the previous run; the count moves between runs). Test databases dropped (3 of 3).
- **No schema change** beyond migration 63. No cloud contract change.
- **Follow-up fixed 2026-11-07:** voiding uses the same guard: `voidOrder(parkedVersion:)` checks and lets go of the parked row in the void's transaction (an outdated copy → `CheckChangedElsewhere`, nothing recorded, "changed on another till" toast), and clearing a ticket without an order (`settle` → `remove`) deletes its row only at the version this till holds. Tests: `parked_tickets_schema_test` "voiding the current check records it and lets the table go", "voiding an outdated copy is refused and nothing is recorded" (both fail with the guard removed, mutation run), "clearing an outdated copy leaves the newer check". 71 PostgreSQL tests across the parked, two-till, integration, filing and tax-line suites passed; `flutter test test/features` 1919 passed.

#### XORD-047 — Diner prices trusted from the phone
- **Status:** fixed on cloud branch `fix/xord-047-server-priced-diner-orders` (`6e27fcd`), not pushed. Boxes ticked in section 7.
- **Files:** `apps/api/app/Services/DinerOrderPricing.php` (new), `Http/Controllers/Public/PublicOrderController.php`, `Http/Requests/Public/StoreOrderRequest.php`, `Http/Resources/Public/{MenuItem,Combo}PublicResource.php`, `lang/{en,ar}/xorder.php`; `apps/menu/src/{App.vue,components/OrderSuccessModal.vue,composables/useCart.js,composables/useLocale.js}`; tests `tests/Feature/DinerOrderPricingTest.php` (new), `tests/Concerns/BuildsDinerOrders.php` (new), 9 order suites updated.
- **Checks:** full cloud suite 1157 passed; menu build succeeds; no browser check.

#### XORD-048 — Order details do not show the table (widened: the sheet matches the receipt)
- **Status:** committed `c2191fb`, merged into cloud `development` (fast-forward) 2026-11-08, not pushed. Two of three boxes ticked in section 7. Full suite re-run on `c2191fb`: 1186 passed; web build succeeds.
- **Files:** `apps/api/routes/api.php` (`GET dashboard/orders/{order}`, under `can:orders.read`), `Http/Controllers/Dashboard/OrderController.php` (`show`; the list loads `table:id,label`), `Http/Resources/OrderResource.php` (`table_label`; the receipt fields only when `payments` is loaded), `Models/Order.php` (`posTerminal()`), `apps/web/src/pages/dashboard/OrdersView.vue` (sheet fetches details on open; table on the row), `packages/ui/src/i18n/index.js` (`orders.sheet_*`, en + ar), `tests/Feature/Pos/OrderReceiptSheetTest.php` (new).
- **Checks:** `OrderReceiptSheetTest` 5 passed; the order suites 45 passed; full cloud suite **1184 passed** (throwaway `APP_KEY`); `pnpm --filter @xorder/web build` succeeds; browser check against a stubbed API only. **Not done:** a real API in the browser (the local Docker stack runs other code); PostgreSQL (tests are SQLite); tender names are stored in one language, so the payment line shows the name as typed.

#### XORD-058 — A cloud till prints its own invoice number (follow-up)
- **Status:** first fix `db3c2cd`; follow-up `9f3d850`; both on POS `development` (`3052a53`), not pushed. Boxes ticked in section 7.
- **Files:** POS `lib/domain/repositories/repositories.dart` (`OrdersRepository.platformInvoiceNumber`), `lib/data/postgres/postgres_orders_repository.dart`, pass-throughs in `outbox_drain.dart` and `filing_orders_repository.dart`, `fake_repositories.dart`, `unconfigured_repositories.dart`; `lib/app/providers.dart` (`salesDeliveredProvider`, bumped in `applySyncOutcome`); `lib/features/receipt/{receipt_data,receipt_dialog}.dart` (`ReceiptData.numbered`, dialog re-reads); `lib/domain/models/order_record.dart` (`platformNumbered`, `shownInvoice`), `lib/data/postgres/postgres_order_history_repository.dart` (column), `lib/features/history/presentation/{order_history_screen,order_detail_pane}.dart`; tests `test/features/receipt_platform_number_test.dart` (new), `test/data/provisional_invoice_test.dart` (3 new), `test/features/order_history_test.dart` (2 new), `test/data/filing_orders_test.dart` (signature).
- **Checks:** `flutter analyze` no issues; `receipt_platform_number_test` 3 passed; `provisional_invoice_test` 6 passed (PostgreSQL); `order_history_test` 68 passed; three mutation runs each failed as expected. Full `scripts/check.sh` on the branch: analyze clean, unit 3540 passed, PostgreSQL 1247 passed; and on the merge with G2 (`3052a53`): unit 3544 passed, 2 skipped, PostgreSQL 1247 passed, 1 skipped, "All checks passed", test database dropped.
- **No schema change, no contract change.** Not checked by a person on a real till.

#### XORD-062 … XORD-071 — filed from the 2026-11-29 Flutter code review
- **Status:** proposed, not started. Found by reading code (`docs/testing/reports/2026-11-29-flutter-desktop-waiter-review.md`); none reproduced on a till, no box ticked.
- **Where:** XORD-062, 063, 069, 070, 071 are in the uncommitted POS-BE-034 cloud shared-tables tree (`platform_parked_store.dart`, `platform_ops_queue.dart`) and should be fixed before that work leaves `feat/floor-sections-timers`; XORD-064 is the uncommitted force-reset gate plus the committed wizard button; XORD-065, 066, 067, 068 are committed code.
- **Checks run with the review (same tree):** `flutter test` shared_module 2687 passed, cloud 163, offline 865, waiter 21 passed and 2 known machine-dependent failures (`waiter_flow_test.dart`, `mona · linux` vs `macos`); `flutter analyze` 0 errors and 0 warnings in every member, but it exits 1 on Flutter 3.50.1 deprecation infos, so `scripts/check.sh` stops at its first step.
- **Not filed, listed in the report:** M4–M7 and L1–L9 (attribution of replayed edits, outbox starvation, cash-up exponent, POS-BE-034 not READY, and low items).

#### 2026-12-02 — cloud suite run in Docker; XORD-085 filed and fixed (uncommitted)

- **How:** a throwaway test image built on the `xorder-doppler` stack's production image `xorder-app` (PHP 8.3.37, production extensions including `imagick`), plus dev dependencies and the working tree's `apps/api`; no Doppler secrets (tests use `phpunit.xml`'s in-memory SQLite). Steps as CI: PHP lint, `pint --test`, `.env.example` → `.env`, `artisan test tests/Feature`, then the full suite.
- **Results:** lint ok; `pint --test` 695 files pass (after fixing 5 files from this branch that failed it: import order and class names only); `artisan test tests/Feature` 1301 passed; full suite 1400 OK. Front-ends: the project Dockerfile's `assets` stage (`pnpm install --frozen-lockfile`, web, landing, menu) built.
- **Found:** XORD-085 (pager QR test depends on `MENU_PORT`; would fail CI). A first image without `imagick` failed 9 QR tests: an image gap, not a code bug (production installs `imagick`).
- **Not covered:** PostgreSQL (owner decision: cloud tests on SQLite); the running stack itself was not touched.

#### 2026-12-02 — XORD-077 fixed (uncommitted), option 1

- A branch that ever traded (orders, shifts, cash movements, refunds, invoice counter, tills) can no longer be deleted; the owner is told to deactivate it. 8 new tests in `Pos/BranchDeleteGuardTest`, 6 failed first, six mutations caught. Cloud suite 1400 passed on SQLite; web build passes. No migration. Seen on the way, not filed yet: deactivating a branch may not stop its already-paired tills (read, not run).

#### 2026-12-02 — XORD-084 fixed (uncommitted), option 1

- Only a till sale paid in full joins a table's visit; settle refuses a visit whose only open order is a till sale. 6 new tests in `PosTableChecksTest` (42 in the file): 5 failed first, 1 regression guard passed before and after; two mutations (link regardless of payment; drop the settle check) caught. Full cloud suite 1392 passed on SQLite. No migration, no response shape change. Production count: the owner runs it; nothing read from production. Read-only count query written 2026-12-02: `docs/testing/reports/2026-12-02-xord-074-084-production-count.sql` (Q1 open till sales on a visit, Q2 till sales finished unpaid with their visit, Q3 orders the clock closed unpaid); logic checked on SQLite with seeded rows in a temporary test (removed), not run on PostgreSQL or production.
- **Contract written the same day:** POS-BE-034 amendment of 2026-12-02 in `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md` (where POS-BE-034 lives; the cloud copy has no POS-BE-034 section) covering XORD-073, 074, 081 and 084, plus `docs/features/waiter-app/API.md` and `CHANGELOG.md`. Docs only; nothing run.

#### 2026-12-02 — XORD-081 fixed (uncommitted); XORD-084 filed

- **XORD-081 fixed on the cloud:** table idempotency keys are bound to their table (settle replay, op keys), one id twice in a batch is a validation error, and settle refuses a visit with more than one open order. 5 new tests in `PosTableChecksTest` (36 in the file); full cloud suite 1386 passed on SQLite. No migration, no response shape change; one new refusal reason (`multiple_open_orders`).
- **How a till reacts (read in `platform_parked_store.dart` and `platform_settling_orders.dart`, not run):** an ops request refused 422 is retried one op at a time, so a batch with a repeated id now applies instead of being lost; an op whose key belongs to another table is dropped and the cashier told; a refused settle restores the ticket on the payment screen.
- **XORD-084 filed:** an unpaid or underpaid till sale on a seated table stays `NEW` on the visit and is taken for part of the running bill. Owner decision needed. Plan written the same day (three options), nothing built.

#### 2026-12-02 — XORD-066, 067, 068 fixed (uncommitted); XORD-072 filed; XORD-065 needs a plan
- **XORD-068** fixed in the till's waiter link; both boxes ticked by `xorder_waiter_link` tests (33 passed). **XORD-072** filed for the same weakness on the cloud waiter sign-in, waiting on an owner decision (lockout as denial of service on a public endpoint).
- **XORD-067** partly fixed in `TicketEngine.setLineNote`; both boxes ticked by `shared_module` domain tests. Two drafts of the same item stay XORD-065's.
- **XORD-066** fixed in the cloud drain, proven on the till side by `shift_close_drain_test.dart` on PostgreSQL and SQLite; box not ticked (platform totals not checked).
- **XORD-065 not fixed:** a ticket line has no identity of its own. Selection, void, cancel, quantity, note, reprice, line discounts and the saved line events all find a line by `product + options`, which repeats across rounds. A real fix gives each line an id that is saved with parked tickets and events; plan in `docs/testing/reports/2026-12-02-xord-065-line-identity-plan.md`, awaiting approval.
- **Waiter test** `waiter_flow_test.dart` no longer hard-codes `linux`: 23 passed on macOS.
- All mutation-checked. Nothing committed.
- **XORD-066 follow-up (same day):** the close also stops waiting for a refund whose sale is held, and for any record the platform has refused 5 times (`OutboxDrain.closeWaitsForAttempts`), so a stuck record cannot keep a shift open on the platform for good; two more tests in `shift_close_drain_test.dart` (6 passed on PostgreSQL and SQLite, both rules mutation-checked). Platform half read: `PosOrderService::resolveShift` attributes a sale only to an **open** shift, so tills already installed still lose late sales from the shift until updated.
- **Small fixes after the review (uncommitted):** XORD-078 and XORD-080 fixed, each with a test that failed first. The cloud till's offline table queue (`platform_ops_queue.dart`) no longer casts: a wrongly typed field reads as absent instead of emptying the whole file (`platform_parked_store_test.dart` "a queue file with a wrongly typed field keeps every table's rounds", failed first; no XORD number, Medium in the review). Suites after: cloud till 302 on PostgreSQL, 294 + 8 skipped on SQLite; cloud API 1375.
- **Production-readiness review:** XORD-073 … XORD-082 filed (section 7); verdict NO-GO; record in `docs/testing/reports/2026-12-01-pos-waiter-release-readiness.md`.

#### 2026-12-13 — real-use audit on the local stack; XORD-086 … XORD-097 filed

- **How:** the cloud apps used on the local Docker stack as diner, owner and Super Admin (`docs/testing/reports/2026-12-13-real-use-audit.md`); the stack ran with a throwaway `JWT_SECRET` and `LICENCE_SIGNING_KEY` for the test and was put back on its Doppler keys afterwards. Regression run the same day: `docs/testing/reports/2026-12-13-1319-project-test-report.md` (cloud 1400 passed with a test app key; Vitest 55; builds 3/3; POS suites as baseline).
- **Filed:** XORD-086 (tokens not bound to their issuer; local stacks hold the production signing keys, P1) and XORD-087 (owner's price silently reverted by an inherited size group, P1), plus ten smaller items XORD-088 … XORD-097. All proposed, none started, no box ticked.
- **Not covered:** the till and waiter app, delivery and table ordering, WhatsApp checkout, writes beyond menu and orders, licences, dark mode, the English dashboard.

#### 2026-12-13 — tracker review against git

- **What:** every open item from XORD-001 to XORD-097 re-read in this file and checked against git (`git log --all --grep`, `git merge-base --is-ancestor`, `git status`); nothing run, nothing on a till or in a browser. The tracker table now has a row per item to XORD-097, with this date's status.
- **Stale notes corrected by the table:** XORD-001, 041, 042, 044–047, 048 and 058 are in `main` (and `origin/main`), although their notes above say "uncommitted" or "not pushed"; 047 and 048 may already be deployed (production not checked). XORD-073, 074, 080, 081 and 084 are committed on `feat/floor-sections-timers` (`a066a7ff`), not in `main`. XORD-064, 066, 067, 068, 077, 078 and 085 are still only in the working tree.
- **Not in the code:** XORD-036 (`09b47ec6`), 037 (`edc37fda`), 038 (`934ea8d1`) and 040 (`f5c46516`) exist only on old pre-monorepo branches (`pos/…`), not in `main` or this branch; they need a merge or cherry-pick with the `apps/xorder-pos/` prefix, and 036's migration 63 must be renumbered (63 is XORD-044's). The 2026-12-01 readiness report is wrong that 037 is present and that the 036 and 038 branches do not exist.
- **Master boxes left unticked on purpose:** XORD-006, 026 and 029 have every criterion ticked; the master box waits on the owner (006 and 026 name a look on screen; 029 only needs the tick).
- **Later the same day:** XORD-037 (`edc37fda`), 038 (`934ea8d1`) and 040 (`963ba050`, the monorepo copy of `f5c46516`) were brought into the working tree of `feat/floor-sections-timers`, uncommitted: 040 applied cleanly; 037 and 038 by a three-way merge per file under `apps/xorder-pos/packages/shared_module/` (one conflict each: an import list and a constructor's optional fields, kept both sides; package imports renamed `xorder_pos` → `shared_module`). Checks run: `flutter analyze` in `shared_module` 0 errors, 0 warnings (228 infos); `flutter test` `sign_in_test`, `sign_in_only_test`, `receipt_merge_test`, `receipt_document_test` 81 passed; offline `settings_bar_test` 27 passed; full `shared_module` `flutter test` 2744 passed, 79 skipped (2721 earlier the same day). XORD-036 was not brought in (see its row).
- **2026-12-14:** XORD-036 rebuilt as migration 69 (PostgreSQL, same SQL as October's 63) plus `sqliteUpgrades[69]` (two AFTER triggers) so cloud tills number their own sales; `submit`/`voidOrder` read the number back; receipt, history and detail show it. Checks are listed under XORD-036 in section 7. Not run: the POS PostgreSQL suites (no consent asked for this run).
- **2026-12-14, later:** with the owner's consent, the POS PostgreSQL suites ran on local PostgreSQL 16 (throwaway `xorder_pos_test_d0cb9620`, dropped 1 of 1). `scripts/check.sh` as written stops at its first step because `flutter analyze` exits 1 on info-level notes (228, 0 errors, 0 warnings), as noted 2026-11-29; a scratch copy identical except `flutter analyze --no-fatal-infos` ran every phase: shared_module unit 2750 passed, 2 skipped; PostgreSQL 1166 passed, 1 skipped, 0 failed; offline 867 + 6; cloud 191 + 114; waiter_link 33; waiter 23; SQLite phase 419 passed, 16 skipped and 246 passed, 8 skipped; "All checks passed." The XORD-029 shared-database failures (505 failed on 2026-11-07) did not recur. Then, on the owner's go, `apps/xorder-pos/scripts/check.sh` itself now runs `flutter analyze --no-fatal-infos` (uncommitted): checked that it exits 0 on the current tree (infos only) and 1 with one temporary warning added (`unused_local_variable`, file removed after); `bash -n` syntax check passed. The full script was not re-run after the edit: its only difference from the scratch copy that passed is the absolute `cd`.
- **Also out of date:** the root `CLAUDE.md` says no remote is configured; `origin` points to GitHub.
- **2026-12-14, XORD-098 fixed (till half, uncommitted):** checks run: `flutter analyze --no-fatal-infos` in `shared_module` (228 infos, 0 errors/warnings, as before) and `xorder_pos_cloud` (no issue in the changed files); `POS_TEST_ENGINE=sqlite flutter test test/data/cloud_sync_behind_test.dart` 7 passed (4 failed with the fix mutated out); `shared_module` `sync_pill_test` + `localisation_test` 21 passed; cloud `platform_bundle_behind_test`, `terminal_rejected_test`, `till_status_bar_test` 26 passed; full suites: cloud till 187 passed, 11 skipped; cloud till on SQLite 306 passed, 8 skipped; `shared_module` 2752 passed, 80 skipped. PostgreSQL, on the owner's go the same day: `apps/xorder-pos/scripts/check.sh` on local PostgreSQL 16 stopped in the `shared_module` integration phase at 1165 passed, 1 skipped, 1 failed: `branch_sales_test.dart` "every terminal of the branch is listed, zeros included, and only this branch" timed out after 30 s (the next setUp then hit a foreign-key error); re-run alone, the file passed 8/8, so it is classed flaky (the phase took 48 min with the till and Docker running). The phases `check.sh` skipped after that were run with the script's own commands from a scratch copy: offline 867 + 6, cloud 193 + 121 (PostgreSQL, includes the 7 new `cloud_sync_behind_test` tests), waiter_link 33, waiter 23, SQLite phase 419 passed, 16 skipped and 253 passed, 8 skipped; "All checks passed." Seen on the running till (macOS debug build, local stack): with a temporary forced throw (removed after, checked by grep) the pill read "● لم تُحدَّث الإعدادات · 0 في الانتظار" and the console `sync ✗ bundle v24 not applied: …`; without it, the next launch applied v24 and the pill read "تمت المزامنة".
- **2026-12-14, ELMENZLAWY on the local stack:** XORD-098 … XORD-101 filed (section 7). A PIN set from the dashboard was seen to reach the cloud till only after the till was re-paired on a fresh data file (old terminal revoked, its 4 Dec shift force-closed from the dashboard with counted = expected, variance 0); a second dashboard change then reached the running till through "Sync now" without a restart, the old PIN was refused and the new one accepted. Manual checks in the running apps, not automated: no box ticked.
- **2026-12-14, real-user E2E (cloud plan):** XORD-102 … XORD-132 filed (section 7); report `docs/testing/reports/2026-12-14-real-user-e2e.md`. Still broken there: XORD-034, 057, 059, 065, 083, 087, 092, 094, 096, 101. XORD-062, 063, 069, 070 and 071 have passing tests in `apps/xorder_pos_cloud/test/data/platform_parked_store_test.dart` (cloud SQLite `test/data` run: 253 passed, 8 skipped), but the code is uncommitted and the criteria have not yet been matched to those tests, so no box is ticked. XORD-028's status is stale: the till supports tax-inclusive prices, but the cloud bundle never sets `tax_mode`. Local data left: tenant 3 with LIC-2026-0003 (issued by the onboarding default, XORD-124); cashier1's PIN overwritten; terminal 2 re-claimed.

- **2026-12-14, owner decisions (in chat, "go with your picks"):** XORD-102: a card or wallet tender may never exceed the amount due; only cash gives change (till and platform). XORD-120: the platform requires an acting user only from tills whose build sends one; older tills keep working. XORD-034: keep the Refund button for a cashier and ask for a supervisor PIN on press; fix the comments and tests to say so. XORD-043: cash movements count as money history (a terminal with any pay-in or pay-out cannot be deleted). XORD-055: the till syncs staff at once when an unknown username tries to sign in, and the dashboard says tills pick changes up on their next sync. XORD-083: show tax and service on the diner menu for table orders. XORD-087: both, lock the price in the form and refuse it with a 422. XORD-072: per-username lockout capped at 15 minutes, one answer for a wrong PIN and a missing permission. XORD-023: interface language per user. XORD-136: no cash rounding, totals stay exact (close as decided). XORD-008: no second PIN. XORD-013: delete only products in no other category; unlink the rest. XORD-027: repair on the next sync, with an audit line. XORD-041: web dropdown height 44 px. Still open: XORD-011, 015 stage 2, 022, 065. Commits: none; all work stays uncommitted for review. Triage: `docs/qa/2026-12-14-open-items-triage.md`.

- **2026-12-14, cloud batch 2 (uncommitted, re-run by the main session):** `php artisan test --filter 'InheritedSizeGroupPriceTest|WaiterSignInLockoutTest|WaiterWireTest|ReportTest|PosProvisioningTest|VariantPricingTest'` with a throwaway `APP_KEY`: 118 passed. Worker's full suite: 1438 passed; `pnpm build`: 3 of 3. Ticked: XORD-087 (`UpdateMenuItemRequest` refuses a price an inherited size group sets, via `Http/Requests/Concerns/InheritedSizePriceValidation.php`; `ItemForm.vue` locks the field; creating an item still takes the size price silently), XORD-072 (`Support/WaiterSignInLimiter.php`: per-username and per-device counts, doubling lockout 60 s to 900 s, a right PIN without `pos.operate` now answers 401 `PIN_WRONG`; `WaiterWireTest` changed on purpose; `docs/features/waiter-app/API.md:16,40` and `POS_TO_BACKEND.md` ~2313-2321 still describe the old 403), XORD-125 (`ReportService::matchingOrders` counts only COMPLETED; the two reports still use different money bases, Arabic and English names of one dish count separately, `InsightsController` has its own rule), XORD-043 (`PosProvisioningService::shiftTraded` counts cash movements; `pos_cash_movements.pos_shift_id` may lack its own index, PostgreSQL unverified), XORD-132 (`AuditLogger::requestWaiter()`). Not ticked: XORD-124 (UI only; the server always issues a licence by the 2026-09-05 decision), XORD-088 (wording only), XORD-092 (not reproduced; needs a decision). Nothing seen in a browser.

- **2026-12-14, till batch 1 (uncommitted, re-run by the main session):** `flutter test test/domain/discount_repricing_test.dart test/domain/tender_cap_test.dart test/features/payment_non_cash_cap_test.dart test/features/cloud_setup_collapsed_test.dart test/domain/ticket_engine_test.dart` (shared_module): +73 all passed; `POS_TEST_ENGINE=sqlite flutter test test/data/cloud_datastore_test.dart` (cloud): +5 all passed. Worker's `scripts/check.sh` against a local PostgreSQL: exit 0 (shared +2775 unit, +1166 PostgreSQL; offline +867, +6; cloud +195, +121; waiter_link +33; waiter +23; SQLite +419, +255). Ticked: XORD-133 (`setup_controller.dart` `_seedLocalDefaults` needs the admin password only off the embedded path; `SqliteDatabase` `onOpen` upkeep plus `seedCloudDefaultsOnOpen` in `cloud_datastore.dart` heal tills in the field; order types already fell back to `OrderTypeConfig.seeded`, `providers.dart:1428`), XORD-103 (`TicketEngine._repriced` re-prices every discount after any base change; `AppliedDiscount.ceiling`, parked codec `ceiling_minor` additive; also fixed: the order-discount base counted voided lines), XORD-102 (`addTender` refuses `NonCashAboveDue`; the payment screen shows the refusal; `ticket_engine_test` "overpayment produces change" now marks its tender as cash). Open from this batch: a percentage that grows with quantity is not re-checked against the cashier's limit or a supervisor's approval (owner decision); parked tickets re-price only on their next change; the payment screen still previews "CHANGE DUE" for a card over-entry before refusing. XORD-109 is blocked: `outbox_drain.dart` holds every refund by amount as `REFUND_HAS_NO_LINES` (~1054) because `StoreRefundRequest.php:40` requires `lines`; the amendment to POS-BE-010 in `POS_TO_BACKEND.md` (~2003) has no READY answer. **Risk created by fixing XORD-133:** a cloud till can now issue a refund by amount that takes cash from the drawer and never reaches the platform.

- **2026-12-14, owner decisions (second round):** XORD-109: the platform accepts a refund by amount (additive API change), and the till sends it; the platform deploys before the till update. XORD-103 follow-up: a discount that grows past the cashier's limit or past what a supervisor approved goes back for approval before payment.
- **2026-12-14, cloud batch 3 (uncommitted, re-run by the main session):** `php artisan test --filter 'WhatsappTableOrderTest|WhatsappPendingOrderTest|PosShiftActorTest|DinerTableQuoteTest|MenuShellTest|TableTest'`: 93 passed; `pnpm build`: 3 of 3. Worker's full suite: 1463 passed. Ticked: XORD-119 (pending WhatsApp table orders are linked to the visit; accept joins the bill via `Dashboard\OrderController::joinTableBill()`; the emptied order becomes CANCELLED with `pos_meta.merged_into_order_id`, so a table bill counts once; settle answers 422 `REFUSED` `reason: pending_orders` while one waits; additive: `OrderResource.merged_into_order_id`, `pending_order_table_closed`), XORD-120 (`PosShiftService::actor()` already checks a sent user's capability: 403 `POS_CAPABILITY_MISSING`; unknown, suspended or foreign users 422), XORD-083 (`POST /api/public/restaurants/{slug}/orders/quote`, priced by `WaiterCheckService::quoteRound()` through `PosPricingEngine`; the cart shows subtotal, service, tax and total), XORD-129. Open from this batch: the till turns `pending_orders` into a generic "settle failed" (`platform_settling_orders.dart:79-83`); the merged-order representation (CANCELLED plus `merged_into_order_id`) needs owner sign-off; a void or expiry leaves a pending order on a dead visit for staff to reject; the `finishVisit` guard runs outside `finish()`'s lock; in "both" mode the WhatsApp message carries the untaxed total; `/r/{slug}/o/{token}` has the same missing route as XORD-129 had. Lock order reviewed by reading only (PostgreSQL unverified).

- **2026-12-14, cloud batch 4 (uncommitted, re-run by the main session):** `php artisan test --filter 'PosRefund|RateLimitBucketsTest|WaiterWireTest'`: 73 passed; `pnpm test` (vitest, already in the repo since `b9ab615a`): 68 passed; `pnpm build`: 3 of 3. Worker's full suite: 1485 passed. XORD-109 platform half: `POST /api/pos/refunds` accepts an order-level `amount_minor` with `lines` empty or absent (null means a line refund, as before); capped at what was paid less what was refunded (`REFUND_EXCEEDS_SOLD`); `order_items.refunded_quantity` untouched; shift refunds include it; idempotency hash unchanged when no amount is sent; written into `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` under §010 as READY; the POS copy of that file is stale. Rollout: platform first; the till keeps holding by-amount refunds until it reaches a platform with this build. Asymmetry: a refund by line is still capped at the order total, by amount at what was paid. XORD-082: each route group names its own throttle bucket (limits unchanged); buckets are still per IP, and the auth and landing routes still share one. XORD-023: the language toggle shows for every restaurant; the restaurant default only seeds a browser with no saved choice; `pickAlternate` avoids showing an Arabic name twice. XORD-061: the count gap is `MenuItem::count()` (plan limit, stats, My Plan) against the items list, which hides items under inactive or deleted categories; not checked against that tenant's data.

- **2026-12-14, cloud batch 5 (uncommitted, re-run by the main session):** `php artisan test --filter 'CategoryDeleteTest|PosCatalogRelationTest'`: 8 passed; `pnpm test`: 84 passed. Worker's full suite: 1490 passed; `pnpm build`: 3 of 3. XORD-013: `CategoryController::deleteWithProducts()` deletes each product as a model inside the transaction, so every deletion is audited (`menu_item.deleted`); the warnings name the category and product count. Still open there: combos that point at a soft-deleted item, and the till's `pos_products.category_id ON DELETE RESTRICT`. XORD-049: the Live board the item asked to link to was retired; a restaurant with table QR ordering and no till has no way to finish a visit (`POST tables/{table}/visit/finish` has no caller in the web app). XORD-053: the button now pales only while sending or when nothing can be ordered; system-mode button text uses `--on-accent` (a guess at the original sighting). XORD-054 and XORD-059 are till code and move to a till batch (the triage listed them under cloud by mistake).

- **2026-12-14, cloud batch 6 (uncommitted, re-run by the main session):** `php artisan test --filter 'WaiterWireTest|MenuShellTest|PosTableChecksTest'`: 92 passed; `pnpm test`: 94 passed. Worker's full suite: 1493 passed; `pnpm build`: 3 of 3. **New migration** `2026_12_14_000100_add_options_ar_to_order_items_table.php` (additive nullable JSON `order_items.options_ar`, `hasColumn` guard; PostgreSQL reviewed by reading only; runs on production at the next push of `main`). Also added: route `/r/{slug}/o/{token}` (`MenuShellController::legacyTracking`, `MenuShellTest` 2 cases) and `apps/menu/src/lib/entryRoute.js` so the menu app opens the tracking page on that path (`entryRoute.test.js`, 3). XORD-140 filed (Arabic revoke-licence button).

- **2026-12-14, till batch 2 (uncommitted, re-run by the main session):** `flutter test` on `discount_reapproval_test`, `payment_discount_growth_test`, `payment_pending_orders_test`, `sign_in_staff_refresh_test`, `close_shift_blind_test`, `refund_sheet_test`, `parked_ticket_codec_test` (shared): +109 all passed; `platform_settling_orders_test` (cloud): +16 all passed. Worker's `scripts/check.sh`: exit 0 (shared +2822 unit, +1167 PostgreSQL; cloud +199, +121; SQLite +420, +259). Done: XORD-103 follow-up (`AppliedDiscount.agreedAmount`/`agreedBase`, parked keys `agreed_minor`/`agreed_base_minor` additive; payment refuses `DiscountNeedsApproval` when a discount grew past what was agreed in amount or share and the payer cannot give it alone; supervisor override then retry); XORD-102 preview (no change line for non-cash); XORD-119 till half (`TableHasPendingOrders` from 422 `REFUSED` `pending_orders`; the payment screen says how many orders wait). **Risk created by XORD-107:** a 0.00 counter sale on a cloud till now reaches the platform as an open, unpaid order (drain sends `payments: []`; platform needs total > 0 for PAID); needs an additive platform change. Owner sign-off needed: every cashier counts blind (XORD-134); refund approval is asked on Issue inside the sheet, not on the Refund button (XORD-034). Gap found: cloud table checks rebuilt from the platform carry no discounts (`platform_parked_store.dart` ~1063). Incident: the worker ran `pkill -f flutter_tester`, which may have killed a test run in another project on this machine.

- **2026-12-14, till batch 3 (uncommitted, re-run by the main session):** shared `cloud_api_locale_test`, `start_database_unavailable_test`: +20 all passed; cloud `cloud_refunds_test`, `outbox_drain_test`, `cloud_provisioning_owner_test`, `platform_reachable_test`, `cloud_sync_behind_test`, `cloud_orders_wiring_test`: +40 ~4 all passed; `POS_TEST_ENGINE=sqlite flutter test --concurrency=1 test/data/cloud_refunds_test.dart`: +20 ~2 all passed. Worker's `scripts/check.sh`: exit 0 (shared +2829, +1168 PostgreSQL; cloud +207, +127; SQLite +420, +270). XORD-109 till half: refunds held as `REFUND_HAS_NO_LINES` (including those held by older builds) are picked up again and sent once the platform accepts them; a line refund's payload and idempotency hash are unchanged. Risks: held refunds re-send every pass with no backoff if the till ships first; a late refund is attached to its already-closed shift on the platform, changing that shift's refund totals; the partial index `pos_sync_outbox_pending_idx` no longer matches the pending query. XORD-101 side effect: `X-Locale` goes on every POS call. The POS copy of `BACKEND_TO_POS.md` got the XORD-109 amendment; six other hunks still differ between the two copies.
- **2026-12-14, owner (XORD-107):** a 0.00 bill must need a supervisor's approval to close and should carry customer data for reporting; design question on whether customer details are required is with the owner.

- **2026-12-15, free bills, table discounts, batches 4–5 (coordinator):** owner rules: a 0.00 bill closes only as a free bill with supervisor PIN, reason and recipient (staff member for a staff meal, customer name + phone otherwise); table-check discounts added to the platform (new `line_discount`/`order_discount` ops on `POST /api/pos/tables/{table}/ops`, amendments in the cloud `BACKEND_TO_POS.md`, READY, platform deploys first) and to the till (sent as state diffs, rebuilt from the check). No cloud migration; till migration 70 (`pos_order_free_bills`, `free_bill` reason scope) with its `sqliteUpgrades` entry. XORD-141 found and fixed: cloud tills now migrate their file on every open (without it migration 70 would never reach an installed cloud till). Verification fix: `outbox_drain_test` and `free_bill_drain_test` use the shared PostgreSQL test database but were untagged, so `scripts/check.sh` ran them concurrently (42P01 / 40P01 deadlocks, 8 failures); both now carry `@Tags(['integration'])`. Open risks: platform has no per-person discount ceiling (self-approval possible on the wire; the till's PIN is the guard); agreed discount amounts live in till memory only; a migration that always fails now blocks a cloud till until a fixed build; XORD-137/142 need an owner decision on storing "is owner"; an orphaned `flutter_tester` (pid 66044, parent launchd, 8 h idle) was left running.

- **2026-12-26, full test run (owner asked "Re-run full tests"; PostgreSQL suites consented in the session):** branch `feat/floor-sections-timers` @ `baacf5a6` plus the uncommitted working tree (448 paths). Results, all real output: cloud API `php artisan test` (SQLite `:memory:`) **1,623 passed, 9,806 assertions, 0 failed** (1,400 / 7,784 on 2026-12-14); Vue `pnpm test` **120 passed** (16 files; 55 on 2026-12-14); Vue `pnpm build --force` 3 of 3 (landing, menu, web) after `pnpm@9.12.0 install --frozen-lockfile` restored missing `node_modules` in `apps/web` and `apps/landing` (lockfile unchanged; first attempt failed on the missing folders, an environment fault); POS `scripts/check.sh` **"All checks passed."** in 24 min 31 s: analyze 0 errors 0 warnings; `shared_module` unit 2,931 passed 2 skipped, PostgreSQL 1,188 passed 1 skipped; offline 868 / 6; cloud 235 / 180; waiter link 33; waiter app 25; SQLite (cloud till) 422 / 345 passed, 16 / 8 skipped; test database dropped 1 of 1. Harness `verify.sh` exit 1: 420 stale doc citations (422 on 2026-12-14), docs only. **Effect on this tracker:** XORD-029 master box ticked (criterion was "`scripts/check.sh` green on a fresh database"). No other box changes: every row whose fix was proven by a named test still passes in this run, and every open row is held by something a test run cannot settle (owner decision, a real till, keyboard, paper or phone, platform totals, or deploy). Not covered: cloud behaviour on PostgreSQL (the cloud suite runs on SQLite only), POS `integration_test/`, anything on a real device. Report: `docs/testing/reports/2026-12-26-project-test-report.md`.

- **2026-12-27, Table 10 payment failure (owner screenshot; "Fix Table 10 bugs", then "Support them"), uncommitted:** **XORD-148** fixed (a recorded sale's id stayed live when the receipt was closed by the idle lock or Switch user; the next table's payment reused it and the platform answered "Already used"): ticked by `packages/shared_module/test/features/payment_new_sale_id_test.dart` (3); shared suite 2961 passed, 84 skipped. **XORD-149** fixed with a POS-BE-034 amendment (custom amounts on platform table checks, till wire only, `pos.price_override`): ticked by `PosTableCustomLineTest` (9) and `platform_table_custom_line_test` (8); platform suite 1657 passed, cloud-till suite 290 passed; SQLite only, not tried on the running till. **XORD-147** (till taxes every service charge) and **XORD-150** (combo on a platform table, by reading) filed, open. After a till restart Table 10 got a new sale id but was refused as `payment_total`: **XORD-151** filed and fixed the same day (table tickets kept the device-default tax settings), ticked by `platform_table_tax_settings_test` (2) and `adopt_tax_settings_test` (1).
- **2026-12-28, cashier simulation (shift 2), no code:** **XORD-152** filed, open (dine-in refunds refused by the platform with 422, root cause confirmed in `docs/harness/investigations/dine-in-refund-422-line-not-on-order.md`). Other findings from the simulation (F1, F16, F17, F19; F8 is now XORD-154) are in `docs/testing/reports/2026-12-28-cashier-simulation.md` and not yet filed here.
- **2026-12-28, XORD-152/153/154 fixed (uncommitted):** platform stamps the till's line keys on a table-settled sale when the till reports it (`PosOrderService::stampTableLineKeys`, all-or-nothing match); till re-sends a slim report before a table line refund, spreads the refund total over its lines (largest remainder), and refunds a share of the order's own total. Independent review: no blocker; S1 (failed relink → permanent hold) and S3 (negative last line) fixed with tests. Open: refunds already held keep the old amount (owner decision), and a `relink_only` guard so a relink can never create an order (follow-up). Checks: cloud 1792 passed; `scripts/check.sh` all checks passed.

### 8.4 Not yet in the project

- **Cloud migrations in the uncommitted tree (2026-12-26), to review for PostgreSQL before any push to `main`:** `2026_12_14_000100_add_options_ar_to_order_items_table`, `2026_12_15_000100_add_qr_design_to_restaurants_table`, `2026_12_15_000200_create_dynamic_qr_tables`, `2026_12_15_000300_add_pager_token_to_pos_terminals_table`, `2026_12_15_000400_add_terminal_received_index_to_orders_table`. Proven on SQLite only. **Read-reviewed 2026-12-26 (no PostgreSQL run):** all additive, none drops or rewrites data. Four are low risk: two nullable JSON columns without default (catalogue-only), two new empty tables, and a `pager_token` column on the small `pos_terminals` table with a unique index and a backfill in the same transaction. One needs a decision: `000400` builds a plain (not `CONCURRENTLY`) index on `orders`, which blocks every order write for as long as the build takes; production row count unknown. Options: deploy at a quiet hour, or rewrite it with `CREATE INDEX CONCURRENTLY` and `$withinTransaction = false` (no precedent in this repo yet). **Owner decision 2026-12-26: keep it as is and deploy at a quiet hour, when no orders are coming in**; recorded as a pending WARN in the release checklist (`apps/xorder-cloud/.claude/skills/release-check/SKILL.md`, section A2).

- **Nothing is committed or pushed** (2026-10-25; out of date since: see the 2026-12-13 tracker review in 8.3). A push to `xorder-cloud` `main` deploys to production and needs `/release-check` first; that working tree also holds about 87 unrelated restyle files.
- **Feature documentation:** written for `content-languages` (`docs/features/content-languages/`, state `drafted`). Not updated (`/project-documentation update`) for the other affected features. The harness has a rule (`.claude/rules/licences.md`) and a memory for the licence decisions.
- **Migrations to review before any real deployment:** cloud `2026_10_25_000100_create_pos_licence_activations_table`; POS 53, 56, 57, 58, 59, 63. All additive (58 adds nullable columns and two CHECK constraints on a table of one row per restaurant; 59 appends one capability to the `owner` role). The local Docker database has had the cloud one applied.
- **Open decisions:**
  - XORD-002: drive-thru entitlement; order-time check.
  - XORD-005: receipts and kitchen tickets for mirrored Arabic names; the form-refresh criterion.
  - XORD-008: second PIN against the new Admin Mode password.
  - XORD-011: six questions.
  - XORD-013: shared products.
  - XORD-015: override policy.
  - XORD-017: cloud device counting.
  - XORD-022: approve the menu hierarchy after the mapping; which proposed destinations do not exist yet.
  - XORD-023: interface language decoupling (per user or per restaurant).

- **2026-12-15, XORD-065 fixed and XORD-067 completed (POS, uncommitted, owner's go "Yes, start XORD-065"):** each ticket line has its own id; engine acts, settlement rows, parked tickets, cloud-table lines, the cart and the waiter wire (additive `id` / `line_id`) use it. Checks run: baseline before the change `flutter test` in `shared_module` 2906 passed, 84 skipped; after it `apps/xorder-pos/scripts/check.sh` on local PostgreSQL 16 (fixture database `xorder_pos_test_d0cb9620`, dropped by the script) — shared unit 2931 passed, 2 skipped; PostgreSQL 1188 passed, 1 skipped; offline 868 + 6; cloud 235 + 180; waiter_link 33; waiter 25; SQLite phase 422 + 16 skipped and 345 + 8 skipped; "All checks passed.", 0 analyzer errors or warnings. New tests: `test/domain/line_identity_test.dart` (20), waiter-backend group "one line of two of a dish (XORD-065)" (4), `postgres_integration_test.dart` two-rounds settlement (PostgreSQL and SQLite, mutation-checked), `cart_discount_test.dart` two-rounds selection, `apps/xorder_pos_cloud/test/data/platform_parked_store_test.dart` stable ids across reads. Three cart tests changed to expect line ids instead of keys. **XORD-143** filed (single-line void on cloud tables not sent to the platform, by reading).
- **2026-12-29, task review (`docs/testing/reports/2026-12-29-xorder-tasks/`), filed XORD-155 to XORD-177; 155 to 158 fixed the same day on the owner's go, the rest open:** operational findings from the G, F and D reviews. Each was reproduced by a test in `docs/testing/reports/2026-12-29-xorder-tasks/repro/` except where the row or the report says "read"; the 17 server repro tests were run again on the final code, 15 still show the problem. The other two were G-06 (sales figures differ between Home and Orders, refunds not subtracted), **fixed the same day on the owner's decision** (`DaySales`, `ReportRefunds`; `DashboardStatsTest`, `ReportTest`), so it has no number.
- **2026-12-29, XORD-155 and XORD-156 fixed (uncommitted):** additive `client_key` on the public order route and `order_rounds`. Checks on the project: API 1833 passed, `vitest run` 342 passed, `pnpm build` 3 of 3.
- **2026-12-29, XORD-157 and XORD-158 fixed in the till (uncommitted):** no API or schema change, any rollout order. Test results: `docs/features/till-payment-not-lost/TEST_REPORT.md`.
- **2026-12-29:** filed XORD-178 and XORD-179, both open. Final report of the task review: `docs/testing/reports/2026-12-29-xorder-tasks/REPORT.md`.
- **2026-12-29:** filed XORD-180, XORD-181 and XORD-182, all open, from running the waiter app and the cloud till together in apksim. UX review in the same report: `docs/testing/reports/2026-12-29-waiter-apksim/REPORT.md`.
- **2026-12-29:** filed XORD-183, open, found while replacing the sales card on WhatsApp-only dashboards (`docs/features/dashboard-pos-orders/CHANGELOG.md`).
- **2026-12-29, XORD-183 fixed (uncommitted):** cloud API and dashboard only, no migration. API 1836 passed, `vitest run` 356 passed, `pnpm build` 3 of 3; seen in a browser on a temporary SQLite database (accept: badge stays 3, no sound; new order: badge 4, one sound).
- **2026-12-29, XORD-161 fixed in the waiter app (uncommitted):** no wire, server or till change, any rollout order. Waiter app tests: 72 passed.
- **2026-12-29, XORD-182 fixed (uncommitted):** Android Gradle Plugin 9.5.3, Kotlin 2.4.21 and Gradle 9.9.1 in both till apps. Debug builds pass in both.
- **2026-12-29, XORD-180 and XORD-160 fixed (uncommitted):** XORD-180 is till only. XORD-160 needs the server first, then the tills; no migration. Till check 7,114 passed, 34 skipped; server 1,848 passed. Filed XORD-184, open.
- **2026-12-29, XORD-181 fixed (uncommitted):** till only, any rollout order. Also fixed on both tills: a receipt that joins rounds of one dish keeps its extras, note and Arabic name. Full till check: every stage passed. Filed XORD-185 and XORD-186, open.
- **2026-12-29, XORD-185 investigated (no code changed):** cause confirmed, plan waiting for approval. Filed XORD-187, open.
- **2026-12-29, XORD-159 fixed (uncommitted):** cloud API and dashboard only, no migration. API 1,855 passed, `vitest` 366, build ok. Filed XORD-188, open.
- **2026-12-29, XORD-184 fixed (uncommitted):** cloud API only, no migration. API 1,859 passed. Filed XORD-189 and XORD-190, open.
- **2026-12-29, XORD-185 and XORD-187 fixed (uncommitted):** tills only. Pay or clear held takeaway bills with sent items before updating a cloud till; update all Offline tills of a branch together. Every test passes. Filed XORD-191, XORD-192 and XORD-193, open.
- **2026-12-29, XORD-194 fixed (uncommitted):** till only, no migration, any rollout order. Till suites run in lanes (shared, Offline, cloud, waiter; PostgreSQL and SQLite): all pass except five tests that expect old screen wording (`start_gate_test`, `setup_owner_step_ui_test`, `option_groups_ui_test`, `supplier_ledger_ui_test`, `postgres_wiring_test`); the first four fail the same without this change, the fifth is a reworded connection message. Filed XORD-195, open.
- **2026-12-30, XORD-196 filed and fixed (uncommitted):** cloud API and dashboard, no migration, no till change. API 1,866 passed, `vitest` 369, build ok.
- **2026-12-30, XORD-197 filed and fixed (uncommitted):** cloud till only, no server change, no migration, any rollout order. `platform_table_move_test` 21 passed, cloud app 398 passed and 15 skipped, both in a scratch copy: the shared till does not compile in place (unfinished tender-account-links), so `scripts/check.sh` was not run.
- **2026-12-30, XORD-198 filed and fixed (committed `1d2e6705`):** cloud only, no migration, no till change; POS-BE-033 stays PROPOSED with the new required field written into both ledger copies. `PosIncomingTest` 25 passed, whole API suite 1,885 passed, on SQLite.
- **2026-12-30, XORD-199 to XORD-211 filed, all open:** the remaining findings of the security review of the new routes and of the review of the XORD-198 fix. None is a blocker and none crosses restaurants. All were found by reading, none is reproduced by a test, and no code was changed. XORD-199 (3-decimal currencies) matters only if a restaurant uses one: not checked. XORD-203 and XORD-211 need an owner decision before any fix.
- **2026-12-30, XORD-199 investigated, confirmed, not fixed:** root cause is a fixed ×100 on the diner order path (three places); live on `main`. Whether a live restaurant uses a 3-decimal currency is still not checked.
- **2026-12-31, XORD-199 fixed and committed:** cloud API only, no migration, any rollout order, identical for 2-decimal currencies. `DinerTableQuoteTest` 12 passed, whole API suite 1,888 passed, on SQLite. Filed XORD-212, open.
- **2026-12-31, XORD-200, XORD-201 and XORD-210 fixed and committed:** cloud API only, no migration, no till change, any rollout order. Whole API suite 1,893 passed on SQLite. Plan and result: `docs/harness/investigations/XORD-200-201-210-fix-plan.md`.
- **2026-12-31, XORD-202 partly fixed and committed, XORD-203 decided, XORD-213 filed:** the move repeat is refused when it names a table the party is not at (tested); the simultaneous-settle answer is changed but cannot be tested on SQLite, so the box stays open. XORD-203: the owner chose to tie handhelds to a branch; described in `docs/features/waiter-handheld-branch/FEATURE.md`. Whole API suite 1,894 passed.
- **2026-12-31, XORD-203 fixed and committed:** waiter phones tied to a branch; new dashboard page "Waiter phones". Whole API suite 1,914 passed on SQLite.
- **2026-12-31, payment-method accounts built on the till and committed, XORD-214 and XORD-215 filed:** till migration 72; all tills of an offline branch update together. Till suites pass on PostgreSQL and SQLite (`docs/features/payment-method-multiple-accounts/TEST_REPORT.md`). `postgres_wiring_test` was failing on `main` with an outdated message; corrected. XORD-208: the payment-method accounts part is corrected, the rest is open.
