# Guest paging per till — implementation plan
Status: **approved 2026-12-15 ("Approve, start Stage 1"); Stage 1 built** · 2026-12-15 · Spec: `FEATURE.md` (proposed) · Verified against: monorepo `baacf5a6` + uncommitted tree of `feat/floor-sections-timers`.

## 0. What the re-check found (changes to the spec's assumptions)
| # | Finding | Evidence | Effect on the plan |
|---|---|---|---|
| F1 | **Only cloud tills upload orders.** The on-premises till app has no order upload (no `submitOrder` / `/api/pos/orders` / `CloudApi` in `apps/xorder_pos_offline/lib`). | grep, empty | Per-till paging works for **cloud tills only**. On-premises tills get the new slip layout (day number large, shift number below) but cannot page. |
| F2 | **On a cloud till the "day number" is that till's own count.** Each cloud till has its own SQLite database (`sqlite_migrator.dart:89-112`, migration 69 mirror). | `shift-order-number/TECHNICAL.md:16` | For every order that can be paged, the day number is per till per business day; two cloud tills of one branch can both have 17. Since the QR is per till this matches the owner's "it should be per terminal" (D2). Stated as decision **D5** below, not a risk. |
| F3 | "Paid" on the cloud = `orders.status = COMPLETED`. A till sale is stored `NEW` and moved to `COMPLETED` only when paid in full (`PosOrderService.php:197-203, 424-431`); voids are `CANCELLED`. | code | The per-till list filters `status = COMPLETED` (today's typed lookup has no such filter, `PagerLookupService.php:73-82`). Part-paid and open checks are never offered (closes O6). |
| F4 | The replay hash covers named fields only (`orderPayloadHash`, `PosOrderService.php:643-657`). | code | Adding `day_order_number` / `shift_order_number` to the body does not make a retried upload look like a conflicting replay. A test pins this. |
| F5 | `orders.created_at` is the **till's** sale time (`PosOrderService.php:179, 271`); `received_at` is the server's (`:257`). | code | Window uses **`received_at`** (see D6). |
| F6 | `orders.pos_terminal_id` uses `foreignId()->constrained()`: no index on PostgreSQL. | migration `2026_09_02_000600…:41` | New composite index `(pos_terminal_id, received_at)`. |
| F7 | Next free ids: POS migration **71** (70 is the latest, `migrations.dart:5226`, `sqlite_migrator.dart:127`); contract **POS-BE-038** (highest is 037 in both `docs/coordination` copies, checked). | grep | — |
| F8 | Migrations 67–70 (POS) and the day number itself are **uncommitted**. | XORD-036 entry | Stage 3 depends on them landing first. |

## 1. Decisions taken by this plan (defaults from the spec; change any before approval)
- **D5** Paging is cloud-till only (F1). Day number on a paged order = that till's count (F2).
- **D6** The list shows that till's orders **received by the cloud** in the last **10 min**, `status = COMPLETED`, page-eligible, newest first, max **3**. `received_at` so a till with a wrong clock still pages; a till that drains a backlog late shows its newest *received* order first, which is what the guest standing there just paid for. (O2 default.)
- **D7** Per-till token: new column `pos_terminals.pager_token` (40 random chars, unique), **backfilled in the migration** for existing tills and set on create, so the dashboard GET stays read-only. (O1 default.)
- **D8** Restaurant-wide counter QR + typed number: **kept** (O3 default). Plus: when an order has a day number, the typed lookup also matches it, so a guest who types the big number from the new slip is found. If that is ambiguous (two cloud tills), the page asks for the full invoice number, as today (shared-QR BR-6).
- **D9** Guest's order dropped out of the list: page shows "Not in the list? Type your number" → the existing typed lookup (O4 default).
- **D10** Tracking page payload gains `shift_ref` (additive); `ref` becomes the day number when present.

## 2. Stages
Each stage is shippable alone and in this order (producer before consumer, additive schema first).

### Stage 1 — Cloud: per-till QR, list and confirm (no till change)
Works with today's tills: shows the invoice tail until Stage 3.
- **Migration** `2026_12_15_000300_add_pager_token_to_pos_terminals`: nullable `pager_token` string(40) + unique; backfill each row with `Str::random(40)` in chunks. `2026_12_15_000400_add_terminal_index_to_orders`: index `(pos_terminal_id, received_at)`.
- `PosTerminal` model: set `pager_token` on `creating`.
- **Service** `TerminalPagerService` (new, next to `PagerLookupService`):
  - `terminal(Restaurant, token)` → active, non-revoked till of that restaurant or null.
  - `recent(PosTerminal)` → the list (D6).
  - `confirm(PosTerminal, orderId)` → re-checks the order belongs to that till, is in the window, is `COMPLETED` and eligible, then reuses `PagerLookupService::page()` (made public or extracted) to give the token. A bare order id from another till, restaurant or window → not found.
- **Routes** (public, own throttles like `pager-lookup`, `routes/api.php:1056`):
  - `GET public/restaurants/{slug}/pager/{token}` → `{terminal: {name}, orders: [{id, ref, shift_ref, status}]}`.
  - `POST public/restaurants/{slug}/pager/{token}/confirm` `{order_id}` → `{token}` (tracking token).
  - Slug and token must both match; unknown or revoked → 404.
- **Dashboard**: `GET dashboard/pager-qr/terminals` → active tills grouped by branch with `join_url`, `svg` (in `QrDesign`), and `GET dashboard/pager-qr/terminals/{id}/download` (PNG). Same middleware as `pager-qr` (`settings.view` + `feature:guest_paging`, `routes/api.php:388-392`). Terminal looked up through the tenant scope → cross-tenant 404.
- `Restaurant::pagerTerminalUrl(PosTerminal)` → `{menu host}/menu/p/{token}`.
- **Menu app** (`apps/menu`): `/menu/p/{token}` page: "Is this your order? **17**" + confirm, alternatives as buttons, "not here yet" with auto-retry, "Not in the list? Type your number" → existing `/menu/p`. On confirm → the existing tracking page. en + ar.
- **Web app**: `PagerQrView.vue` lists each till's QR with download and print; print page `source=counter&terminals=…` prints one card per till with the till name at the bottom (reuse the D12 table-name line). en + ar.
- **Tests (PHPUnit, SQLite)**: list content/order/limit/window/status filter (AC-1, AC-3), other till not listed (AC-3), cross-tenant and revoked token 404 (AC-4), empty list (AC-5), confirm idempotent + two phones (AC-2), confirm of an order from another till / outside window → 404, throttle 429 (AC-11), dashboard list + download + cross-tenant 404 + feature gate (AC-9), migration backfill gives every till a distinct token. Unit tests for `qrPrint.js` counter-per-till cards (Vitest exists in `apps/web`).
- **Rollback**: remove routes/pages; the two migrations are additive (down drops the column and index).

### Stage 2 — Cloud: accept and show the numbers (contract POS-BE-038)
- Contract item **POS-BE-038 PROPOSED** in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` (+ the POS copy): `POST /api/pos/orders` accepts optional `day_order_number`, `shift_order_number` (integer 1–999999); response unchanged; old tills omit them.
- **Migration** `2026_12_15_000500_add_order_numbers_to_orders`: nullable `day_order_number`, `shift_order_number` (unsigned int). No backfill.
- `StorePosOrderRequest`: two `nullable|integer|min:1|max:999999` rules. `PosOrderService`: store them on create only; a replay keeps what is stored (not in the hash, F4).
- `PagerLookupService::page()` and the list: `ref` = day number when present, else invoice tail (BR-10); typed lookup also matches the day number (D8).
- Tracking payload: `shift_ref` added (D10); menu tracking page shows day number large, shift number below.
- **Tests**: stored with and without fields (AC-6), validation (0, negative, string), replay with the new fields is not a conflict (F4), typed lookup by day number + ambiguity, tracking payload shape.
- **Rollback**: fields ignored; columns stay null.

### Stage 3 — POS: shift order number, upload, slip
Needs migrations 67–70 and XORD-036 committed first (F8).
- **Migration 71** (PostgreSQL `migrations.dart` + `sqliteUpgrades[71]`): `pos_orders.shift_order_number integer`; counter `pos_shifts.last_order_number integer not null default 0`; trigger after the day-number one: when `shift_id` is set and the number is null, `UPDATE pos_shifts SET last_order_number = last_order_number + 1 WHERE id = NEW.shift_id RETURNING …` (row lock, same pattern as migration 69). Till grants: the till role may stamp but not renumber (as XORD-036).
- Repository: `submit` / `voidOrder` / replay return `shiftOrderNumber`; `SubmitOrderResult`, `OrderRecord`, history query.
- Cloud flavour `outbox_drain.dart`: select `o.day_order_number, o.shift_order_number`, send both (`buildOrderRequest`, `:345`).
- **Slip** `receipt_document.dart`: day number as a large centred block at the top (below the header), "Shift order 5" small under it; invoice number stays where it is; the old secondary day-number row (`:315-321`) is removed. Strings en + ar.
- **Tests**: shift numbering on PostgreSQL and SQLite (first = 1, second till own count, new shift restarts, void keeps, replay spends none, no shift → null) (AC-7); grants; `buildOrderRequest` shape; `receipt_document_test` (AC-8), reprint identical.
- **Rollback**: a POS migration is not reversible in place; the column and counter are additive and harmless if unused.

## 3. Impact
- **Tenant isolation**: public routes resolve restaurant by slug, then the till by token *within* it; confirm re-checks the order's till. No ids from the request reach another tenant.
- **Money / order state**: none. Paging tokens and `PREPARING` are set exactly as today; status, totals and payments untouched.
- **Contract**: additive request fields (POS-BE-038) and additive response field (`shift_ref`). Old till + new cloud: works (invoice tail). New till + old cloud: Laravel ignores unknown fields; numbers not shown.
- **PostgreSQL (by reading only; tests run on SQLite)**: the `orders` index build takes a write lock for its duration on production — small table today, but it should go in a quiet hour; Laravel migrations can't use `CREATE INDEX CONCURRENTLY` inside their transaction. The `pos_terminals` backfill is a few rows.
- **Venue models**: café and food truck benefit (counter, pay first, cloud till); restaurant counter pickup benefits; cloud kitchen not applicable; an on-premises till venue gets the slip change only (F1).

## 4. Deploy order
1. Cloud Stage 1 (+ Stage 2 can ship together): migrations run on deploy (`migrate --force`). Reprint counter QRs per till.
2. POS release with Stage 3, after XORD-036 / migrations 67–70; every till of a branch updated before migration 71 runs on a shared PostgreSQL.

## 5. Verification commands
- Cloud: `cd apps/xorder-cloud/apps/api && php artisan test --filter 'TerminalPager|PagerLookup|PosOrder|PagerQr'`, then the full suite; `vendor/bin/pint --test` on changed files; `cd apps/xorder-cloud && pnpm --filter @xorder/web test` (Vitest) and `pnpm build`.
- POS: `cd apps/xorder-pos && flutter analyze` and `flutter test` in `packages/shared_module`, `apps/xorder_pos_cloud`, `apps/xorder_pos_offline`; PostgreSQL suites via `scripts/check.sh` only with your consent (local throwaway database).
- Person: the local Docker stack at `elmenzlawy.192.168.1.39.sslip.io:8080` with a phone (scan, confirm, Ready rings); the slip on paper in Arabic.

## 6. Approvals needed
1. The plan and decisions D5–D10.
2. Cloud migrations: `pos_terminals.pager_token` (+ backfill), `orders` index, `orders` number columns.
3. Contract POS-BE-038 (PROPOSED → READY once both sides are tested).
4. POS migration 71 and the slip layout change.
5. Running the new migrations on the local Docker stack (`xorder-doppler`, not production) to test on a phone.
Nothing is committed or pushed; production is only reached by your own push to `main` after `/release-check`.
