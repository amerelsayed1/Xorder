# Changelog — guest-paging-per-terminal

## 2026-12-15 — Stage 1 built (uncommitted)
- Each active till has its own counter QR (`/menu/p/{token}`), listed, downloadable and printable (Brand hero, till name at the bottom) on the dashboard counter QR page; the restaurant-wide QR stays below it.
- Guest page: "Is this your order? 17" with the till's previous one or two paid orders as one-tap alternatives; "not here yet" retries for about a minute; link to the type-your-number page.
- Public API `GET/POST public/restaurants/{slug}/pager/{token}[/confirm]`; dashboard `pager-qr/terminals[/{id}/download]`.
- Migrations: `pos_terminals.pager_token` (+ backfill), index `orders (pos_terminal_id, received_at)`.
- Spec written (FEATURE.md) and plan (TECHNICAL.md) approved the same day.
