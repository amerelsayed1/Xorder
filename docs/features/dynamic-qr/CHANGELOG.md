# QR code builder — changelog (dynamic-qr)

## 2026-12-15 — table cards print one upright face (D13, uncommitted)
- `tent_a6` and `tent_10x15` no longer fold (no upside-down back face); each table gets one card with the full Brand hero. Labels renamed to "Table card". Vitest: `no template prints a flipped (upside-down) face`, `the A6 and 10 × 15 table cards are one upright face with the full Brand hero`.

## 2026-12-15 — table name only, at the bottom (D12, uncommitted)
- Table cards: the label alone ("Table 1"), once, 5 mm bold, under the call to action; the "Table" word and the area name are gone.

## 2026-12-15 — the design controls every QR code (D11, uncommitted)
- Counter QR page: print buttons (A4 poster, A5 poster, 8 cm stickers) to the Brand hero print page, and a link to the design settings.
- Table QR dialog: "Print table tent" for that table.
- Designed images now also for the tables JSON export, the Super Admin restaurant QR and the public demo QR. Test `test_super_admin_and_public_diner_codes_stay_plain_after_a_design` replaced by `test_super_admin_and_public_codes_follow_the_design`; new `test_the_tables_json_export_uses_the_design`.

## 2026-12-15 — footer always on, vector logo (D10, uncommitted)
- "Powered by Xorder" can no longer be hidden: builder switch, `powered_by` field and validation rule removed (ignored if sent). Closes O10.
- Xorder logo redrawn as a transparent SVG (`packages/ui/src/assets/xorder_full_logo.svg`), used by `XorderLogo.vue` everywhere (print footer, builder preview, login, sidebar). The PNG is kept.

## 2026-12-15 — one print layout (D9, uncommitted)
- Layout cards removed at the owner's request: every template prints Brand hero (العلامة أولاً). `layout` no longer stored or accepted (ignored if sent). Builder keeps the tagline, the footer switch and the live A4 preview.

## 2026-12-15 — print layouts (D8, uncommitted)
- Four print layouts (Classic, Brand hero, Minimal, Colour block), a tagline (AR/EN), a "Powered by Xorder" footer (on by default; O10 open), cards printed in the design's own colours. Contrast minimum lowered from 4.5:1 to 3:1, so a client's existing rust-on-grey poster (#C8513A on #F7F7F7, 4.18:1) can be saved. No migration (same JSON column); print-only, code images unchanged.
- Brand hero restyled to match the client's CO·COFFEE A4 poster (serif capital tagline, solid rules, ~95 mm code, spaced capital CTA, "POWERED BY" + Xorder logo); side-by-side check in Chrome.
- Builder preview shows the whole A4 poster live (owner asked why the preview did not show the layout); `GET qr-design` gains `restaurant_name`.
- Chrome run of the whole feature (Chrome 159): tent back faces repeated gradient ids, fixed with `withIdSuffix`.

## 2026-12-15 — built (uncommitted)
- **A. Design:** `restaurants.qr_design` (nullable JSON); `App\Support\QrDesign`; `QrCodeService` takes an optional design (none = byte-identical old output); routes `GET/PUT/DELETE qr-design`, `POST qr-design/preview`; gate `qr.read`. Dashboard restaurant, counter and table QR images (and the ZIP) use the design. Super Admin, public diner QR and the tables JSON export stay plain.
- **B. Print templates:** `GET qr-templates`; print page `/admin/print/qr` (tent A6, tent 10×15, stickers 8×8 and 5×5, A4 sheet, posters A4/A5); links from the builder and the Tables page.
- **C. Dynamic codes:** tables `dynamic_qrs`, `dynamic_qr_scan_days`; `DynamicQr`, `DynamicQrService`; dashboard CRUD `dynamic-qrs`; public `GET /q/{code}` with `throttle:qr-scan` (`QR_SCAN_PER_MINUTE`, default 300); nginx `location ^~ /q/`.
- Review fixes applied the same day: table-id write on menu codes, restaurant-day counting, logo host check and per-request cache, SVG container selectors, error toasts.
- Browser check on a scratch SQLite database (same day): fixed shared gradient ids (blank thumbnails), invisible Print button and missing brand colour on the print page, print faces overflowing the A6 tent, builder squashed at narrow widths, wrong button label on the new-code form.
- Not deployed. Needs `/release-check` and the owner's approval before anything reaches `main`.

## 2026-12-15 — spec extended (D5–D7)
## 2026-11-18 — spec (D1–D4)
