# QR code builder: design, print templates and dynamic links — dynamic-qr

Status: built 2026-12-15, uncommitted (see TECHNICAL §11 and TEST_REPORT) · proposed 2026-11-18, extended 2026-12-15 · Source: the user's requests "dynamic QR" (2026-11-18, decisions D1–D4) and "currently need to have QR code builder inside the admin" (2026-12-15, decisions D5–D7) · Verified against: monorepo `2ac114fb` (2026-11-18 sections) and `baacf5a6` with a dirty working tree, 140 changed paths under `apps/xorder-cloud/apps` (2026-12-15 sections and refreshed line numbers)

Knowledge-layer gaps found: `docs/FEATURE_INVENTORY.md:63` lists `qr-codes` as `pending` / `UNVERIFIED`, and there is no `docs/features/qr-codes/` folder. Everything in section 5 comes from reading the current source, not from docs.

## 1. Summary
An owner gets **one QR code builder in the admin**, which does three things:
1. **Design.** Colours, logo in the centre, dot and corner style, and a frame with a call to action such as "Scan to order / امسح للطلب". One design applies to **every** QR code the restaurant has: the restaurant QR, the counter (pager) QR, every table QR, and new standalone codes.
2. **Print templates.** Table tent, sticker, A4 sheet of all tables and counter poster, with the logo, restaurant name and table number, ready to print as PDF.
3. **Dynamic links (from 2026-11-18).** New standalone codes contain a short permanent link (`https://xorder.io/q/AB12CD`). The owner can change where a code points without reprinting, and sees scans per day.

## 2. Why
- Every QR Xorder produces today is plain black and white at a fixed size, with no logo, frame or text (`QrCodeService.php:13-29`). Owners take the PNG to a designer or print a bare code. Branded table tents are what restaurants put on tables, and what a competitor demo shows (Tabrick: branded table QR, observed 2026-12-14, `product-analysis/21` §5).
- A printed code is frozen: changing the slug, or rotating a table's QR, makes the printed copy useless (`TableController.php:440`, `regenerateQr`).
- Owners can't tell which sticker, flyer or window poster brings diners. The only number is total menu views (`InsightsController.php:122`, line not re-checked 2026-12-15).
- **Venue models:**

| Venue | How it helps |
|---|---|
| Restaurants | Table tents and an A4 sheet of all tables |
| Cafés | Counter poster and window flyers with scan stats |
| Food trucks | One branded sticker that can be retargeted (the domain doc leaves the moving truck undefined, `FOOD_SERVICE_DOMAIN.md:50`) |
| Cloud kitchens | Only flyer codes; no front of house |

## 3. Goal and success
- An owner can open the builder, brand the code in a few minutes, print table tents for all tables as one PDF, and see the same design on every download.
- Success:
  - every designed code still scans on a mid-range phone at the printed size
  - retargeting a dynamic code works on the next scan with no reprint
  - every QR printed before this feature still opens exactly what it opened before
  - scans of unknown or disabled codes never reveal which restaurant owns a code

## 4. Users, roles and permissions
- The restaurant owner (`RESTAURANT_ADMIN`, bypasses every capability), and staff whose role holds the capability below.

| Action | Capability (existing) |
|---|---|
| See the builder, preview, download the restaurant/counter QR | `settings.view` (`TenantCapability.php:79`) |
| Change the design; create, retarget, disable or delete dynamic codes | `settings.update` (`TenantCapability.php:80`) |
| Download or print table QRs and table templates | `tables.view` (`TenantCapability.php:52`), as today's table QR routes |

- Reusing capabilities instead of adding one is **open question O1**.
- Gating as the neighbouring dashboard routes: `role:` + `feature:qr_menu` + `can:` + `subscription.writable` for writes (`routes/api.php:349-350` restaurant QR, `:518-521` table QR, `:553` regenerate).
- The scan endpoint is public (no login). Platform admins are not involved; the Super Admin QR routes keep their URLs and shapes but, since D11, render in the restaurant's design.

## 5. Today (verified in source)
| What | Where |
|---|---|
| QR generation: SVG preview 320 px, margin 1; PNG download 600 px, margin 2; error correction M; black on white, no options | `app/Services/QrCodeService.php:13-29` |
| Library `simplesoftwareio/simple-qrcode` ^4.2 supports `color`, `backgroundColor`, `gradient`, `eye`/`eyeColor`, `style` (dots/round), `merge`/`mergeString` (centre logo). **None are used today.** | `composer.json:18`; `vendor/simplesoftwareio/simple-qrcode/src/Generator.php:199,218,266,282,302,316,335,354` |
| Image library available | `intervention/image-laravel` ^4.0 (`composer.json:12`) |
| **No PDF library** in the API | `composer.json` (no dompdf, snappy or browsershot) |
| Branding to reuse: `logo_url`, `cover_image_url`, `brand_color`, `menu_layout` | `app/Models/Restaurant.php:45,46,58,60` |
| Restaurant QR encodes `publicUrl()`: `https://{slug}.{domain}/menu/`, or the path fallback `/r/{slug}` when `MENU_DOMAIN` is unset | `Restaurant.php:273-290`; `config/platform.php:21` |
| Table QR encodes `tableUrl()`: `/menu/t/{public_token}` | `Restaurant.php:297`; token rules `DiningTable.php:36-52,76-79` (not re-checked 2026-12-15) |
| Dashboard restaurant QR: `GET qr`, `GET qr/download` | `routes/api.php:349-350`; `DashboardQrController.php:15,27` |
| Counter/pager QR: `GET pager-qr`, `GET pager-qr/download` (shown only with guest paging) | `routes/api.php:352-356`; `PagerQrController.php:21,30`; page `apps/xorder-cloud/apps/web/src/pages/dashboard/settings/PagerQrView.vue` |
| Table QR: show, download, bulk ZIP, regenerate | `routes/api.php:518-521,553`; `TableController.php:370,384,400,440`; `TableQrExportService` |
| Table page with "download all QR codes" | `apps/xorder-cloud/apps/web/src/pages/dashboard/TablesView.vue` |
| Legacy printed QRs (`/r/{slug}`) 302 to the current menu URL | `routes/web.php:20`, `MenuShellController.php:46-53` (not re-checked 2026-12-15) |
| Menu-view counting filters bots and link previewers | `app/Support/MenuViewGate.php` (suitability for scans **UNVERIFIED**) |
| Apex nginx sends only `/api/`, `/r/`, `/up`, `/sitemap.xml`, `/storage/` to PHP | `docker/nginx/laravel.conf:4-20`, `default.prod.conf:29-39` (not re-checked 2026-12-15) |
| Plan flag covering the QR menu | `app/Enums/Feature.php:17` (`qr_menu`) |

**Missing:**
- any QR design option or stored design
- any print template
- any short link, scan record or way to change a printed code's destination
- any per-code statistics

No existing test covers QR appearance, redirects or scan counting.

**UNVERIFIED:**
- whether the PHP image extension used in production renders PNG with a merged logo (simple-qrcode PNG needs `imagick`)
- related: XORD-144 (the "View menu" and counter-QR links point at the `/r/{slug}` fallback that hangs locally), plan 25

## 6. Scope
**In:**
- **Builder page** in the admin (Settings → "QR codes") with a live preview. The design applies to all of the restaurant's codes:
  - foreground colour (default `brand_color`) or a two-colour gradient; background colour
  - module style (square / dots / rounded); corner (eye) style and colour
  - centre logo on/off (from `logo_url`, or an upload)
  - frame on/off, with call-to-action text in Arabic and English (default "امسح للطلب" / "Scan to order")
  - quiet-zone size
- **Downloads in the design:** PNG (print size choice), SVG; for every existing code (restaurant, counter, each table, bulk ZIP) and every dynamic code.
- **Print templates** (print-ready page, saved as PDF from the browser; see D7):

| Template | Size and content |
|---|---|
| Table tent | A6 folded or 10 × 15 cm: logo, restaurant name, table name or number, framed code, CTA |
| Square sticker | 8 × 8 cm and 5 × 5 cm |
| A4 sheet of all tables | Grid, one cut-out card per table |
| Counter / window poster | A4 / A5: menu or counter code, larger CTA |

- **Dynamic codes (2026-11-18 scope):** standalone codes; destination = the restaurant menu or one table; create, rename, retarget, disable, enable, delete; scans per code per day; public redirect `GET /q/{code}`.
- English and Arabic UI, RTL.

**Out:**
- Making today's restaurant, counter or table QRs dynamic (D2 kept: they get the **design** but keep encoding their current URLs).
- External or arbitrary URL destinations: WhatsApp, Instagram, Google review, Wi-Fi (D3 kept; the user did not choose "more destinations" on 2026-12-15).
- Per-code designs (one design per restaurant; O6).
- A free-form layout editor (fixed templates with options only).
- Server-side PDF generation (D7).
- Custom domains; scan tracking per person.
- **POS:** the till's receipt QR (`trackingUrl`, `Restaurant.php:317`) and the ETA QR on paper stay exactly as they are. A legal QR must not be restyled by a marketing design.

## 7. Behavior and business rules
**Design (new, 2026-12-15)**
- **BR-11** One QR design per restaurant, stored with the restaurant (additive JSON column or a one-row table: O7). It applies to every code the restaurant downloads or prints from the dashboard: restaurant, counter, tables, dynamic codes. Reset-to-default returns today's black-and-white look.
- **BR-12 Scannability first.**
  - Error correction rises to **H** whenever a centre logo is on (logo ≤ 20% of the code width), and stays **M** otherwise.
  - The foreground/background contrast must be at least **3:1** (changed from 4.5:1 on 2026-12-15, D8: 4.5:1 is a text-reading rule and refused a client's poster that already scans), with the foreground darker; the builder refuses to save a design below that, saying why. Inverted (light-on-dark) codes are refused.
  - The quiet zone is never below 2 modules.
- **BR-13** Changing the design never changes what any code encodes. Only the picture changes; every printed code keeps working.
- **BR-14** The centre logo is the restaurant's own `logo_url`, or a file uploaded through the existing image upload path (`ImageUploadService`, size and type limits as there). No remote URL is fetched at render time.
- **BR-15** Downloads keep today's file names (`QrCodeService.php:42-61`), so owners' existing files and ZIP layout stay familiar. Design and template choices don't appear in the encoded URL.

**Print templates (new, 2026-12-15)**
- **BR-16** A template is a print page rendered by the dashboard at exact physical sizes (CSS `@page`, mm units), using the restaurant's design and data. The user prints or saves it as PDF from the browser. No server PDF.
- **BR-17** A table template shows the table's display name exactly as on the tables page (Arabic or English per the menu languages) and encodes that table's **current** `tableUrl()`. Inactive tables are excluded from "all tables" by default.
- **BR-18** Text on templates uses the restaurant's menu languages: Arabic-only, English-only or both (`/admin/settings` "menu languages"). Arabic is shaped correctly and RTL.
- **BR-19** Template codes are rendered as SVG (vector), so they stay sharp at any print size.

**Print layout (2026-12-15, D8; one layout since D9)**
- **BR-20** Every template prints in one layout, **Brand hero** (D9, modelled on a client's poster): large logo on top (the restaurant names when there is no logo), tagline, two thin rules, the code, the call to action, the footer. There is no layout choice; an old stored `layout` value is ignored.
- **BR-21** Printed cards are filled with the design's background colour and their text uses the code colour (`block`: the reverse), so text contrast is the code's own (≥ 3:1, BR-12).
- **BR-22** Optional tagline (Arabic and English, ≤ 60 characters), shown on cards at least 12 cm tall (the posters), in the menu languages (BR-18).
- **BR-23** "Powered by Xorder" footer (with the transparent vector Xorder logo) is **always printed** on cards at least 8 cm wide except folded tents. There is no switch and no plan can hide it (D10); an old saved `powered_by` value is ignored.
- **BR-24** The layout never shrinks the code below what fits: on cards under 6 cm wide only the table and the code are printed. Taglines and rules are printed only on cards at least 12 cm tall (the posters); a folded tent face (about 7 cm tall) draws no tagline, rules or footer, and the logo there is at most 10 mm tall.

**Dynamic codes (2026-11-18, unchanged)**
- **BR-1** A code is a short opaque string, non-sequential, unique across the whole platform, from the same look-alike-free alphabet as table tokens. It never changes once issued and is never reused after deletion.
- **BR-2** The image encodes `https://xorder.io/q/{code}`, without the restaurant slug, so renaming a slug never breaks it.
- **BR-3** On scan the server resolves the **current** destination and answers `302` with `no-store`, so a retarget works on the next scan.
- **BR-4** A table destination is stored as the table itself, not its token. The redirect uses the table's **current** token, so `regenerateQr` doesn't break a dynamic code pointing at it.
- **BR-5** A menu destination follows `publicUrl()`, including slug changes.
- **BR-6** Disabled code, inactive or deleted table, or unavailable restaurant → a friendly page, not a redirect. Unknown codes answer the same way, so nothing reveals which restaurant owns a code.
- **BR-7** Each successful scan adds one to that code's count for that day. Crawlers and link previewers get the redirect but aren't counted.
- **BR-8** No personal data is stored with a scan: no IP, no full user agent.
- **BR-9** Creating, retargeting, disabling and deleting a code, **and changing the design**, are audit-logged with the actor (which logger call each controller uses is **UNVERIFIED**).
- **BR-10** Existing printed QRs keep resolving exactly as today.

## 8. Acceptance criteria
**Design and templates (new)**
- **AC-16** Given a saved design (colour, dots, logo, frame), when the owner downloads the restaurant, counter, one table, and the bulk ZIP, then every image uses the design and still encodes the same URL as before. *(feature test: decode the PNG/SVG and compare the URL; snapshot of the options passed)*
- **AC-17** Given a design with a centre logo, then the generated code uses error correction H and the logo covers at most 20% of the width. *(unit test on the design → generator mapping)*
- **AC-18** Given a design whose contrast is below 3:1, or light on dark, when the owner saves, then it's refused with a clear message, and the previous design stays. *(feature test)*
- **AC-19** Given every preset style and a logo, when printed at 3 × 3 cm and scanned with a mid-range Android and an iPhone, then each scans first time. *(needs a person, plus an automated decode test for every preset)*
- **AC-20** Given 10 tables, when the owner opens "Table tents → all tables", then one print page has 10 tents in the chosen size. Each shows the right table name and encodes that table's current URL, and inactive tables are left out. *(component test for data; a person checks the printed result)*
- **AC-21** Given menu languages "Arabic only", then templates show only Arabic text, correctly shaped and RTL; "both" shows both. *(person looks; key-parity test for strings)*
- **AC-22** Given a design change, then no stored URL, token or code changes, and every QR printed before still opens its old destination. *(feature test plus AC-13)*
- **AC-23** Given a staff role with `settings.view` only, then the builder is read-only (preview and download) and saving the design returns `403`. Given `tables.view` without `settings.view`, table templates can still be printed. *(feature tests)*
- **AC-24** Given "reset to default", then downloads look like today's (black on white, M, margins as `QrCodeService.php:13-29`). *(feature test)*

**Print layout (2026-12-15, D8/D9)**
- **AC-25** Given each template, then no card's content overflows the card and the code is at least 30 mm wide on tents, the 8 cm sticker, the A4 sheet and the posters. *(measured in the browser; data rules as Vitest)*
- **AC-26** Given a design saved before the print text existed, then it has no tagline and the footer on, and its codes are byte-identical to before (the print text is print-only). *(unit + feature test)*

**Dynamic codes (2026-11-18, unchanged)**
- **AC-1** Creating a menu code gives a unique short code and an image of `https://xorder.io/q/{code}`. *(feature test)*
- **AC-2** Scanning an active menu code → `302` to the current public menu URL with `no-store`. *(feature test)*
- **AC-3** A table code still works after the table's token is regenerated. *(feature test)*
- **AC-4** Retargeting from menu to a table takes effect on the next scan. *(feature test)*
- **AC-5** Disabled code or inactive table → friendly page, `404`/`410`, nothing counted. *(feature test)*
- **AC-6** Unknown code → same response as AC-5. *(feature test)*
- **AC-7** A browser scan counts; a known bot doesn't. *(unit test on the gate)*
- **AC-8** Scans on two days → one count per day. *(feature test)*
- **AC-9** Restaurant A can't list, read, retarget or delete B's codes → `404`. *(cross-tenant feature test)*
- **AC-10** Without `settings.update`, writes → `403`; listing works with `settings.view`. *(feature test)*
- **AC-11** A read-only subscription refuses writes. *(feature test)*
- **AC-12** A table of another restaurant as destination → `422`/`404`. *(feature test)*
- **AC-13** Static restaurant QR, table QRs and `/r/{slug}` responses are unchanged (apart from the design in images). *(existing tests plus a regression test)*
- **AC-14** Too many scans from one address → `429`, nothing extra counted. *(feature test)*
- **AC-15** Every new string exists in `en` and `ar`; RTL-correct; digits follow the existing digit setting. *(person looks; key parity as a test)*

## 9. Edge cases and failure modes
- **Offline/POS:** cloud only. The till doesn't create, print or scan these codes. The receipt and ETA QR codes on paper are untouched (Out of scope).
- **Logo missing or broken:** the design falls back to no logo (and error correction M), with a warning in the builder, never a failed download.
- **Very large logo upload:** limited by the upload path; the image is scaled down server-side (Intervention) before merging.
- **Brand colour too light (e.g. yellow):** the default foreground falls back to near-black, and the builder explains why (BR-12).
- **Many tables (e.g. 120):** the A4 sheet paginates (e.g. 6 or 8 per page). Bulk ZIP is as today.
- **Arabic table names and file names:** download file names stay slugged as today (`tableZipEntryName`, `QrCodeService.php:57`).
- **Dynamic codes:**
  - atomic scan increment; last-write-wins retarget, both audited
  - public lookup bypasses `RestaurantScope` on purpose, then everything is scoped
  - collision retry as `DiningTable::generateToken`
  - a deleted code shows the friendly page forever
- **Menu hidden or restaurant suspended:** the redirect still goes to the menu URL, which shows its existing unavailable state.
- **Plan limits:** none by D4; a per-restaurant cap on dynamic codes is O2. The builder and templates are on every plan with `qr_menu` (D4 extended, D6).
- **Tenant boundary:** design and downloads are always for the authenticated restaurant; no endpoint accepts another restaurant's id.

## 10. Impact
- **Apps:**
  - `apps/xorder-cloud/apps/api`: design storage, `QrCodeService` options, routes, controllers, requests, dynamic-code models and migrations, tests
  - `apps/xorder-cloud/apps/web`: builder page, template print pages, changes to `TablesView.vue` and `PagerQrView.vue` to use the designed images, `packages/api-client`, en/ar strings
  - `docker/nginx`: `/q/` location
  - POS: none
- **API and contract:** new dashboard routes (design get/put, template data, dynamic codes CRUD and stats) and one public route `GET /q/{code}`. Existing QR routes keep their URLs and response shapes; only the image content changes. No POS contract item.
- **Data and migrations (additive only):**
  - the restaurant's QR design (a JSON column on `restaurants` or a `qr_designs` table, O7)
  - dynamic codes, and per-day scan counts

  No engine-specific SQL. Migrations need approval before any non-test environment.
- **Permissions:** existing `settings.view`/`settings.update`/`tables.view`; nobody loses access.
- **Dependencies:** none new (D7). If O8 picks server PDFs later, that's a new library and needs approval.
- **Localization:** en/ar for the builder, templates, default CTA texts and the friendly "code not available" page.
- **Documentation:** `/project-documentation update qr-codes` and `dynamic-qr`; the inventory row for `qr-codes` (now `pending`/`UNVERIFIED`).
- **Deploy order:** (1) migrations, (2) code, (3) nginx `location ^~ /q/` in `docker/nginx/laravel.conf`, in one deploy. Nothing printed before changes. Reaching `xorder-cloud` `main` needs the user's approval and `/release-check`.

## 11. Dependencies, known gaps, risks
- **Depends on:**
  - the `qr_menu` feature flag
  - `logo_url`/`brand_color`
  - the image upload path
  - apex host routing for `/q/` (dynamic part)
  - `BelongsToRestaurant` and `RestaurantScope`
- **Related open items:**
  - **XORD-144 / plan 25:** the "View menu" and counter-QR links use the `/r/{slug}` fallback that hangs locally. Fix that before printing templates from a local or misconfigured environment, or the printed codes won't open.
  - Plan 18 in `plans/README.md` is this feature.
- **Risks:**
  - **Unscannable designs** printed in bulk cost the owner money. Mitigations: BR-12, AC-17–AC-19, and a "test scan" reminder before printing.
  - **PNG logo merge may need `imagick`** in production (UNVERIFIED). Check the production image before build; the fallback is SVG with an embedded logo.
  - **Browser print differences** (margins, scaling): templates must set `@page` size and margins, and the print dialog must be at "100% / actual size". Tell the user on the page.
  - **Hijack** of a dynamic code by staff with `settings.update`: audit log and capability gate.
  - **Extra redirect hop** for dynamic codes; keep `/q/` trivially cheap.

## 12. How it will be tested
- **Feature tests** in `apps/api/tests/Feature` (SQLite in-memory): AC-1–AC-6, AC-8–AC-14, AC-16, AC-18, AC-22–AC-24.
- **Unit tests:** design → generator mapping (AC-17), bot filter (AC-7), contrast check.
- **Decode tests:** decode every preset's PNG/SVG back to its URL (needs a QR decoding library for tests only, or a fixture approach; choosing it is part of `/implement`).
- **Web:** component tests for template data (AC-20); `pnpm build`.
- **A person:** prints a table tent and A4 sheet and scans with two phones (AC-19); checks the Arabic templates and RTL (AC-15, AC-21).
- The full API suite must stay green. The test count was 1319 on 2026-11-18; re-count at `/implement`.

## 13. Decisions and open questions
**Decided (2026-11-18, by the user):**
- **D1** Dynamic means both: a changeable destination and scan counts.
- **D2** Only new standalone QR codes become **dynamic**. Today's restaurant and table QRs keep encoding their current URLs.
- **D3** Destinations: the restaurant's menu and a specific table. No external URLs.
- **D4** Available on every plan with `qr_menu`, no new plan flag.

**Decided (2026-12-15, by the user, after comparing a client's poster):**
- **D8** Offer several print layouts (Classic, Brand hero, Minimal, Colour block) instead of a free editor; lower the contrast minimum to 3:1; add a tagline and a "Powered by Xorder" footer. Default for the footer chosen by Claude pending O10: on for every plan.
- **D9** (2026-12-15, by the user) Remove the layout choice: Brand hero (العلامة أولاً) is the only print layout. Classic, Minimal and Colour block are gone; the `layout` field is no longer stored or accepted.
- **D13** (2026-12-15, by the user) No folded, flippable tents: the A6 and 10 × 15 table cards print **one upright face** per table, with the full Brand hero (logo, tagline, rules, code, call to action, table name, footer). Renamed "Table card A6" / "بطاقة طاولة A6" and "Table card 10 × 15 cm". BR-24's folded-tent rule no longer applies to any template.
- **D12** (2026-12-15, by the user) Table cards print the table's own name only ("Table 1"), once, at the bottom (below the code and call to action, above the footer): no "Table/طاولة" word, no area name, not repeated per language.
- **D11** (2026-12-15, by the user) The design controls **all** QR codes. Added: print buttons on the counter QR page (A4 poster, A5 poster, 8 cm stickers, source `counter`) and "Print table tent" in each table's QR dialog, both opening the Brand hero print page; the tables JSON export (dashboard and Super Admin), the Super Admin restaurant QR (view and download) and the public demo QR (`GET public/restaurants/{slug}/qr`, used by the marketing site) now render in the restaurant's saved design. This reverses the earlier "Super Admin QR routes unchanged" line (section on actors). Still plain on purpose: the POS receipt/ETA QR (legal, printed by the till).
- **D10** (2026-12-15, by the user) "Powered by Xorder" is always on, no option to hide it; the builder switch and the `powered_by` field are removed. The shared Xorder logo is now a transparent SVG (`packages/ui/src/assets/xorder_full_logo.svg`, traced from the PNG; hand kept white) so it prints sharp on any paper colour.
- **O10 (closed by D10)** May a paid plan hide "Powered by Xorder"? No: the owner decided it is always shown.

**Decided (2026-12-15, by the user):**
- **D5** The builder includes **design**, **print templates** and **dynamic links with scan stats**. "More destinations" was not chosen, so D3 stands.
- **D6** The design and templates apply to **all** the restaurant's QR codes (restaurant, counter, tables, dynamic). Dynamic redirection stays limited to new codes (D2).

**Assumed (2026-12-15, by Claude; confirm or change):**
- **D7** Print templates are browser print pages (save as PDF), not server-made PDFs: no new dependency, and correct Arabic shaping in the browser.

**Still open (suggestions):**
- **O1** Reuse `settings.view`/`settings.update`/`tables.view`, or add a dedicated `qr.manage` capability?
- **O2** A cap on dynamic codes per restaurant (e.g. 50)?
- **O3** Keep per-day counts for how long; show device split or time of day?
- **O4** Vanity codes, or always system-generated? Recommended: system-generated.
- **O6** Per-code designs (e.g. a different colour for a flyer)? Recommended: not in v1.
- **O7** Store the design as a JSON column on `restaurants` or a `qr_designs` table? Recommended: JSON column, versioned.
- **O8** Server-side PDF later (needs a library such as dompdf or browsershot; Arabic shaping must be proven first)?
- **O9** Template presets for paper sizes common in Egyptian print shops (A6 tent, 10 × 15 cm, 5/8 cm stickers): confirm the list.

Next: `/implement dynamic-qr`. It will need approval for:
- new migrations (design storage, dynamic codes, daily counts)
- the new public route `/q/{code}` and the nginx location
- new dashboard routes and the capability choice (O1)
- anything reaching `xorder-cloud` `main` (with `/release-check`)

Suggested build order:
1. design and downloads (AC-16–AC-18, AC-22–AC-24)
2. print templates (AC-20, AC-21)
3. dynamic codes (AC-1–AC-15)
