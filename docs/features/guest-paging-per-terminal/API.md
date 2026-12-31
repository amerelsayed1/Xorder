# API — guest-paging-per-terminal
As built, Stage 1 (2026-12-15), uncommitted on `feat/floor-sections-timers`. Source: `apps/xorder-cloud/apps/api/routes/api.php`, `PagerLookupController`, `Dashboard\PagerQrController`, `TerminalPagerService`.

## Public (no login)
Restaurant from `{slug}` (must be publicly visible and have `guest_paging`, else 403); till from `{token}` (40 alphanumerics, `pos_terminals.pager_token`, this restaurant, state `active`, else 404 "This counter QR is no longer active.").

### `GET /api/public/restaurants/{slug}/pager/{token}` — throttle 240/min (`pager-terminal`)
```json
{"data": {
  "restaurant": {"name": "…", "name_ar": "…", "name_en": "…", "default_language": "ar", "bilingual": true, "logo_url": "…", "brand_color": "#…"},
  "terminal": {"name": "Till 1"},
  "orders": [{"id": 812, "ref": "17", "shift_ref": null}]
}}
```
`orders`: that till's `channel = pos` orders with `status = COMPLETED` (paid in full), page-eligible type, `received_at` within `platform.guest_paging.terminal_window_minutes` (default 10), newest first, at most `terminal_list_size` (default 3). `ref` = `pickup_display_ref`, else the invoice tail. `shift_ref` is always `null` until Stage 2. `Cache-Control: no-store`.

### `POST /api/public/restaurants/{slug}/pager/{token}/confirm` — throttle 120/min (`pager-confirm`)
Body `{"order_id": 812}` (required integer ≥ 1, else 422).
- 200 `{"data": {"state": "found", "tracking_token": "<40 chars>"}}` — only if the order is in that till's list right now. Gives the order a tracking token and `PREPARING` if it has none; same token on every repeat (idempotent).
- 404 `{"data": {"state": "not_found"}}` — not in the list (other till, outside the window, not paid, unknown).

## Dashboard (`settings.view` + `feature:guest_paging`, tenant-scoped)
- `GET /api/dashboard/pager-qr/terminals` → `{"data": [{"id", "name", "branch": {"id","name_en","name_ar"}|null, "join_url", "svg"}]}` — active tills only; `join_url` = `{menu host}/menu/p/{token}`; `svg` in the restaurant's QR design.
- `GET /api/dashboard/pager-qr/terminals/{id}/download` → PNG 600 px, `qr-counter-{slug}-till-{id}.png`; another restaurant's or a revoked till → 404.

## Unchanged
`/api/public/restaurants/{slug}/pager-lookup` (typed number), `/api/dashboard/pager-qr[/download]`, `POST /api/pos/orders`. `pager_token` is hidden from every till/terminal payload (`PosTerminal::$hidden`).
