# Technical plan: dine-in-order-review-flag

Status: **approved 2026-12-28 ("approve, build all") and built, uncommitted**. As built: the till clear is `Http/Controllers/Pos/TableCheckController.php::roundChecked`, the waiter clear `Http/Controllers/PosWaiter/FloorController.php::roundChecked`, tests in `tests/Feature/RoundReviewFlagTest.php` and `tests/Feature/Pos/{PosRoundCheckTest,WaiterRoundCheckTest}.php`; after review the waiter clear also requires `pos.operate`, the flag computation can never refuse an order, a refused LAN clear answers `REFUSED` and an open sale screen follows the flag from the floor refresh (see CHANGELOG) · first written 2026-12-28 · Verified against monorepo `ac3bdbc4` (branch `feat/floor-sections-timers`; only this docs folder untracked) · Spec: `FEATURE.md` (D1–D6)

## 1. Discrepancies found while planning (spec vs code)
- **Waiter clears through its own routes.** The waiter handheld does not call `pos/tables/*`. It uses `pos/waiter/{slug}/v1/tables/{table}/check|ops` (`apps/xorder-cloud/apps/api/routes/api.php:1003-1006`, `waiter:shift` middleware). Both the till and the waiter build the floor and check through one service, `App\Services\WaiterCheckService::floor()` (`:61-105`) and `build()` (`:1066-1087`), reached from the till via `PosTableCheckService::floor()`/`check()` (`:44-75`). So one producer change reaches both apps, and the clear action needs one route per wire.
- **"Who cleared" is already solved on the till.** Till writes name the staff member as `acting_user_id` and require `pos.operate` (`PosTableCheckService::actor()`, `:527-542`). That is exactly D5 ("any signed-in staff"). The waiter wire knows its user from the waiter session.
- **The check has no rounds array.** Rounds show only as `lines[].round` (a sequence number, `WaiterCheckService.php:~1039`). The flag is therefore exposed as a new additive `rounds_to_check` list keyed by round `sequence`. Line shapes don't change.
- **The location is already stored when sent.** `menu_sessions.latitude/longitude/accuracy_m` are saved whenever the menu sends them (`PublicTableController.php:85-89`). The menu sends them only when `geofence_required` is true (`apps/xorder-cloud/apps/menu/src/composables/useTableSession.js:130-146`), which is false platform-wide today (`config/platform.php:89`).
- **The directory upsert has 3 callers** (`PublicOrderController.php:109`, `PublicCustomerController.php:43`, `PosCustomerService.php:51`). All destructure by position, so appending a 3rd element is backwards-compatible.
- **The contract ledgers differ.** The cloud copy mentions `POS-BE-037` (`apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:928`) and the POS copy tops out at `POS-BE-036`. The new item is **POS-BE-038**, written in the cloud copy (the owner) and mirrored to the POS copy in the same change.

## 2. Reuse (do not duplicate, do not regress)
| Existing | Used for |
|---|---|
| `CustomerDirectory::upsert` | "new phone" (capture `exists` before `save()`) |
| `BranchEgressIpService::matches()` | `off_network` at order time (only a definite `false` flags) |
| `GeoFence::isEnforceable()`, `GeoFence::contains()` with the same capped accuracy tolerance as `PublicTableController::enforceGeofence` | `off_site` |
| `PosTableCheckService::actor()` | the till's clearer, `pos.operate` |
| Waiter session user (`waiter:shift`) | the waiter's clearer |
| `WaiterCheckService::floor()/build()` | the single producer of the floor and check for both apps |
| `TableVisit.check_version` | **not** bumped by clearing (the money doesn't change; see 4.3) |

## 3. Domain lens
Serves **restaurant** (and a **café** that uses table QR). **Food truck** and **cloud kitchen** have no table sessions, so no code path reaches them, and none of the new keys appear for them. Leans on no known gap (tips, aggregators, KDS, recipes, loyalty, multi-brand). Q2 (peak): flagging adds no wait and no extra step before the kitchen. Q3 (who): any staff member holding `pos.operate`, recorded by user id.

## 4. Design
### 4.1 Schema: one additive migration (needs approval)
`database/migrations/2026_12_28_000100_add_review_flag_to_order_rounds_table.php` on `order_rounds`:
| Column | Type | Note |
|---|---|---|
| `review_reasons` | `json` nullable | list of codes, ordered `off_site, off_network, new_customer, no_phone`. null = nothing to check |
| `checked_at` | `timestamp` nullable | |
| `checked_by_user_id` | `foreignId` nullable → `users`, `nullOnDelete` | |
| `checked_by_terminal_id` | `foreignId` nullable → `pos_terminals`, `nullOnDelete` | null when cleared from the waiter app |

No index: it's read per visit through `order_id`, which is already indexed by the unique `(order_id, sequence)`. Nullable columns with no default mean PostgreSQL does a metadata-only `ALTER` with no table rewrite. `down()` drops the 4 columns. Reviewed by reading only; SQLite tests don't exercise PostgreSQL json.

### 4.2 Producer: deciding the reasons (cloud, public order)
New `App\Services\RoundReviewSignals` (one method, `reasons(MenuSession $session, ?bool $phoneKnown, ?string $clientIp): ?array`):
- `off_site`: the branch has `geofence_enabled` and an enforceable fence **and** `geofence_enforcement` is false **and** (the session has no lat/lng **or** `!GeoFence::contains(lat, lng, fence, min(accuracy, MAX_TOL))`). When enforcement is true it never fires (BR-4). The tolerance constant moves from `PublicTableController` into `GeoFence` (or is read from there), so both use the same number.
- `off_network`: `matches(branch, ip) === false`.
- `new_customer`: `$phoneKnown === false`. `no_phone`: `$phoneKnown === null` (no phone, **or** the upsert threw, D6).
- Returns null when nothing matched.

`CustomerDirectory::upsert` returns `[$customer, $address, $known]`. `$known` is captured as `$customer->exists` before `save()`, null when there's no phone or on the catch path.

`PublicOrderController::store`: compute once after resolving the session, only when `$session !== null && ! $pending` (BR-2: in-system, dine-in, QR). Pass to `recordRound`, which sets `review_reasons`. Nothing else in the transaction changes: no extra lock, no `check_version` bump (BR-1, AC-10).

### 4.3 Menu: ask for location as a signal (D4)
- `PublicTableController::context()`: new additive key `location_requested`, true when the branch is fenced (`geofence_enabled` and enforceable) and enforcement is off. `geofence_required` is unchanged.
- `useTableSession.js`: when `location_requested && !geofence_required`, try `bestPosition()`. On **any** failure, continue with `coords = null` and **never** set `tableError`. The existing `geofence_required` path is untouched.
- `createSession` already stores whatever lat/lng arrive. No server change is needed there.

### 4.4 Contract POS-BE-038 (additive, both wires)
- **Floor** `tables[]`: `rounds_to_check: <int>` (count of flagged, uncleared rounds on the open visit). It is left out when 0, following the existing `array_filter(... !== null)` convention, so old payloads are byte-identical for unflagged tables. It also feeds `floor_version` automatically (the md5 of the tables), so the till sees the change.
- **Check**: `rounds_to_check: [{round: <sequence>, reasons: [codes], placed_at: ISO}]`. Only uncleared ones, left out when empty.
- **Clear (till)**: `POST /api/pos/tables/{table}/rounds/{round}/checked`, body `{acting_user_id}`. Same device middleware group as `ops` (`routes/api.php:962-966`). `{round}` is the sequence on the table's open visit.
- **Clear (waiter)**: `POST /api/pos/waiter/{slug}/v1/tables/{table}/rounds/{round}/checked`, in the `waiter:shift` group.
- Both return the fresh check. Clearing an already-cleared round returns 200 with the same check (idempotent, BR-5). A round not on this table's open visit returns `NOT_FOUND` 404 in each wire's own error shape (tenant and branch scoping as the check routes, AC-9). Clearing writes `checked_at` and `checked_by_*` and does **not** bump `check_version`: the bill didn't change, and bumping would make a till with queued edits get `CHECK_CHANGED` for nothing.

### 4.5 Consumers: POS (Flutter)
Traced by a read-only sweep (paths under `apps/xorder-pos/`; **not run**):
- **Till (cloud).** There are no Dart models; responses are read as maps.
  - The floor is read in `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:455-512`, tolerantly (`as X?`, `?? default`). The check becomes a `Ticket` in `_ticketFrom` (`:1813`), and lines carry `round` into `TicketLine.roundNumber` (`:1981`, `:2025`).
  - The HTTP client is `apps/xorder-pos/packages/shared_module/lib/data/cloud/cloud_api.dart:327-352`.
  - The staff member is sent as `acting_user_id` from `signedInStaffProvider` (`apps/xorder-pos/apps/xorder_pos_cloud/lib/wiring.dart:68`). The store refuses with no one signed in (`platform_parked_store.dart:580`).
  - Change: read `rounds_to_check` (floor count, check list) into `DiningTable` / `Ticket` with missing = none. Add `CloudApi.checkRound(table, round, actingUserId)`. Draw a marker on `TableCard` (`apps/xorder-pos/packages/shared_module/lib/features/floor/floor_screen.dart:525`). Draw a banner in `CartPanel` (`features/sale/widgets/cart_panel.dart:114`) listing the flagged round(s) and reasons, with a "Checked" button. Lines are not regrouped by round.
- **Waiter app: two wires.** The handheld talks either to the cloud (`/api/pos/waiter/{slug}`, `apps/xorder-pos/apps/xorder_pos_waiter/lib/mode.dart:47`) or to the **till over the LAN**, which serves the same wire from `apps/xorder-pos/packages/shared_module/lib/features/waiter_link/till_waiter_backend.dart`. Models are in `apps/xorder-pos/packages/xorder_waiter_link/lib/src/wire.dart` (`WaiterTable` `:484`, `WaiterFloor` `:535`, `WaiterCheck` `:643`) with tolerant parsing (`:36-38`).
  - Change: add `roundsToCheck` to `WaiterTable` and `WaiterCheck`, and a `checkRound` call to the link. The **till's LAN backend passes the cloud fields through and forwards the clear** to the cloud as the waiter's user. Draw a marker on `_TableTile` (`apps/xorder-pos/apps/xorder_pos_waiter/lib/screens/floor_screen.dart:226`) and a banner in `CheckScreen` (`check_screen.dart:23`).
- **Strings.** There are no ARB files. Strings are sealed classes, so a missing translation fails the build.
  - Till: `apps/xorder-pos/packages/shared_module/lib/core/l10n/app_strings.dart` (`AppStrings :36`, `EnStrings :3057`, `ArStrings :8856`).
  - Waiter: `apps/xorder-pos/apps/xorder_pos_waiter/lib/strings.dart`.
  - New strings: "Needs a check", "Checked", and one per reason (first visit / no phone / not on the restaurant Wi-Fi / outside the restaurant area), in English and Arabic.
- **Offline POS** (`xorder_pos_offline`): has no cloud check, so it's not touched.

## 5. Stages
| # | Repo / paths | Change | Tests (must pass before next stage) | Rollback |
|---|---|---|---|---|
| 1 | cloud `apps/xorder-cloud/apps/api/database/migrations/…`, `Models/OrderRound.php` | migration (4.1), casts (`review_reasons` array, `checked_at` datetime) | full cloud suite still green (schema only) | drop the migration file. It was never run on a real DB |
| 2 | cloud `Services/CustomerDirectory.php`, new `Services/RoundReviewSignals.php`, `Support/GeoFence.php`, `Http/Controllers/Public/PublicOrderController.php`, `PublicTableController.php` | producer (4.2) plus the `location_requested` key | new `tests/Feature/RoundReviewFlagTest.php`: AC-1…AC-6, AC-10 (total and `check_version` identical flagged vs unflagged), Arabic-digit phone counts as known, upsert failure gives `no_phone`, enforcement-on gives no `off_site`. Existing `PublicOrder*`, `TableSession*`, `Geofence*`, `CustomerDirectory*` tests re-run | revert the files. The columns stay null |
| 3 | cloud `Services/WaiterCheckService.php`, `PosTableCheckService.php`, `Http/Controllers/Pos/TableCheckController.php`, waiter `PosWaiter/FloorController.php`, `routes/api.php` | contract (4.4) | new `tests/Feature/Pos/PosRoundCheckTest.php`: floor and check keys (AC-7), clear plus idempotent retry (AC-8), another restaurant or branch gives 404, unknown `acting_user_id` gives 422, missing `pos.operate` gives 403 (AC-9), clear doesn't change `version`; the same on the waiter wire. Existing `PosFloor*`, `PosTableCheck*`, `Waiter*` tests unchanged and green | revert. Old POS ignores the keys |
| 3b | `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` plus the POS copy | write POS-BE-038 as **PROPOSED**, then **READY** after stage 3 is green | n/a (docs) | revert doc |
| 4a | POS `apps/xorder-pos/packages/shared_module` (cloud_api, floor, cart_panel, app_strings), `apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart` | till: parse, marker, banner, "Checked" (sends `acting_user_id`) | extend `platform_parked_store_test.dart` (key present / missing / cleared), `floor_screen_test.dart` (marker), `flutter analyze` | revert. The server tolerates no clears |
| 4b | POS `apps/xorder-pos/packages/xorder_waiter_link` (wire), `shared_module/.../till_waiter_backend.dart`, `apps/xorder-pos/apps/xorder_pos_waiter` (floor, check, strings) | waiter on both wires; the till passes fields through and forwards the clear | `waiter_link_test.dart` (parse plus missing key), `till_waiter_backend_test.dart` (pass-through plus forwarding), `waiter_flow_test.dart` | revert 4b alone; the till (4a) stands on its own |
| 5 | menu `apps/xorder-cloud/apps/menu/src/composables/useTableSession.js` | soft location (4.3) | `pnpm --filter … build`. **No JS test framework exists**, so manual: fenced branch with enforcement off, deny GPS → menu opens and the round is flagged `off_site` | revert. Sessions simply carry no location |

## 6. Verification commands
- Cloud: `cd apps/xorder-cloud/apps/api && php artisan test --filter 'RoundReviewFlag|PosRoundCheck'`, then `php artisan test` (SQLite `:memory:`).
- POS: `cd apps/xorder-pos && flutter analyze && flutter test` on the stage 4a and 4b test files, run in their packages. The PostgreSQL suites are not touched by this change, so `scripts/check.sh` is only needed at release.
- Vue: `cd apps/xorder-cloud && pnpm build`.

## 7. Rollout order
1. Cloud (stages 1–3, 5) deploys first: additive keys and a new route. An old till and old waiter app see nothing new and break nothing.
2. POS release (stage 4) after. A new POS against an old server finds no `rounds_to_check` and shows no flags.
3. Flags raised before the POS update simply wait. They're harmless (BR-1).

## 8. Approvals needed
- **Migration** on `order_rounds` (stage 1). It's written only, never run against a real database.
- **Contract change** POS-BE-038 (additive keys, 2 new routes).
- Anything reaching `xorder-cloud` `main` (production deploy) is out of scope of this plan. No commit or push without your say-so.
- Not money or order state: totals, transitions and `check_version` are untouched by design.

## 9. Open questions
- None blocking. Q4 and Q5 in FEATURE.md stay as unrequested suggestions.
