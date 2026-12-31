# 27 — Recipes, stock deducted on sale, live food cost

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 1) · **Mode:** both (offline till, cloud till, platform orders) · **Owner decision D1 (2026-12-15):** deduct when the order is placed; cancelling before preparation restores it.

## What exists today (verified 2026-12-15)
- **Offline POS:**
  - `packages/shared_module/lib/data/postgres/postgres_orders_repository.dart:831` `_issueStock()` records a stock issue **in the same transaction as the sale**, for products marked `isStocked`, one unit per unit sold.
  - Its comment says: "there is no recipe model here, so inferring that a burger consumes one of every component would manufacture stock facts. Negative stock remains valid."
  - Costing: `domain/services/stock_costing.dart`; P&L: `domain/models/profit_and_loss.dart`, `profit_report.dart`; stock UI in `management_stock_pane.dart` and `stock_item_dialog.dart`.
- **Cloud:**
  - `StockItem` (`app/Models/StockItem.php:23`, fillable includes `menu_item_id` and `unit_code`), `StockLevel`, `StockMovement`.
  - Kinds `receipt, sale, waste, adjustment, opening, transfer_in, transfer_out` (`StockMovement.php:28`); the comment says "**`sale` and the transfers have no writer**".
  - `StockLedger::replay()`, weighted-average cost, `StockAdjustmentService`, `ReceivingService`.
  - The dashboard stock page says "sales are not deducted".
- **Units:** ea, kg, g, l, ml, box, pack with UN codes (`/admin/settings/units`); POS `pos_unit.dart`, `stock_unit_guard.dart`.
- **No recipe model on either side.**

## Goal
1. A **recipe** per menu item: a list of stock items × quantity in a stock unit. Optional recipes per **size/weight option** (½ kg kofta) and per **extra** (extra sauce).
2. Each sale issues recipe × quantity for every ingredient, in the sale's transaction (offline), or when the platform records the order (cloud). This sits alongside today's "stocked product" 1:1 issue, which stays for bottled drinks.
3. **Live food cost and margin** in the item form, for each option, from weighted-average cost.
4. Cancel before preparation → reverse movement. After preparation → the owner chooses: waste or no reversal (reason code).
5. Stock counts post the difference as `adjustment` (exists) and feed the waste and difference reports.
6. Reports:
   - theoretical usage vs counted (variance) per item and period
   - food cost % per item, category and branch
   - low-stock alerts on the dashboard

## Per-mode behaviour
| Mode | Where the deduction happens | Notes |
|---|---|---|
| Offline till | Local Postgres, in the sale tx (extend `_issueStock`) | Synced to the cloud as `sale` movements via the outbox (plan 11) |
| Cloud till | Platform, when the POS order is posted (`PosOrderService`) | Idempotent on order id + line id |
| QR / waiter orders | Platform, on accept (PENDING → NEW) | D1 says at placement; for QR, "placed" = accepted. A rejected order never deducts. |

## Work breakdown
1. **Data model (both sides, additive):**
   - `recipes(id, menu_item_id, option_id NULL, yield_qty, …)`
   - `recipe_lines(recipe_id, stock_item_id, qty_milli, unit_code, waste_pct)`
   - Cloud migration plus POS migration (next PosMigration number). Contract entry in `apps/xorder-cloud/docs/coordination/` (and the POS copy) (PROPOSED → READY).
2. **Catalog sync:** recipes travel with the menu to tills (PosConfigVersion bump).
3. **Engine:** a pure function `consumptionFor(ticket) → {stockItemId: qtyMilli}`. Covers base recipe, option recipe (replaces or adds, see D3), extras, combos (sum of components), and weight options (qty × weight factor). Shared rules are written once per side and tested with the same fixtures.
4. **Writers:**
   - offline `_issueStock` extended
   - cloud `StockMovement` `sale` writer in `PosOrderService` and on QR accept
   - reversal on cancel
5. **Item form (dashboard + POS admin):** a recipe editor showing unit, live cost and margin %. Warn on missing cost ("received with no cost").
6. **Reports:**
   - variance (theoretical vs counted)
   - food cost %
   - dashboard low-stock card (threshold per stock item; exists on Tabrick)
7. **Docs, QA, tests.**

## Acceptance criteria
- Recipe "½ kg kofta" = 0.55 kg minced meat + 0.01 kg spice. Selling 2 issues 1.10 kg meat and 0.02 kg spice, at weighted-average cost, in the same tx as the sale (offline) or the same request (cloud).
- Cancel before preparing → equal reverse movements; ledger replay (`StockLedger::replay`) returns to the prior level.
- The item form shows cost and margin updating as quantities change. The same numbers appear in the POS P&L "cost of goods".
- A bottled water marked "stocked" without a recipe still issues 1:1 (no regression to `_issueStock`).
- Offline sale while disconnected → movements reach the cloud exactly once after reconnect.

## Tests
- Engine unit tests (shared fixtures, Dart + PHP).
- POS repository test extending the `_issueStock` tests.
- Cloud `StockSaleMovementTest`, idempotency test, reversal test.
- Replay test: levels and cost after a day of sales match the hand calculation.

## Risks
- **Double deduction** if a product is both "stocked" and has a recipe. Rule: a recipe wins, and the 1:1 issue is skipped.
- Negative stock: allowed, as today (comment at :831), with a dashboard warning.
- Sync volume: one movement per ingredient per line. Batch per order.
- Migrations on both sides; Postgres review by reading (tests run on SQLite).

## Open decisions
- **D2 (open):** offline tills deduct locally and sync, or does the platform deduct for every till? **Recommended:** where the sale is recorded. Offline tills locally (works with no internet, matches `_issueStock`); cloud tills and QR orders on the platform.
- **D3 (open):** do options/extras carry their own recipe? **Recommended:** yes. A size recipe **replaces** the base; an extra **adds**.
- **P27-D4:** on cancel after preparation: waste (default) or no movement?
