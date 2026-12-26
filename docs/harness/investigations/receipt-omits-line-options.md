# receipt-omits-line-options — The till's receipt prints no options (weight, add-ons, "without") under each item

Status: fixed (uncommitted) · investigated and fixed 2026-12-04 · Confidence: confirmed · Verified against: Xorder-mono `baacf5a6` (+ uncommitted changes on `feat/floor-sections-timers`; none in `packages/shared_module/lib/features/receipt/`)

## 1. Symptom

- **Where seen:** cloud till (`apps/xorder_pos_cloud`), paired to the local test client المنزلاوي (terminal "Front counter"), local Docker stack `xorder-doppler`, 2026-12-04.
- **Steps:**
  1. Dine-in, Table 1.
  2. Add Lamb kofta with **½ kg · Tahini**, Grilled sausage with **1 kg · No onion**, Kofta sandwich with **Extra cheese**.
  3. Send the round, close the table, pay cash 2,100.
- **Expected:** each slip line names what was chosen, e.g. "Lamb kofta" with "½ kg · Tahini" under it.
- **Actual:**
  - The slip (invoice `MAIN-2026-000001`) prints only the item name, quantity and line total, e.g. `Lamb kofta  1  550.00 EGP`.
  - The sale screen's ticket panel did show the options.
  - The platform stored them (ORD-10 `items[].options = ["½ kg","Tahini"]`, …).
- **Second observation (same lines):** the slip is in Arabic, but the item names print in English ("Lamb kofta", not "كفتة ضاني").
- **How often:** every sale with options, on both tills (the code is in `shared_module`).
- **Since when:** always. It is a documented gap, not a regression (see §3).

## 2. How it was reproduced

A throwaway test was placed temporarily at `apps/xorder-pos/packages/shared_module/test/features/zz_tmp_receipt_options_repro_test.dart`. It was run once, then deleted; `git status` confirms nothing is left. What it did:
1. Built a ticket through `TicketEngine.addLine`: Lamb kofta 300.00 with modifiers ½ kg (+250.00) and Tahini (+0).
2. Ran `ReceiptData.fromTicket` → `ReceiptDocument.of(strings: ArStrings())`.
3. Listed the `SlipItem` blocks.

```
$ cd apps/xorder-pos/packages/shared_module && flutter test test/features/zz_tmp_receipt_options_repro_test.dart
ticket line modifierSummary(en) = "½ kg · Tahini"
slip items (Arabic slip): [Lamb kofta | 1 | 550.00 EGP]
options anywhere on slip: false
  Expected: contains 'Tahini'
    Actual: 'Lamb kofta | 1 | 550.00 EGP'
00:00 +0 -1: Some tests failed.
```

The run proves three things:
- The options exist on the ticket line.
- The price includes them (550 = 300 + 250).
- The slip carries neither the options nor the Arabic name.

## 3. Root cause

**The receipt model has no field for a line's options, so both builders drop them before layout.**

- **Model.** `ReceiptLine` (`packages/shared_module/lib/features/receipt/receipt_data.dart:39-59`) has `name`, `quantity`, `lineTotal`, `isVoided` and `wasRepriced`. It has no modifiers and no note.
- **Builder 1, the sale just paid.** `ReceiptData.fromTicket` (`receipt_data.dart:134-142`) maps each `TicketLine` to `ReceiptLine(name: line.product.nameEn, …)`.
  - It ignores `line.modifiers` and `line.note`.
  - It hard-codes `nameEn`, although `TicketLine.displayName(locale)` (`domain/models/ticket.dart:279-281`) exists and is documented as "what this line is called on a receipt and a kitchen docket".
- **Builder 2, reprints and the preview from history.** `ReceiptData.fromOrder` (`receipt_data.dart:243-250`) maps each `OrderRecordLine` without its `modifierSummary` or `note`, although the model has both (`domain/models/order_record.dart:115-116`).
- **Layout.** `ReceiptDocument.of` (`receipt_document.dart:346-355`) emits one `SlipItem(name, quantity, price)` per line, and `SlipItem` (`:169-179`) has no slot for a sub-line. The two renderers (`receipt_raster.dart` for paper, `receipt_paper.dart` for the preview) therefore have nothing to draw.

Cause, symptom and contributing conditions:
- **Cause:** the model (`ReceiptLine`) and the layout block (`SlipItem`) carry no options, so the builders cannot pass them on.
- **Symptom:** a slip with bare item names.
- **Contributing condition:** the receipt-design work (`docs/features/receipt-design-system/FEATURE.md`) recorded this deliberately as decision **C-3**:
  - §5 row: "the receipt model has no … modifiers, add-ons, variants … or notes".
  - C-3: "not added … that is a separate approved change to `ReceiptLine` and its two builders".
  - Its `TEST_REPORT.md:38` says the same.

  So this is a known, unscheduled product gap. The code does what was decided.

## 4. Evidence and alternatives ruled out

- **The options never reached the ticket?** Ruled out. The cart panel shows them (`features/sale/widgets/cart_panel.dart:718`, `line.modifierSummary(language)`), the repro prints `"½ kg · Tahini"` from the line, and the platform order has them.
- **The renderer clips a second line?** Ruled out. The data is gone before layout: `SlipItem` holds only `name`, `quantity` and `price`.
- **Only reprints are affected?** Ruled out. Both builders drop the options: `fromTicket` (the first slip) and `fromOrder` (reprint and preview).
- **The platform lost the options?** Ruled out. Dashboard `GET /api/dashboard/orders/10` returns `options` for each item.
- **Prediction tested.** The explanation predicts that the order-history detail pane, which reads `OrderRecordLine.modifierSummary`, shows the options while a reprint of the same order does not. The pane does read them (`features/history/presentation/order_detail_pane.dart:352-355`), and `fromOrder` does not. Checked by reading, not on screen.

## 5. Impact

- **Apps:** both tills, Cloud and Offline. The code is in `shared_module`, and the same builders serve the first slip, reprints and the history preview.
- **Venue models:**
  - **Restaurants, especially grills sold by weight** (this client): ¼, ½ and 1 kg of the same dish print identically. The customer cannot check that 550 EGP was for ½ kg, and a server cannot match the slip to a plate.
  - **Cafés:** sizes, milk and syrups are lost.
  - **Food trucks and cloud kitchens:** "No onion" or an allergy-related "without" never appears on paper. This matters most where the receipt travels with a delivery bag.
- **Money and order integrity:** no wrong figure. Line totals, taxes and totals are right; the slip under-describes what was sold. Supplying modifier names would also make printed and stored sales consistent for e-invoicing (see §9).
- **Data already written:** none wrong.
  - The platform order and the local `OrderRecordLine` both keep the options, so a fixed builder can reprint old sales with their options.
  - Caveat: the offline repository stores `summary` in English only (`data/postgres/postgres_orders_repository.dart:601`, `modifierSummary('en')`). An Arabic reprint of an old sale would therefore show English option names unless the fix re-derives them.
- **Tenancy and permissions:** none.
- **Why no test caught it:** the receipt suites (`receipt_document_test`, `receipt_amounts_test`, `receipt_raster_test`, `receipt_print_test`) build lines without modifiers. The gap was a recorded decision (C-3), so no test asserted the opposite.

## 6. Fix options (narrowest first)

1. **Add one optional sub-line to the model and the item block.**
   - **Model:** add `String? detail` (options, then the note) to `ReceiptLine` and to `SlipItem`.
   - **Builders:**
     - `fromTicket` fills it from `line.modifierSummary(locale)` and `line.note`.
     - `fromOrder` fills it from `modifierSummary` and `note`.
   - **Renderers:** both draw it under the name in a smaller or regular style, wrapping and never touching the quantity or price columns.
   - **Trade-offs:** touches the model, both builders and both renderers, plus `SlipMetrics` if a smaller size is wanted. No money logic changes. The slip gets longer.
   - Choosing the locale needs one decision: the slip's language, which `ReceiptDocument.of` already knows through `strings`, versus the stored English summary for old orders.
2. **Same as 1, and also print the item name in the slip's language** (`displayName(locale)` instead of `product.nameEn`).
   - Fixes the second observation in the same change.
   - Needs an owner decision: some restaurants may want English or bilingual item names on purpose (§9).
3. **Fold the options into `name`** (e.g. `Lamb kofta (½ kg · Tahini)`), with no new field.
   - The smallest diff.
   - But it mixes two weights of information in one string, makes long names wrap worse, and blocks styling the options differently. Not recommended.

**Must not change:**
- Line totals, tax lines and totals: the slip only formats what `TicketEngine` produced (rule in `receipt_document.dart:357-362`).
- The `/pos` order contract and the platform payloads.
- The parked-ticket codec.
- The currency-on-every-amount rule (BR-10) and the "names never truncated" rule (BR-3 of receipt-design-system).

## 7. Tests the fix needs

- **Regression tests,** in `packages/shared_module/test/features/receipt_document_test.dart`:
  - A ticket line with a variant and two add-ons prints its options in the line's block, in English and in Arabic.
  - A line with a note prints the note.
  - A line without options prints no empty sub-line.
  - `fromOrder` carries `modifierSummary` and `note` on a reprint.
- **Raster and paper tests** (`receipt_raster_test.dart`, the `receipt_paper` widget test): the sub-line wraps without overlapping the quantity or price columns at 58 mm and 80 mm (AC-2 and AC-11 style).
- **Suites to run:**
  - In `apps/xorder-pos/packages/shared_module`: `flutter analyze && flutter test test/features/receipt_*`.
  - The cloud till: `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter test`.
  - Before merge: `scripts/check.sh`.

## 8. Approvals the fix needs

- **The decision itself:** decision C-3 said this needs "a separate approved change", so the owner approves showing options. Also decide whether item names follow the slip's language (option 2).
- **Not needed:**
  - No migration. The stored data already has what is needed.
  - No payment or order-state change.
  - No API contract change.
  - Nothing reaches `xorder-cloud` `main`. POS only; ships with the next till build.

## 9. Open questions and what could not be verified

- **Item-name language.** The slip uses `product.nameEn` even on an Arabic slip. Nothing in `docs/features/receipt-*` records this as intended. Owner decision: Arabic, English, or both?
- **Option names on old reprints.** On the **cloud** till, does `fromOrder`'s `modifierSummary` come from a local SQLite row (written in English, as offline does) or from the platform's `options` array? Not traced. It decides whether reprints can print Arabic option names.
- **E-invoicing.** Whether the ETA e-invoice payload needs option names was not checked (`domain/eta_*`).
- **Hardware.** A real 58 mm or 80 mm thermal print was not tested. The preview and the block model were.
- **Kitchen docket.** No kitchen docket printer exists yet (only comments mention one), so it is not affected today. When one is built, it needs the options even more than the customer slip does.

## 10. Resolution (2026-12-04)
The owner chose fix option 2, plus one more requirement: the slip prints in the restaurant's preferred language, not the cashier's screen language.
- **Built:** see `docs/features/receipt-design-system/CHANGELOG.md` (2026-12-04). It includes till migration 68, `pos_businesses.default_language`.
- **Tests:** `docs/features/receipt-design-system/TEST_REPORT.md`.
- **§9, item-name language:** resolved. The slip follows the business's language.
- **§9, cloud reprints:** still open whether a cloud till's `fromOrder` lines come from local storage or the platform. Either way they carry the stored English option names.
- **Review follow-ups (2026-12-04):** see `docs/features/receipt-design-system/TEST_REPORT.md`, "After review". Open:
  - The platform does not bump the config version on a language change (cloud).
  - Arabic reprints need an additive snapshot of the Arabic name and summary (schema; needs approval).
  - Combo components are not printed.
