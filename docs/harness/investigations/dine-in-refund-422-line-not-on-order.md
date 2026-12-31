# F18 — A dine-in order settled at a table can never be refunded from the cloud till

Status: investigated · 2026-12-28 · Confidence: **confirmed** (reproduced live and in a feature test; the prediction it implies was checked) · Verified against: monorepo `456542f0` on `feat/floor-sections-timers` (uncommitted, unrelated: four `apps/xorder-cloud/apps/web` and `packages/ui` dashboard files)

Source: cashier simulation, shift 2 (`docs/testing/reports/2026-12-28-cashier-simulation.md`, finding F18). Filed as **XORD-152** in `docs/qa/XORDER_QA_FINDINGS.md`.

## 1. Symptom

- **Where:** XOrder POS – Cloud on macOS, against the local Docker stack (`xorder-doppler-*`), restaurant 2, terminal 7, shift #0002.
- **Steps:**
  1. Open Table 1. Add 2 × mango juice and ¼ kg grilled kofta, then send the round.
  2. Settle the table: 425.60 by InstaPay (MAIN-2026-000016, cloud order 33).
  3. In Orders, choose Refund, take 1 × mango juice, reason "customer complaint", back to InstaPay.
- **Expected:** the platform records the refund (`pos_refunds` row, credit note) and the order reads PARTIALLY_REFUNDED.
- **Actual on the till:** a toast says "refunded EGP 75.45", and the status bar later shows "1 محجوزة" (one held).
- **Actual on the platform:** `POST /api/pos/refunds` answered
  `422 {"code":"VALIDATION_FAILED","details":{"errors":{"lines.0":["This line is not on that order."]}}}`.
  No `pos_refunds` row was written, and order 33 still shows `refunded_minor: 0`.
- **Frequency:** every refund by line of any order whose lines reached the platform through a table round. Takeaway and delivery orders refund normally.

## 2. How it was reproduced

**Live (till log, scratchpad `till-run3.txt`).** The refund request named the line the way the till always does:

```
{"client_transaction_id":"ae9c25db-…","order_id":"1ea2d97f-798e-4ce1-b690-6db60b0afae8","kind":"refund","reason":"customer_complaint",
 "lines":[{"client_line_id":"15","quantity":1,"amount_minor":6000}],"tenders":[{"tender_type_id":7,"amount_minor":7545}]}
net ← 422 POST http://localhost:8080/api/pos/refunds (46 ms)
{"code":"VALIDATION_FAILED","message":"الطلب غير صالح.","details":{"errors":{"lines.0":["This line is not on that order."]}}}
```

Local database, read only:

```
order_items for orders 28–35 (id | order_id | client_line_id)
57|28|1   58|28|2   65|31|3   66|31|4   68|32|12  69|32|13  70|32|14      ← takeaway/delivery: keyed
59–62,67|29|<null>   63–64|30|<null>   71–72|33|<null>   73|34|<null>   74|35|<null>   ← table orders: never keyed
```

**Feature test (throwaway, deleted after the run).** It sent a round through `/api/pos/tables/{id}/ops`, settled with `/settle`, then made the till's later `POST /api/pos/orders` report carrying `client_line_id: "15"`. After that it refunded the line, first by `client_line_id` and then by `order_item_id`. Command: `cd apps/xorder-cloud/apps/api && doppler run -- php artisan test --filter ZzF18ReproTest`.

```
order_items.client_line_id after settle+report: [null]
refund by client_line_id: 422 {"code":"VALIDATION_FAILED",…"lines.0":["This line is not on that order."]}
refund by order_item_id: 201 {"data":{"id":1,…"credit_note_number":"CN-MAADI-2026-000001","kind":"refund",…
{"tool":"phpunit","result":"passed","tests":1,"passed":1,"assertions":8,"duration_ms":1508}
```

Without `doppler run` the same test stops at terminal claim with `MissingAppKeyException`. That is an environment detail, not part of the bug.

## 3. Root cause

**Two halves of one contract never meet.**

**1. The refund contract.** A refund line names its sold line by `order_item_id` or by `client_line_id` (`StoreRefundRequest.php:54`, `:78-83`). The platform then looks the line up only in those two indexes (`PosRefundService.php:259-279`). If neither matches, it answers 422 "This line is not on that order."

**2. The till's side.** The till always uses `client_line_id`, set to its own local `pos_order_lines.id` (`apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/outbox_drain.dart:510-519`, `refundLineJson`). It never holds `order_items.id` (no `order_item_id` anywhere in the till's sources). The design behind this is in `outbox_drain.dart:428-441`: the key reaches the platform on the `§006` order upload (`lineJson` → `PosOrderService.php:316` writes `client_line_id`).

**3. Table orders break that promise.**
- **No key when the platform creates the lines.** For a table, the platform creates the order and its lines when a round is sent: `WaiterCheckService::sendRound`, `WaiterCheckService.php:707-800`. The `new OrderItem([...])` at `:775-791` writes no `client_line_id`. The round ops carry no till line id anyway (live payload: `{"op":"add","product_id":36,"modifier_ids":[],"qty":2}`). The only key a sent line gets is the platform's own `'s'.$item->id` (`:1094`).
- **The till's report doesn't add one.** The till's later `§006` report of the same sale does carry `client_line_id` `"15"`/`"16"`. But `PosOrderService::create` returns any existing order as a replay before reading a line (`PosOrderService.php:56-66`; table settles are deliberately hash-less so the report is accepted as a replay, per the comment at `:59-61`). The till's keys are dropped.

So a table order's `order_items.client_line_id` is always NULL, and the till's refund can never find its line.

**Cause, symptom and contributing conditions:**
- **Cause:** table-round lines are never given the till's line key, and the replay path throws the till's keys away.
- **Symptom:** a 422 on `/api/pos/refunds`.
- **Contributing condition 1:** the till applies the refund locally before the platform accepts it (offline-first by design) and then holds it on a 422 `VALIDATION_FAILED` (`outbox_drain.dart:125-130`). The cashier is told the money went back while the platform never records it.
- **Contributing condition 2:** no test refunds a table-settled order (§7).

## 4. Evidence and alternatives ruled out

- **Prediction checked:** if the only missing piece is the key, a refund naming `order_item_id` must succeed. It did (201, credit note issued, §2).
- **Ruled out: the table move (F16).** Shift 2 also moved order 33 between tables, but orders 34 and 35 were never moved and are equally unkeyed. The reproduction test moves nothing.
- **Ruled out: a wrong amount.** The 75.45 offer (F8) is a separate defect. The 422 is raised on line lookup (`PosRefundService.php:272-279`) before any amount check.
- **Ruled out: tenant or order mismatch.** The order resolves by the till's `client_transaction_id` (the request reaches line resolution, which runs after the order is found). Same restaurant, same terminal.
- **Ruled out: PostgreSQL-only behaviour.** The bug reproduces identically on the SQLite test suite.

## 5. Impact

- **Venue models:**
  - **Restaurants:** affected in every case, since tables, rounds and open checks are their whole flow.
  - **Cafés:** affected wherever they seat customers on the floor.
  - **Food trucks and cloud kitchens:** unaffected (counter, takeaway and delivery sales go through `§006` and carry keys).
- **Which orders:** every order whose lines came from a table round.
  - Till rounds (`/api/pos/tables/{id}/ops`).
  - Waiter-handheld rounds: same `sendRound`. **UNVERIFIED** end-to-end, but it is the same code path.
  - QR diner rounds on a table. **Likely** affected; their creation path was not traced.
- **Money and records:**
  - The till tells the cashier a refund was made and the customer gets the money back, while the platform never records it.
  - Platform sales, the order's settlement status and any refund report overstate revenue.
  - **Cash refunds make it worse.** The till's drawer drops but the platform's does not: the till computes the variance it shows locally, while the platform's closed shift has no refund in it. So the platform's expected cash is wrong. (In shift 2 the refund was to InstaPay, so the drawer matched.)
- **Data already wrong (local Docker only):**
  - Orders 29, 30, 33, 34 and 35 have unkeyed lines.
  - One refund (client tx `ae9c25db-…`, 75.45 on order 33) is held on the till.
  - Production was not inspected. **UNVERIFIED** whether any production refunds are held the same way; any cloud restaurant using tables would have them.
- **Tenant and permissions:** no exposure. The lookup stays inside the order (`PosRefundService.php:253-256` locks that order's items only).

## 6. Fix options (narrowest first)

**A. Platform: carry the till's key onto table lines at replay (recommended).**
- **Change:** in the `PosOrderService::create` replay branch, when the existing order was table-settled (no payload hash) and its items have no `client_line_id`, stamp the reported lines' keys onto them. Match in order, by `menu_item_id`, quantity and options, inside a transaction. Only fill NULLs, never overwrite a key.
- **Gains:** additive, no contract change, no till release. Retrying a held refund then succeeds once the report has been replayed.
- **Trade-off:** it is a matching rule, and it must refuse to guess when lines differ (merged, voided or custom lines), leaving those for option B.

**B. Till: refund by `order_item_id` when it is known.**
- **Change:** keep the platform's sent-line key (`'s'.$id`, already on the check the till holds in `platform_parked_store.dart`) against each local line, and send `order_item_id` for table orders.
- **Gains:** exact, no matching.
- **Trade-off:** needs a till release and a local column or mapping (a `sqliteUpgrades` entry), and it does not help orders already settled before the release.

**C. Platform: accept the round key.** Let the till send its line id with the `add` op and write it in `sendRound`.
- **Trade-off:** a POS-BE-034 contract amendment on both sides, and it fixes only new rounds.

**Recommendation:** do A now; consider B or C later for exactness.

**Separately, whichever is chosen:**
- The till's held refund should not read "refunded" without saying it is unconfirmed. That is a UX change: file it as its own XORD item.
- The F8 amount (75.45 against 67.20) is a separate root cause in `refund_engine.dart:363-368`.

**Must not change:**
- The refund response shape.
- The `unique(order_id, client_line_id)` index.
- Refunds never mutating the original order (`PosRefundService.php:26`).
- The replay returning the stored order unchanged in every other field.
- Money rules.

## 7. Tests the fix needs

- **Regression, platform** (`apps/xorder-cloud/apps/api/tests/Feature/Pos/PosTableChecksTest.php`, next to `test_the_tills_later_order_report_of_a_settled_table_is_a_replay`):
  1. Send a round, settle, then report the sale with `client_line_id`s.
  2. Refund one line by `client_line_id`: expect 201, a credit note, and the order PARTIALLY_REFUNDED.
  3. Also cover: a replay that does not overwrite existing keys; a mismatched report that leaves lines unkeyed (and the refund still 422); and a waiter-handheld round.
- **Till** (if option B): an `outbox_drain` unit test that a table-order refund line carries `order_item_id`; both engines (`POS_TEST_ENGINE=sqlite`).
- **Suites to run:**
  - `doppler run -- php artisan test --filter 'PosRefunds|PosTableChecks|PosRefundByAmount|WaiterOrderAttribution'`, then the full API suite.
  - Till: `packages/shared_module` and `apps/xorder_pos_cloud` tests.

## 8. Approvals the fix needs

- A change to order and refund integrity on `POST /api/pos/orders` (the replay branch) reaches `xorder-cloud` `main`, which deploys to production: `/release-check` first, and the user pushes.
- No migration for option A. A local SQLite upgrade for option B. A coordination-ledger amendment (POS-BE-034) for option C.
- Route the finished change through `/security-audit` (money and order integrity).
- Decide what to do with refunds already held on production tills, if any: they would succeed on retry after option A only if the replay stamping runs first. That ordering needs a decision.

## 9. Open questions and what could not be verified

- Production data was not inspected: whether real tills hold refunds like this is **UNVERIFIED**.
- The QR-diner and waiter-handheld paths were confirmed by reading `sendRound` only, not run.
- Whether a held refund is retried automatically after a fix, or only by a person: `outbox_drain.dart:125-130` holds `VALIDATION_FAILED` under the record's fault. **UNVERIFIED** whether "held" ever retries.
- No `docs/features/*` folder was found that documents the POS refund ↔ table settle interaction (documentation gap; the closest is POS-BE-034 in the coordination ledger).
