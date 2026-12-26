# QR code builder — test report (dynamic-qr)

Date 2026-12-15 · macOS, PHP 8.3 (gd, imagick), Node 24 · base monorepo `baacf5a6` plus a dirty tree (this feature and unrelated uncommitted work on `feat/floor-sections-timers`). Test env: throwaway `APP_KEY` / `JWT_SECRET` on the command line; no `.env` read or written; SQLite `:memory:` only. No real database touched, no migration run outside the test suite.

## Commands and real results
| Command (from `apps/xorder-cloud/apps/api` unless noted) | Result |
|---|---|
| Baseline before any edit: `php artisan test --compact` | `{"result":"passed","tests":1540,"passed":1540,"assertions":9216,"duration_ms":161555}` |
| `php artisan test tests/Unit/QrDesignTest.php tests/Feature/QrDesignTest.php tests/Feature/DynamicQrTest.php tests/Feature/DashboardQrTest.php tests/Feature/PagerQrTest.php` (after review fixes) | `{"result":"passed","tests":67,…"duration_ms":6756}` |
| Full suite after the review fixes: `php artisan test --compact` | `{"result":"passed","tests":1598,"passed":1598,"assertions":9511,"duration_ms":101405}`, exit 0 (1540 + 58 new) |
| After the browser-check fixes: QR unit/feature + DynamicQr + DashboardQr + PagerQr + Table tests | `{"result":"passed","tests":90,"passed":90}`; `pint --test` on `QrCodeService.php` and `tests/Feature/QrDesignTest.php`: passed |
| Full suite after the browser-check fixes: `php artisan test --compact` | `{"result":"passed","tests":1599,"passed":1599,"assertions":9514}`, exit 0 (one new test) |
| After the browser-check fixes, `apps/xorder-cloud`: `pnpm --filter @xorder/web build` and `pnpm test` | `✓ built`; `Test Files 16 passed (16)`, `Tests 106 passed (106)` |
| `./vendor/bin/pint --test` on the 17 PHP files created for this feature | after the review fixes: one style failure in `tests/Feature/QrDesignTest.php` (import order), fixed with `pint` on that file only; re-check `{"tool":"pint","result":"passed"}`, and that file re-run: `{"result":"passed","tests":26,"passed":26,"assertions":145}` |
| `apps/xorder-cloud`: `pnpm test` (Vitest) | `Test Files 16 passed (16)`, `Tests 106 passed (106)` (includes `qrPrint.test.js` 7 and `qrb.test.js` 3) |
| `apps/xorder-cloud`: `pnpm --filter @xorder/web build` | `✓ built`; the >500 kB chunk warning predates this change |
| Workspace: `bash scripts/harness/verify.sh` | exit 1 with 414 `PROBLEM` lines, none in this feature's docs (5 found in them were fixed; 419 → 414) |
| Scratch render (not a test): every style × eye × gradient preset, SVG and PNG, PNG with a merged logo | 24/24 rendered; an independent reviewer's sweep: `renders=96 failures=0` |

Notes on the runs: one earlier full run was stopped and discarded because an independent reviewer ran tests at the same time and a test of mine looped forever (an arrow function capturing the candidate list by value in `test_a_deleted_code_is_never_issued_again`); it was fixed and everything above was re-run afterwards.

## Review
An independent read-only review found 9 items. Fixed and covered by new tests: a table id written unchecked on menu codes (`test_a_table_id_sent_alone_to_a_menu_code_is_never_stored`), scan days in UTC instead of the restaurant's day (`test_scans_are_counted_on_the_restaurants_own_day`), a logo URL on another host (`test_a_look_alike_uploads_path_on_another_host_is_refused`), an overstated "byte-identical" claim (`test_no_design_output_is_byte_identical_to_the_pre_feature_code`), and the public diner QR now tested as plain. Fixed without an automated test: nested-SVG stretching in four views, error toasts, per-request logo cache, router comment, inactive tables in "print selected". Left for the owner: finding 6 (read scope of `qr-templates`), finding 7 (BR-6 vs §9 contradiction), finding 9 (database sessions on `/q/`, production `SESSION_DRIVER` UNVERIFIED).

## Browser check (2026-12-15, after owner approval to migrate locally)
**Environment.** This checkout has no dev database (`apps/api/.env` and `database/database.sqlite` do not exist), so nothing was migrated "in place". Instead a throwaway SQLite file in the session scratchpad was migrated from empty (all migrations, including `2026_12_15_000100` and `2026_12_15_000200`, both `DONE`) and seeded with `PlanSeeder` + `DemoSeeder` only (`DatabaseSeeder` needs a Super Admin password from the environment and was skipped). Settings were passed on the command line (`APP_ENV=local`, `DB_DATABASE=<scratch>`, throwaway keys); no `.env` was read or written. In that scratch DB only: feature rows `qr_menu`, `table_management`, `guest_paging` were added (the demo seeder creates none), four tables T1–T4 (T4 inactive), and a generated test password on the demo owner. API on `:8100` through a temporary root `launch.json` entry (removed afterwards, no diff), dashboard on `mahsoub-restaurnt.localhost:5180`.

**Seen working**
- Builder (Arabic and English): live preview; dots, round eyes, diagonal gradient, frame with "امسح للطلب / Scan to order" (Arabic shaped correctly in the browser); save → success toast and "Reset to plain code" appears.
- Framed SVG no longer stretched (review finding 3), measured: builder preview code ends at 237 px, text starts at 255 px; counter-QR page 170 / 183 px; table QR dialog 184 / 198 px.
- Logo end to end: `POST /api/uploads/image` → URL on the disk's own host → preview `logo_ok: true`, logo drawn; same path on another host → 422 `logo_url`. Designed menu PNG (600 px) rendered with dots, gradient, logo, no frame text (Q1).
- Dynamic codes: empty state; create a table code (dropdown lists T1–T3; `api/dashboard/tables` returns a plain array, so the pagination doubt is closed); `/q/344NCTW4` → 302 to T2's table URL with `Cache-Control: no-store`; lowercase code works; unknown code → 404 page with `X-Robots-Tag: noindex`; two phone scans counted, a WhatsApp preview not (`today: 2`); retarget to T3 through the edit form → same link now 302s to T3; disable → 404 bilingual page that never names the restaurant (checked on a 375 px phone viewport).
- Print page: all 7 templates measured for overflow and code size (below); A6 tent reads correctly with the back face upside down; "print selected" with `inactive=1` prints a selected inactive table (T4), without it the table is left out.

**Defects the browser check found, fixed the same day**
1. Every gradient SVG named its gradient `g1`; two codes on one page (builder preview + dynamic list, any print sheet) resolved to the first, and a hidden first one left the dots unpainted (dynamic list thumbnail was blank). `QrCodeService::uniqueGradientIds` now prefixes the ids per render; test `QrDesignTest::test_two_gradient_codes_never_share_a_gradient_id`. Seen fixed in the list.
2. Print page outside the dashboard layout had no theme tokens: the Print button was invisible (`--ink` empty) and `--brand` was empty. The shell now carries `theme-warm` and the restaurant's brand colour.
3. Print faces overflowed: the A6 tent front ran 15 px past the page and clipped "Scan to order". Logo now sits beside the names, spacing tightened, the code takes the height left. Measured after the fix (no face overflows; QR = the code inside the frame): tent A6 32.2 mm, tent 10×15 32.9 mm, sticker 8 cm 36.6 mm, A4 sheet 42.5 mm, poster A5 76.8 mm, poster A4 109.7 mm, **sticker 5 cm 26.8 mm with a frame** (below the 3 cm of AC-19; the frame text takes the rest; without a frame it is larger, not measured).
4. Builder design tab squashed at narrow widths (colour pickers a few px wide): it stacked on window width, not card width. Now a container query on the card (`@container (max-width: 600px)`); at 1024 px the card is 428 px and stacks.
5. The new-code form's button said "Save design"; now "Create" / "Save".

## Chrome check (2026-12-15, the owner's Chrome 159 via Claude in Chrome, same scratch database)
- Builder: saved design loads; with the uploaded logo file missing, the code still renders without it and the owner sees the "couldn't read the logo, upload it again" warning; after a new upload the logo draws and the warning clears. A near-white code colour (#EEEEEE) shows the contrast error live and disables Save; the stored design stays unchanged.
- Dynamic codes: new menu code created through the form (button now reads "إنشاء"); every code on the page has its own gradient id; opening the short link in a Chrome tab lands on the menu (`/r/mahsoub-restaurnt`) and the count goes to 1; re-enabling the old code sends it to its last destination (T3); deleting through the in-app confirm turns the link into the "not available" page that names no restaurant.
- Print: the builder's "Open print page" opens the A6 tent in a new tab; all 7 templates measured in Chrome: exact paper size, no face overflow, logo in every code, same QR sizes as above.
- Defect found and fixed: a folded tent drew the same SVG twice, repeating each gradient id. `qrPrint.js` `withIdSuffix` gives the back face its own ids (Vitest `withIdSuffix`, 107/107 passed; web build OK); re-measured in Chrome: ids unique, every gradient reference resolves.
- Not exercised in Chrome: the browser's own print dialog (it would block the automation), the table QR dialog and the English locale (both seen in the in-app browser check above).
- Client design comparison (owner's CO·COFFEE A4 poster, rust ≈ #C8513A on ≈ #F7F7F7, square modules, no frame): the builder **refuses** those colours, 4.18:1 (4.47:1 even on white) against the 4.5:1 minimum; #C04A33 (4.59:1) is accepted. The A4 poster template differs from the client's layout: background colour only behind the code (page stays white), small 11 mm logo beside the name instead of a large header logo, name in black, no tagline, divider rules or "Powered by Xorder" footer. Open for the owner.

## Print layouts (D8, 2026-12-15)
Commands (real output):
- `php artisan test tests/Unit/QrDesignTest.php tests/Feature/QrDesignTest.php tests/Feature/DynamicQrTest.php` → `passed 66 66`
- `vendor/bin/pint --test` on the 4 changed PHP files → `{"tool":"pint","result":"passed"}`
- `php artisan test` (full) → `{"result":"passed","tests":1606,"passed":1606,"assertions":9545}` EXIT 0 (`--parallel` is unavailable: ParaTest not installed)
- `pnpm test` (Vitest) → `Tests 116 passed (116)`; `pnpm --filter @xorder/web build` → `✓ built`

Chrome 159, scratch database, the client's colours (#C8513A on #F7F7F7) with tagline and footer:
- The client's colours now save (200); before D8 they were refused (422).
- Every layout × template (28) measured in hidden frames: 0 overflow, 0 repeated ids; smallest code per layout: classic 33.5 mm (tent A6), hero 34.5 mm (tent A6; posters 148.9/105 mm, sheet 40.1, sticker 8 cm 43.8), minimal 44.1 mm, block 33.5 mm. The 5 cm sticker draws 46 mm (no logo in this design).
- Two defects found by this measurement and fixed before the final run: the footer took the classic tent code to 29.4 mm and hero on the tent to 14.5 mm (fix: no tagline/rules/footer on folded tents, hero logo ≤ 10 mm); hero on the A4 sheet card was 28.1 mm (fix: tagline and rules only on cards ≥ 12 cm tall).
- Seen: Brand hero A4 poster (grey page, big logo, tagline AR/EN, two rules, code, CTA, "مدعوم من XORDER"); Colour block A4 sheet (rust cards, white code panels, light text); builder "Print layout" section with the four cards, taglines, footer switch and the A4 preview button, Arabic.
- Not checked: the browser's print dialog and real paper; English locale of the new section; a phone actually scanning the 3:1 rust code (needs a person; the 3:1 threshold is a judgement, D8).

## Client poster comparison (2026-12-15, Chrome 159)
Setup (scratch database only): test restaurant set to English only, the client's CO·COFFEE logo cropped from the poster the owner uploaded and stored inline as its logo, design #C8513A on #F7F7F7, square, no frame, Brand hero, tagline "Place to recharge", CTA "View and order", footer on.
Measured on the A4 poster (mm, client poster → ours): logo 100 wide top 9 → 101 wide top 9; tagline 109 wide → 109; first rule y 74 → 73; code modules 95 wide from y 98 → 97 wide from y 96; second rule 245 → 246; CTA 254 → 253; footer (POWERED BY + Xorder logo) 270–279 → 272–281. Side-by-side images were sent to the owner.
Remaining visible differences: the tagline serif and the CTA/footer sans are the computer's fonts (Georgia/Times and Tajawal), not the poster's own typefaces; the code pattern differs because it encodes this restaurant's URL.
After the restyle: Vitest `Tests 116 passed (116)`, web build `✓ built`; all 28 layout × template combinations re-measured: 0 overflow, 0 repeated ids, smallest code 44.4 mm (hero tent A6; English-only menu).

## Builder live layout preview (2026-12-15)
- Owner report: the builder preview showed only the code, not the saved layout. Cause: the preview drew the code image alone; layouts existed only on the print page. Fix: an "A4 poster / Code only" preview switch, poster by default.
- `Feature\QrDesignTest::test_the_builder_payload_carries_the_restaurant_names` added; QR design tests `passed 45 45`; pint passed; web build OK.
- Chrome 159: preview shows the saved Brand hero (logo, tagline, rules, code, CTA, footer, no overflow, 286 × 404 px); clicking Colour block and Minimal redraws at once and marks the design unsaved; reload discards it.

## One print layout (D9, 2026-12-15)
- Owner asked to remove the layout cards and keep Brand hero only.
- QR tests `passed 67 67`; pint passed; Vitest `Tests 115 passed (115)`; web build `✓ built`; full API suite `{"result":"passed","tests":1607,"passed":1607,"assertions":9545}`.
- Chrome 159: builder shows no layout cards (0), the preview is Brand hero; all 7 templates print Brand hero with 0 overflow, 0 repeated ids; codes: tent A6 44.4 mm, tent 10×15 45.4, sticker 8 cm 47.5, sticker 5 cm 46, A4 sheet 49.1, A5 poster 78, A4 poster 110 (English-only test restaurant).

## Every code follows the design (D11), footer always on (D10), vector logo (2026-12-15)
- `php artisan test tests/Feature/QrDesignTest.php tests/Feature/TableTest.php tests/Feature/Admin/RestaurantTablesExportTest.php` → `passed 60 60`.
- Full API suite `{"result":"passed","tests":1609,"passed":1609,"assertions":9553}`; pint passed; Vitest `Tests 115 passed (115)`; web build `✓ built`.
- Local Docker stack (8080, PostgreSQL, Elmenzlawy), Chrome: counter QR page shows the three print buttons and the design link; `poster_a4` with `source=counter` prints Brand hero, 0 overflow, footer on; the table QR dialog's "Print table tent" opens `tent_a6` for that one table only (front and back), in the design. Builder has no footer switch; the poster footer loads the SVG logo and is transparent on a tinted paper.
- Not checked in a browser: the Super Admin restaurant QR page and the marketing-site demo code (covered by the feature test only).

## Table name only, at the bottom (D12, 2026-12-15)
- Vitest `Tests 115 passed (115)`; web build `✓ built`.
- Chrome on the 8080 stack (Elmenzlawy, Arabic + English, logo, peach paper): every table template prints the label once as "Table 1"; order on the card: logo > code > call to action > table > footer. 0 overflow. Smallest code per template: tent A6 39 mm, tent 10×15 40, sticker 8 cm 35.7, sticker 5 cm 41.1, A4 sheet 43.7 (all ≥ 30 mm, AC-25).

## One upright table card (D13, 2026-12-15)
- Vitest `Tests 116 passed (116)`; web build `✓ built`.
- Chrome on the 8080 stack (Elmenzlawy, 10 tables): `tent_a6` and `tent_10x15` print 10 cards, 10 faces, 0 upside-down faces, 0 overflow; order logo > tagline > rule > code > rule > call to action > table > footer; smallest code 95.4 mm (A6) and 94 mm (10 × 15).

## Not tested (needs a person or another environment)
- AC-19: printing on paper and scanning with an Android and an iPhone, for each style and with a logo; the 5 cm framed sticker at 26.8 mm is the riskiest case.
- Real browser print dialog and `@page` margins (the page was measured on screen, not printed).
- PostgreSQL: the JSON column add, `whereDate` on `date`, the unique-violation retry (read, not run).
- Production PNG output on the alpine image; nginx `/q/` through the external front proxy; true concurrent first scans of one code.
- The `qr_menu` feature row: the builder is hidden for any restaurant without an enabled `qr_menu` row in `restaurant_features`. `DemoSeeder` creates no feature rows at all; whether every production tenant has the row is UNVERIFIED.
