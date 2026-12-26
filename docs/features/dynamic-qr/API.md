# QR code builder — API (dynamic-qr)

As built 2026-12-15, on top of monorepo `baacf5a6` (uncommitted). All dashboard routes are under `/api/dashboard`, JWT bearer, restaurant portal; the restaurant is always the signed-in user's (never an id from input). New routes only; the existing QR routes keep URL, method, JSON shape and file names.

## Design (part A)
| Method + path | Gate | Body / query | Response |
|---|---|---|---|
| `GET qr-design` | `feature:qr_menu` + `can:qr.read` (settings.view **or** tables.view) | — | `data: { design: object\|null, effective, defaults, is_default, logo_ok, restaurant_logo_url, restaurant_name: { ar, en } (added 2026-12-15 for the live layout preview), brand_color, languages[], svg }` |
| `PUT qr-design` | `feature:qr_menu` + `can:settings.update` + `subscription.writable` | design object (below) | same payload + `message`; 422 on validation or scannability (`errors.fg`), 403 without capability or on a read-only subscription |
| `DELETE qr-design` | as PUT | — | resets to none (today's plain code) + `message` |
| `POST qr-design/preview` | `feature:qr_menu` + `can:settings.view`, `throttle:120,1` | design object | `data: { svg, problem: string\|null, logo_ok }` — draws designs that would be refused on save |

Design object: `fg`, `bg` (`#RRGGBB`), `gradient` (`null` or `{ to: #RRGGBB, type: vertical|horizontal|diagonal|inverse_diagonal|radial }`), `style` (`square|dot|round`), `eye` (`square|circle`), `eye_color` (`#RRGGBB|null`), `logo` (`none|restaurant|upload`), `logo_url` (required when `upload`; must be a URL on the platform's uploads disk, e.g. from `POST /api/uploads/image` with `folder=logos`), `frame` (bool), `cta_en`, `cta_ar` (≤ 40), `quiet_zone` (2–6); print-only, all optional (added 2026-12-15, older clients that omit them keep working): `tagline_en`, `tagline_ar` (≤ 60, default empty). The "Powered by Xorder" footer has no field: it is always printed (D10). Refused (422 on `fg`): any dark colour (fg, gradient end, eye colour) not darker than `bg` (`qr_design_inverted`) or under **3:1** contrast (`qr_design_low_contrast`; was 4.5:1 until 2026-12-15, D8). `GET qr-templates` returns the same two fields (`tagline_en`, `tagline_ar`) in `data.design`; there is no `layout` (D9: one print layout, Brand hero; a `layout` or `powered_by` key sent by a client is ignored; the footer is always printed, D10); they never change any code image.

Existing endpoints that now render in the saved design (bytes change only for restaurants that saved one): `GET qr`, `GET qr/download`, `GET pager-qr`, `GET pager-qr/download`, `GET tables/{table}/qr`, `GET tables/{table}/qr/download`, `POST tables/qr/download-bulk` (ZIP only; `format=json` stays plain). **Unchanged, always plain:** Super Admin `GET /api/admin/restaurants/{id}/qr[/download]`, `.../tables/export`, public `GET /api/public/restaurants/{slug}/qr`. PNG never carries the frame or text (TECHNICAL Q1); SVG does.

## Print templates (part B)
| Method + path | Gate | Query | Response |
|---|---|---|---|
| `GET qr-templates` | `feature:qr_menu` + `can:qr.read` | `include_inactive=1` optional | `data: { languages[], restaurant: { name_ar, name_en, logo_url, brand_color }, design, menu: { url, svg }, counter: { url, svg }\|null (guest_paging), tables: [{ id, label, area_ar, area_en, is_active, url, svg }] (table_management; active only by default) }` |

## Dynamic codes (part C)
| Method + path | Gate | Notes |
|---|---|---|
| `GET dynamic-qrs` | `feature:qr_menu` + `can:settings.view` | list, newest first; each row `{ id, code, label, url, target_type, dining_table_id, table_label, destination\|null, is_active, created_at, svg, stats: { today, last_7, last_30, total } }` |
| `GET dynamic-qrs/{id}` | as above | row + `stats.series` (30 days `{ day, scans }`) |
| `GET dynamic-qrs/{id}/download` | as above | PNG `qr-{code}.png` in the design |
| `POST dynamic-qrs` | `can:settings.update` + `subscription.writable` | `{ label, target_type: menu\|table, dining_table_id? }` → 201; table must be this restaurant's and `table_management` on, else 422 on `dining_table_id` |
| `PATCH dynamic-qrs/{id}` | as POST | any of `label`, `target_type`, `dining_table_id`, `is_active` |
| `DELETE dynamic-qrs/{id}` | as POST | soft delete; the code is never reissued |
Another restaurant's id → 404 (tenant scope on route binding).

## Public scan
`GET /q/{code}` (`routes/web.php`, `[A-Za-z0-9]{4,16}`, `throttle:qr-scan` = `platform.qr_scan_per_minute` per IP, default 300, env `QR_SCAN_PER_MINUTE`). Active and resolvable → `302` to the menu (`publicUrl()`) or the table's current `tableUrl()`, `Cache-Control: no-store`; counted unless `MenuViewGate` says bot/preview. Anything else (unknown, disabled, deleted, inactive/deleted/foreign table, deleted restaurant) → the same bilingual page, `404`, `no-store`, `X-Robots-Tag: noindex`. Over the limit → `429`, not counted. nginx: `location ^~ /q/` in `docker/nginx/laravel.conf`.

## POS
No POS contract item; the till does not call any of these.

## Codes that follow the design since D11 (2026-12-15)
Same URLs and response shapes; only the image changes (designed when the restaurant saved a design, plain otherwise):
- `GET public/restaurants/{slug}/qr` (SVG, marketing-site demo; cached 1 day).
- `GET admin/restaurants/{restaurant}/qr` (`data.svg`) and `.../qr/download` (PNG).
- Tables JSON export `qr_png_base64`: `POST dashboard/tables/qr/download-bulk` with `format=json`, and the Super Admin tables export.
Not changed: the POS receipt/ETA QR.

