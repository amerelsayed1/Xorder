# POS refunds — technical notes

Feature slug `pos-refunds` (inventory row `docs/FEATURE_INVENTORY.md:85`, module `shifts-and-cash`). This folder was created on 2026-12-28 for the XORD-152 fix plan. The other six files of the feature folder do not exist yet: documentation gap, to be written by `/project-documentation feature pos-refunds`.

---

## Plan: XORD-152 — dine-in refunds refused by the platform

Status: **proposed, awaiting approval** · 2026-12-28 · Verified against monorepo `456542f0` (`feat/floor-sections-timers`). Specification: `docs/harness/investigations/dine-in-refund-422-line-not-on-order.md`.

### 1. Re-verification on the current tree (plan step 1)

| Claim in the report | Still true? | Evidence |
|---|---|---|
| Table-round lines are written without `client_line_id` | Yes | `WaiterCheckService.php:775-791` |
| The till's later §006 report is a replay, and its lines are never read | Yes | `PosOrderService.php:56-66` |
| A refund finds lines only by `order_item_id` or `client_line_id` | Yes | `PosRefundService.php:259-279` |
| Replay lookup is tenant-scoped | Yes | `PosDeviceAuth.php:77` sets the tenant; `Order` and `OrderItem` use `BelongsToRestaurant` |
| The till's report maps one-to-one onto `order_items` | Yes, for a 2-round order | Order 29: items `59,60,61,62` (round 35) + `67` (round 38) ↔ report lines `5,6,7,8,9`, same `menu_item_id`, quantity and `unit_price_minor`, same order |
| Sent lines can be removed on the platform after sending | No | Only a whole-table void exists (`PosTableCheckService.php:353`); ops `qty`/`remove` act on drafts |
| Held refunds can be retried | Yes, by a person | Held-sync dialog, Retry needs `terminal.manage` (`shared_module/lib/features/sync/held_sync_dialog.dart:29-31`) |

**New finding (it changes the scope).** Even once the line resolves, the live refund would still be refused. `PosRefundService.php:120-131` requires the tenders to equal the sum of the line `amount_minor`s, and a line's amount is the money handed back for that line (`:151-162` caps the sum at the order total).

The till does not send that. It sends each line's bare `line_total_minor` as the line amount (`outbox_drain.dart:1424-1438`, read from `pos_refund_lines.line_total_minor`, `postgres_refunds_repository.dart:171-186`), and the refund's full total as the tender. The live request was line `6000`, tender `7545`.

- **Dine-in:** service (12%) is always on top, so line ≠ tender on every dine-in line refund.
- **Takeaway on this VAT-inclusive branch:** F8 adds VAT on top, so line ≠ tender as well.

Line refunds from the cloud till are therefore refused today by two independent checks. The throwaway reproduction used equal amounts, so it saw only the first.

**Option A on its own would turn "line not on that order" into "tenders must equal the refund lines".** It is necessary, not sufficient.

### 2. What a dine-in refund needs to succeed

| # | Piece | App | Fixes |
|---|---|---|---|
| A | Platform stamps the till's `client_line_id` on table-settled lines when the §006 report replays | cloud | line lookup (XORD-152 as filed) |
| B | Till sends each refund line's **money handed back** (its share of the refund total, service and tax included), so lines add up to the tenders | POS | tender check (new, to file as **XORD-153**) |
| C | Till computes that total VAT-inclusive where the branch prices include VAT (F8, `refund_engine.dart:363-368`) | POS | refund amount (F8, to file as **XORD-154**) |

B without C would make the platform **accept a wrong amount**: 75.45 instead of 67.20 passes both checks, because it is below the order total. So B and C ship together, and both after A or with it.

### 3. Stages

**Stage 1 — cloud: stamp line keys at replay (option A).**
- **Where:** `apps/xorder-cloud/apps/api/app/Services/PosOrderService.php`, the replay branch at `:56-66`, as a small private method.
- **Gate:** run only when all of these hold: `$existing->payload_hash === null` (table-settled), every item of the order has a NULL `client_line_id`, and the request carries a `client_line_id` on every line. Otherwise return the replay exactly as today.
- **Match (all or nothing):** the order's items, in `id` order, against the request's lines, in request order.
  - The counts must be equal.
  - At every position, `menu_item_id` must be equal (both NULL counts as equal only if the names also match), and so must `quantity` and `unit_price_minor` (the request's value; when the request has none, compare `menu_item_id` and `quantity` only).
  - Any difference stamps nothing.
  - No option-id compare: `order_items` stores option names, not ids.
- **Write:** one short `DB::transaction` with `lockForUpdate` on the order's items. Re-check that the keys are still NULL under the lock, then set `client_line_id` per item, then re-load the order.
  - A second replay is a no-op, because the keys are no longer NULL.
  - The unique `(order_id, client_line_id)` index cannot be hit: keys are only written onto NULLs, and the request validates `distinct`.
- **Unchanged:**
  - The response shape.
  - The 200 status.
  - The payload-mismatch rule for §006 orders.
  - Prices, totals and payments.
  - Refunds never mutating the order.

  The only visible difference is that the replay's 200 body now shows the stamped keys in `items[].client_line_id`, where it used to show null.
- **Tests** in `tests/Feature/Pos/PosTableChecksTest.php`, next to `test_the_tills_later_order_report_of_a_settled_table_is_a_replay`:
  1. Settle, then report with keys: the items are keyed, and a refund by `client_line_id` with lines equal to the tenders returns 201 with a credit note.
  2. Two rounds, including the same dish twice: keyed in order.
  3. A report whose count, item, quantity or price differs: nothing stamped, and the refund by `client_line_id` is still 422.
  4. Replay twice: the second changes nothing, no 500.
  5. A report without `client_line_id`s: unchanged behaviour.
  6. A §006-created order: its replay is untouched, and a payload mismatch is still 422.
  7. Another restaurant's terminal reusing the `client_transaction_id`: the first restaurant's items are untouched.
- **Rollback:** revert the method. Keys already written are harmless: they are what §006 orders carry anyway.

**Stage 2 — till: refund line amounts that add up to the tenders (B).**
- **Where:** the refund quote, either `packages/shared_module/lib/domain/services/refund_engine.dart` or the persisted refund line. Each line gets its share of the refund total, by the engine's existing pro-rata allocation; the clearing remainder (`_remainder`) goes on the last line, so the lines sum exactly to the tender.
- **Storage:** either a new `pos_refund_lines.refund_minor` column (PostgreSQL migration plus a `sqliteUpgrades` entry) or the share computed when the request is built. Decided in the implement phase after reading the engine; the plan prefers **computing at request build**, to avoid a migration.
- **Tests:** a `refund_engine` unit test, plus an `outbox_drain_test` checking that the lines add up to the tenders for a dine-in refund with service, on both engines (`POS_TEST_ENGINE=sqlite`).

**Stage 3 — till: VAT-inclusive refund maths (C, F8).**
- **Where:** `refund_engine.dart:363-368`. Mirror the sale's tax mode: when prices include VAT, the share is `line × (1 + service)`, with the VAT inside it, not added on top.
- **Test:** a `refund_engine` unit test with shift 2's numbers. Refunding 1 × 60 from the 425.60 bill gives 67.20, not 75.45; plus the takeaway case (30 gives 30.00, not 33.68).

**Stage 4 — docs and tracker.**
- File XORD-153 (B) and XORD-154 (C). Tick XORD-152 only with the stage-1 test named.
- Add a note to `BACKEND_TO_POS.md` under POS-BE-010/034 on the replay stamping.
- Fill in this folder's API, TEST_PLAN, TEST_REPORT and CHANGELOG.

### 4. Impact

- **Contracts:**
  - No new endpoint, no field added or removed.
  - The §006 replay of a table order now writes keys. That is a behaviour change, to be recorded in the coordination ledger.
  - §010's request shape is unchanged; the till starts sending line amounts that mean what the contract already says.
- **Schema:** none for stage 1. Possibly one additive till column for stage 2, which the plan prefers to avoid.
- **Deploy order:**
  - Cloud stage 1 first. It is safe with old tills: they gain line resolution, and still fail the tender check until stages 2–3.
  - Then a till release with stages 2–3.
  - An old platform with a new till: refunds still 422 on the line lookup, as today. Nothing gets worse.
- **Historic data:** stamping only happens when a report replays after the deploy. Orders already settled and reported, including any held refund, stay unkeyed: a manager's Retry will keep failing. See §6, question 1.
- **Tenancy:** the replay query stays tenant-scoped; no new lookup by id across tenants.
- **Money and order integrity:** no total, price or payment is changed. Stages 2–3 change what the till refunds, which is a money change.
- **Domain:**
  - Fixes refunds for restaurants and seated cafés.
  - Fixes counter refunds wherever tax is added (stages 2–3).
  - No effect on food trucks or cloud kitchens beyond that; no table is assumed.
- **Unrelated dirty work:** uncommitted menu-popup files in `apps/xorder-cloud/apps/api` (`routes/api.php`, `Restaurant.php`, `lang/*/xorder.php`, three new migrations, `MenuPopupTest.php`) and four `apps/web`/`packages/ui` files. None is touched; the full API suite will include `MenuPopupTest`.

### 5. Verification commands

```bash
cd apps/xorder-cloud/apps/api && doppler run -- php artisan test --filter 'PosTableChecks|PosRefunds|PosRefundByAmount|WaiterOrderAttribution'
cd apps/xorder-cloud/apps/api && doppler run -- php artisan test
cd apps/xorder-pos/packages/shared_module && flutter analyze && flutter test test/domain
cd apps/xorder-pos/apps/xorder_pos_cloud && flutter test test/data/outbox_drain_test.dart && POS_TEST_ENGINE=sqlite flutter test test/data/outbox_drain_test.dart
```

The SQLite API suite cannot prove PostgreSQL behaviour of `lockForUpdate`; that is reviewed by reading. Finally: a fresh dine-in order on the local till, refunded end to end, checking the `pos_refunds` row and the credit note.

### 6. Approvals needed and open questions

**Approvals:**
- Stage 1 changes order behaviour on `POST /api/pos/orders` and will reach `xorder-cloud` `main` (production). It needs `/release-check` first, and the user pushes.
- Stages 2–3 change refund money on the till.
- Route the finished change through `/security-audit` (money and order integrity).

**Open questions:**
1. **Historic table orders** (order 33's held refund on this till; possibly some on production). Options:
   - (a) leave them; a manager refunds by amount instead;
   - (b) add a till step that re-sends the order report before retrying a refund held with "line not on that order";
   - (c) a one-off backfill.
   Not in this plan until chosen.
2. **Scope:** stage 1 only (XORD-152 exactly as filed, refunds still refused on the tender check), or stages 1–3 (dine-in refunds actually work)?
3. Should the held refund's "refunded" toast say the refund is unconfirmed until the platform accepts it? Separate UX item; not planned.

## As built: refund by amount where prices include VAT (XORD-194, 2026-12-29, uncommitted)
`RefundEngine.quoteForAmount` takes a share of each part of the order. The rounding unit goes into VAT when tax was added on top, and into the subtotal when the order's total is already `subtotal - discount + service` (VAT inside, or none). The tax mode is read off the order's own figures. The amount handed back, the schema and the request to the platform are unchanged. Known limit: after several partial refunds, closing the last few piastres of a bill can still leave a part one unit below zero, which the database refuses; not tested. Report: `docs/harness/investigations/refund-by-amount-loses-inclusive-vat.md`.
