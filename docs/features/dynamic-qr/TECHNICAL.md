# QR code builder — technical plan (dynamic-qr)

Status: **built 2026-12-15, uncommitted** (parts A, B and C approved by the owner with the default answers to Q1–Q3 and O1–O9; built on the current branch `feat/floor-sections-timers`, mixed with other uncommitted work) · plan rewritten 2026-12-15 (replaces the 2026-11-18 plan, which covered dynamic codes only; its stages are kept as part C below with line references refreshed) · Spec: `FEATURE.md` (same folder) · Verified against monorepo `baacf5a6` with a dirty working tree (~150 changed paths under `apps/xorder-cloud`)
Repos touched: `apps/xorder-cloud` only (API, web dashboard, nginx snippet). POS: none.

Knowledge-layer gaps: no inventory row for `dynamic-qr`; `qr-codes` row (`docs/FEATURE_INVENTORY.md:63`) is `pending`/`UNVERIFIED`; no `docs/features/qr-codes/`. Everything below is from reading the current source.

## 0. Three parts, approved separately
| Part | What | Needs approval for |
|---|---|---|
| **A. Design and downloads** | One stored design per restaurant, applied to dashboard QR images | additive nullable JSON column on populated `restaurants`; new dashboard routes |
| **B. Print templates** | Browser print pages (tent, sticker, A4 sheet, poster) | new dashboard pages; one read route |
| **C. Dynamic codes** | `/q/{code}` short links, retarget, daily scans | two new tables; new **public** route; nginx `/q/` location |

Recommended: approve **A** now, then **B**, then **C**. Each part ends with its tests green.

## 1. Discrepancies between the spec and the source
| # | Spec says | Source says | Plan decision |
|---|---|---|---|
| 1 | §4: neighbouring QR routes are gated by `feature:qr_menu` (`routes/api.php:349-350,518-521,553`) | None of them use it; `feature:qr_menu` is used by **no** route. Restaurant QR sits under `can:settings.view` only; table QR under `feature:table_management` (`:510`) + `can:tables.view` | **Do not** add `feature:qr_menu` to existing routes (it would narrow access). New routes use it; `qr_menu` is on by default (`Feature.php:98`). |
| 2 | §5 / §11: PNG logo merge may need `imagick` in production (UNVERIFIED) | `Dockerfile:46-53` (`php:8.3-fpm-alpine`) installs **gd and imagick**. Logo merge in the library uses GD | Resolved by reading. Whether the production build renders PNG identically to local is still checked by a person after deploy. |
| 3 | BR-19 template codes are SVG with the logo | The library merges a logo **only into PNG** (`vendor/simplesoftwareio/simple-qrcode/src/Generator.php:173`) | Our own SVG logo embed: a base64 `<image>` on a background-coloured square at the centre, ≤ 20% of the width, error correction H. Unit-tested. |
| 4 | §6 / AC-16: frame with call-to-action text on downloads, including the bulk ZIP | The library has no frame or text. Server-side Arabic text needs a shaping engine (pango/raqm) **and** Arabic fonts; the alpine production image has neither confirmed (UNVERIFIED; local Imagick has PANGO, production unknown) | **Proposal (Q1):** the frame + CTA are drawn **only where the browser renders text**: the live preview, the SVG download (text as `<text>` with an embedded font-family fallback) and the print templates. **PNG downloads and the ZIP get the designed code (colours, style, eyes, logo) without the frame text.** No new font or library. |
| 5 | §6: "the design applies to every code" | `QrCodeService` callers include `Admin\RestaurantQrController` (Super Admin, spec says unchanged), `Public\RestaurantQrController` (diner-facing), `TableQrExportService` (admin export JSON) | The design is an **explicit optional argument**; default = none = today's bytes. Opt in: `DashboardQrController`, `PagerQrController`, `TableController::qr/qrDownload/qrDownloadBulk`, dynamic-code images. Stay plain: Super Admin QR, admin tables export, public diner QR. Regression test that those stay byte-identical. |
| 6 | AC-23: `tables.view` without `settings.view` can still print table templates | The design would live behind `settings.view` | The table QR endpoints (`tables.view`) return **already-designed** SVGs, and the template data route (B1) and the design read (`GET qr-design`) accept `settings.view` **or** `tables.view`. Writes stay `settings.update`. |
| 7 | BR-14: logo from `logo_url`, no remote fetch | `logo_url` is stored as `Storage::disk(public)->url($path)` (`ImageUploadService.php:~61`), a full URL | Map the URL back to a path on the configured uploads disk; if it doesn't map (external URL, missing file, undecodable), **no logo** + builder warning. Never `file_get_contents` a URL. |
| 8 | §12: "decode tests" | No QR decoder in `composer.json` | **Q2:** add dev-only `khanamiryan/qrcode-detector-decoder` (new dependency, needs approval), **or** fall back to asserting the exact text and options passed to the generator, with scanning left to a person (AC-19). |
| 9 | §12: "Web: component tests" | Vitest exists at the cloud root (`package.json` `"test": "vitest run"`, `vitest.config.js` includes `apps/*/src/**/*.test.js`) | Use it for template data and i18n key parity. No install needed. |
| 10 | Old plan: branch `feat/dynamic-qr` from `origin/development` | No remote is configured (workspace `CLAUDE.md`); current branch is `feat/floor-sections-timers` with ~150 uncommitted cloud paths, including files this plan edits | **Q3:** where to build (see §7). |

## 2. Reuse
`QrCodeService` (extended, not replaced) · `Restaurant::publicUrl()`, `tableUrl()`, `pagerJoinUrl()` (`Restaurant.php:273,297,337`) · `ContentLanguages::of($restaurant)` (menu languages, BR-18) · `ImageUploadService` (logo upload) · `Auditable` (`Restaurant` already uses it, `Restaurant.php:21`, so a design change is audited with the actor: BR-9 for the design) · `MenuViewGate::shouldCount` (`MenuViewGate.php:43`) · `DiningTable::generateToken` alphabet (`DiningTable.php:40-48`) · `BelongsToRestaurant` / `RestaurantScope` · Vue: settings shell (`settings.config.js`), `PagerQrView.vue`, `TablesView.vue`, `useCaps()`, `Modal`, `confirm()`, `packages/ui/src/i18n/index.js` · Tests: `DashboardQrTest.php`, `PagerQrTest.php`, `TableTest.php` patterns.

## 3. Part A — design and downloads (AC-16, 17, 18, 22, 23, 24)
**A1 Schema (additive, written not run).** Migration `…_add_qr_design_to_restaurants.php`: `restaurants.qr_design` JSON **nullable**, no default. PostgreSQL (read, not run): `ADD COLUMN … NULL` without default is a catalog-only change, no rewrite, brief `ACCESS EXCLUSIVE` lock. `down()` drops the column (test environments only). Cast `array`. **Not** added to `$fillable` (`Restaurant.php:39`), so `PUT restaurant` cannot mass-assign it; not added to any public/diner resource.

**A2 `App\Support\QrDesign` value object** (`version`, `fg`, `bg`, `gradient` {to, type}|null, `style` square|dot|round, `eye` square|circle, `eye_color`, `logo` none|restaurant|upload + `logo_url`, `frame` bool, `cta_en`, `cta_ar`, `quiet_zone` 2–6). `fromArray()` with defaults = today's look; `contrastRatio()` (WCAG relative luminance); `isValid()` (contrast ≥ 3 since D8, was 4.5, with fg darker, quiet zone ≥ 2, gradient end also passes); `errorCorrection()` = H with logo, M without.
- Unit tests: defaults equal today's options (AC-24); contrast maths on known pairs; inverted refused; EC mapping (AC-17).

**A3 `QrCodeService`.** `svgForUrl($url, $size, ?QrDesign $design = null)` / `pngForUrl(...)`: `null` → exactly today's code path (byte-identical). With a design: colours, gradient, style, eye, eye colour, margin, EC; PNG logo via `mergeString` at ≤ 0.2; SVG logo via our embed (discrepancy 3); SVG frame + CTA when `frame` (discrepancy 4). Logo bytes loaded from the uploads disk and scaled down with Intervention first; any failure → render without logo and EC M (§9 edge case).
- Unit tests: null design bytes equal today's output; option mapping snapshot per preset (AC-16, AC-17); SVG contains embedded logo `<image>` ≤ 20%; broken logo path → still renders.

**A4 Routes and controller.** In the existing profile group (`routes/api.php:345-360`), wrapped in `feature:qr_menu`:
- `GET qr-design` — `can:settings.view` **or** `can:tables.view` (a small `can_any` check in the controller, since route middleware ANDs): returns the design + `defaults` + `warnings` (e.g. logo unreadable).
- `PUT qr-design` — `can:settings.update` + `subscription.writable`, `UpdateQrDesignRequest` (enums, hex colours, CTA ≤ 40 chars each, validator calls `QrDesign::isValid()` with the reason as the message, AC-18), `DELETE qr-design` = reset (AC-24).
- `POST qr-design/preview` — `can:settings.view`: returns an SVG for an unsaved design (so the builder preview is the server's real output).
- *(dropped at build)* no separate logo route: the builder uploads through the existing `POST /api/uploads/image` (`folder=logos`), and `PUT qr-design` accepts only a `logo_url` on the platform's own uploads disk and host.
- Existing QR endpoints pass `QrDesign::of($restaurant)`; URLs and file names unchanged (BR-13, BR-15).
- Feature tests: AC-16 (restaurant, counter, one table, ZIP entry all use the design, encoded text unchanged), AC-18 (refused, previous kept), AC-22 (no token/slug/URL changes after a design save), AC-23 (settings.view-only → read OK, PUT 403; tables.view-only → table QR designed, PUT 403), AC-24, tenant boundary (design is always the authenticated restaurant's; no id in any route), read-only subscription → 403 on PUT, Super Admin QR and admin export unchanged (discrepancy 5), audit row on design change.

**A5 Web: builder page.** `apps/xorder-cloud/apps/web/src/pages/dashboard/settings/QrBuilderView.vue`, Settings → Place → "QR codes" (`feature: 'qr_menu'`, `capability: 'settings.view'`); write controls through `useCaps('settings').canUpdate`. Form + live preview (debounced `POST qr-design/preview`), contrast warning, reset, downloads (restaurant PNG/SVG, counter if guest paging). `PagerQrView.vue` and `TablesView.vue` need no code change (they show the server SVG). en/ar strings, logical Tailwind utilities, loading/error/empty states.
- Vitest: i18n key parity for the new keys (extend `labels.test.js` pattern). `pnpm build`.

## 4. Part B — print templates (AC-20, AC-21)
- **B1** `GET qr-templates/data` — `feature:qr_menu` + (`settings.view` or `tables.view`): restaurant name per enabled menu language (`ContentLanguages`), logo URL, design, CTA, the restaurant QR SVG, the counter QR SVG (if guest paging), and active tables (id, display name as on the tables page, current `tableUrl`, designed SVG). `?include_inactive=1` adds inactive tables (BR-17). Tables only when `table_management` is on.
- Feature tests: 10 tables → 10 entries with correct names and current URLs; inactive excluded by default (AC-20 data); language set follows menu languages (AC-21 data); tenant boundary; `tables.view`-only allowed.
- **B2** `apps/xorder-cloud/apps/web/src/pages/dashboard/qr/QrPrintView.vue` (full-page route outside the dashboard chrome): template picker (table tent A6 / 10×15 cm, sticker 8×8 / 5×5, A4 grid of all tables 6 or 8 per page, counter poster A4/A5), CSS `@page` sizes in mm, `break-inside: avoid`, a "print at 100% / actual size" notice and a "test-scan before printing" reminder. Opened from the builder and from `TablesView.vue` ("Print table tents").
- Vitest: pure function that builds pages from template data (pagination 120 tables → pages; language selection). Printing and phone scans: a person (AC-19, AC-21 look).

## 5. Part C — dynamic codes (AC-1 … AC-15) — the 2026-11-18 plan, refreshed
- **C1 Schema** (one additive migration, new empty tables): `dynamic_qrs` (`id`, `restaurant_id` FK cascade, `code` string(16) unique (codes issued are 8 characters), `label` string(120), `target_type` string(16) menu|table, `dining_table_id` nullable FK nullOnDelete, `is_active` bool default true, `created_by` nullable FK users nullOnDelete, timestamps, `deleted_at`; index (`restaurant_id`, `is_active`)) and `dynamic_qr_scan_days` (`dynamic_qr_id` FK cascade, `day` date, `scans` unsigned int default 0, unique (`dynamic_qr_id`, `day`)). No engine-specific SQL.
- **C2** `DynamicQr` model (`BelongsToRestaurant`, `Auditable`, `SoftDeletes`; 8-char code from the `DiningTable.php:42` alphabet, uniqueness checked including trashed: BR-1) and `DynamicQrService` (`resolve`, `recordScan` increment-then-insert with one retry on unique violation, `stats`).
- **C3** `GET /q/{code}` in `routes/web.php` (next to `/r/` at `:21`), `where('code','[A-Za-z0-9]{4,16}')`, `throttle:qr-scan` (new limiter next to `AppServiceProvider.php:171-199`, `config('platform.qr_scan_per_minute', 300)` per IP). Lookup `withoutGlobalScopes()` (the one intended scope bypass, commented). Active + resolvable → `302` + `Cache-Control: no-store`, counted only if `MenuViewGate::shouldCount`; otherwise one bilingual 404 page for unknown and unavailable (BR-6).
- **C4** nginx: `location ^~ /q/ { try_files $uri /index.php?$query_string; }` next to `/r/` in `docker/nginx/laravel.conf:6`. Forwarding by the external front proxy is UNVERIFIED (config not in the repo): first post-deploy check is one scan.
- **C5** `Dashboard\DynamicQrController` + requests + resource, `feature:qr_menu`; reads `settings.view`, writes `settings.update` + `subscription.writable`; table destination needs `table_management` and a scoped table (422 otherwise). Images use the restaurant design (D6).
- **C6** Web page "Dynamic codes" inside the builder (list, scans today/7d/30d, create/edit, enable/disable, delete with `confirm()`, download).
- Tests: AC-1 … AC-14 as feature/unit tests; AC-15 key parity (Vitest) + a person for RTL.

## 6. Verification commands
- `cd apps/xorder-cloud/apps/api && php artisan test --filter 'QrDesign|DashboardQr|PagerQr|TableTest|QrTemplate|DynamicQr'`, then the full `php artisan test` against the baseline below, then `./vendor/bin/pint --test` on the files I create or touch.
- `cd apps/xorder-cloud && pnpm test` (Vitest) and `pnpm build`.
- Tests need throwaway `APP_KEY` / `JWT_SECRET` env values; no `.env` is read or written.
- **Not provable by tests:** PostgreSQL behavior (SQLite suite), production PNG rendering, nginx `/q/`, the printed result, phone scans (AC-19), Arabic shaping/RTL look (AC-21). Listed for a person in `TEST_REPORT.md`.
- **Baseline** (2026-12-15, this dirty tree, before any edit): `php artisan test --compact` → `{"result":"passed","tests":1540,"passed":1540,"assertions":9216,"duration_ms":161555}`, exit 0. Copied into `TEST_REPORT.md` at the test phase.

## 7. Contract, rollout, rollback
- New routes only; existing QR routes keep URL, method, JSON shape and file names. Only image bytes change for restaurants that save a design. No POS contract item, so no cross-app rollout order.
- One cloud deploy per part: migration + code (+ nginx for C). Nothing printed before changes (BR-10, BR-13).
- Rollback: code rollback restores today's images; the nullable column and new tables stay and are harmless. Never `migrate:rollback` in production.

## 8. Venue models
Restaurants: table tents and the A4 sheet (helped). Cafés: counter poster, flyers with scan counts (helped). Food trucks: one branded, retargetable sticker (helped; moving-truck location stays a known gap, `FOOD_SERVICE_DOMAIN.md:50`). Cloud kitchens: flyer codes only; templates without tables still work (tables are omitted when `table_management` is off). Nothing assumes a table or a venue type.

## 9. Risks
- Unscannable printed designs: BR-12 validation, EC H with logo, a test-scan reminder; residual risk until a person scans (AC-19).
- PNG without frame text (if Q1 accepted) may surprise owners who expect the framed look in the PNG; the builder says "framed version: SVG or print templates".
- Edits mix with ~150 uncommitted cloud paths, including `routes/api.php`, `routes/web.php`, `i18n/index.js`, `TablesView.vue`, `PagerQrTest.php` (see Q3).
- Shared venue Wi-Fi vs the `/q/` rate limit (300/min per IP); open redirect prevented by storing destinations as references only.

## 10. Approvals needed and open questions
**Approvals:**
1. Part A: nullable JSON column `restaurants.qr_design` (written, not run on any real database); routes `qr-design` (GET/PUT/DELETE/preview/logo).
2. Part B: route `qr-templates/data` and the print pages.
3. Part C: two new tables, public `GET /q/{code}`, nginx `/q/` location, dynamic-code routes.
4. No commit, push or deploy until you say so; reaching `xorder-cloud` `main` needs `/release-check`.

**Questions (defaults in bold apply if you just say go):**
- **Q1** Frame + CTA only in SVG, preview and print templates; PNG/ZIP get the designed code without text? **Default: yes.**
- **Q2** Add dev-only QR decoder for decode tests, or assert generator input? **Default: assert generator input (no new dependency).**
- **Q3** Build on the current branch `feat/floor-sections-timers` (mixed with uncommitted work) or a new local branch? **Default: new local branch `feat/qr-builder` from current `HEAD` — but uncommitted changes would follow me, so commit or stash the floor work first, or tell me to work on the current branch.**
- Spec O1 (capability): **reuse `settings.*` / `tables.view`**. O2 (cap): **none**. O3 (retention): **keep daily totals**. O4: **system codes only**. O6: **one design per restaurant**. O7: **JSON column, versioned**. D7: **browser print, no server PDF**. O9: **tent A6 + 10×15 cm, stickers 8×8 + 5×5, A4 grid, poster A4/A5**.

## 11. As built (2026-12-15)
Differences from the plan above, all within the approved scope:
- Gate `qr.read` (`AppServiceProvider`): settings.view **or** tables.view, used by `GET qr-design` and `GET qr-templates`. Preview needs settings.view.
- Template data route is `GET qr-templates` (planned as `qr-templates/data`).
- Print page route `/admin/print/qr` (`dashboard.qr_print`), outside the dashboard chrome, with a new `meta.anyCapability` check in the router guard. Builder at Settings → Place → "QR codes" (`/admin/settings/qr-codes`). Tables page: "Table tent A6" and "Print" (selection) links.
- Scan days are the **restaurant's own day** (`Restaurant::today()`), not UTC (review finding 2).
- On PATCH, a `dining_table_id` is written only when the code (still) targets a table; otherwise it is cleared (review finding 1).
- Logo PNG decoded once per request and scaled to ≤ 160 px; a logo URL must match the uploads disk's path **and host** (review findings 4, 5). The check does not restrict the file to the tenant's own uploads (residual, low).
- `/q/{code}` redirects for any existing restaurant, suspended included (FEATURE §9); a deleted restaurant gets the 404 page. FEATURE BR-6 "unavailable restaurant" contradicts §9; the build follows §9.
- `.svg` containers in the builder, dynamic list, counter-QR page and table QR dialog now style only the outer `<svg>` (`> :deep(svg)`), so a framed design's nested code is not stretched.
- Open for the owner: `qr-templates` lets a settings.view-only role see every table's QR URL, and a tables.view-only role the counter QR (review finding 6, by design of AC-23).
- Browser check 2026-12-15 (TEST_REPORT): gradient ids made unique per render (`uniqueGradientIds`); print page carries `theme-warm` + `--brand`; print cards put the logo beside the names and let the code take the remaining height; builder stacks by card width (container query); new-code button reads Create/Save.

## 12. Print layout (D8, one layout since D9, 2026-12-15)
- **D9:** the layout choice was removed at the owner's request; Brand hero is the only print layout. `QrDesign` has no `layout`; `partsFor` always returns Brand hero parts; the builder has no layout cards. Notes below about classic/minimal/block are history.
- `QrDesign`: `MIN_CONTRAST` 3.0 (was 4.5); `LAYOUTS` classic|hero|minimal|block; `layout`, `tagline_en/ar` (≤ `TAGLINE_MAX` 60, trimmed), `powered_by` (default true). Lenient read: a design saved before has no keys → classic, empty taglines, footer on (AC-26). Stored in the same `restaurants.qr_design` JSON: no migration.
- `UpdateQrDesignRequest`: the four fields are `sometimes`/`nullable`, so the older builder (and any client) that omits them still saves.
- `qrPrint.js` `partsFor(design, template, {hasLogo})` decides which parts a card draws (BR-20 to BR-24): under 6 cm only table + code; classic/block = logo beside names; hero = big logo (names when no logo), tagline, two rules; minimal = table, code, CTA; tagline also on classic/block posters; CTA unless framed and ≥ 8 cm; footer if `powered_by` and ≥ 8 cm. Tagline and rules only on cards ≥ 12 cm tall (posters; hero on the 8.8 cm sheet card measured 28.1 mm with them). Folded tents: no tagline, rules or footer (measured: the footer took the classic tent code to 29.4 mm and hero to 14.5 mm before this rule). `texts()` carries the tagline.
- `QrPrintView.vue`: card background = design `bg`, text = design `fg` (block reverses them and puts the code on a `bg` panel), `print-color-adjust: exact` so the colour prints. Footer "Powered by / مدعوم من XORDER" in the first menu language.
- `QrBuilderView.vue`: "Print layout" fieldset (four cards with a sketch, tagline fields, footer switch, "Preview on an A4 poster" which opens the saved design; disabled while unsaved).
- Brand hero is modelled on the client's CO·COFFEE poster (compared in Chrome, within ~2 mm at A4): logo ≤ 105 × 38 mm, tagline in serif capitals 10 mm (system serif stack Cormorant Garamond/Georgia/Times: only Tajawal is self-hosted, so the printed face depends on the computer), solid 0.5 mm rules 32% wide, code hanging 9 mm under the first rule at up to 110 mm (≈ 95 mm of modules), CTA in capitals spaced .2em, footer "POWERED BY" + the real Xorder logo (`packages/ui` `XorderLogo`, every layout). Capitals apply to Latin text only (`:lang(en)`). A5 is the same scaled by ~0.7.
- Builder live layout preview: the preview panel shows an A4 poster (default) or the code alone. It applies `partsFor`/`texts` to the unsaved form with the print page's A4 sizes in units of the preview width (`--u` = 100cqw / 210), so layout, colours, tagline and footer changes show as they are made. `GET qr-design` gained `restaurant_name` {ar, en} for it. The print page stays the source of truth for paper; the two share rules but not CSS (kept in step by hand).
- Open: O10 (may a plan hide the footer?). Not done: a live layout preview inside the builder; the PNG/SVG downloads stay layout-free by design.
