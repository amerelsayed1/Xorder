# inclusive-vat-shown-as-added-on-receipt — Inclusive VAT is printed like an added tax
Status: investigated · 2026-12-29 · Confidence: confirmed · Verified against: workspace `e8df7abc` (+ uncommitted changes; the ones in `receipt_document.dart` and `cart_panel.dart` are currency-label work and do not touch this).

## 1. Symptom
Owner, 2026-12-29: VAT is set to "included in prices" for elmenzlawy (local stack), but tax still appears on the till's invoice. Expected: nothing on the bill suggests tax was added. Actual: a "VAT (14%)" row sits between the subtotal and the total.

## 2. How it was reproduced
Saved rule (read-only query, local database): `VAT, 1400 bp, mode = inclusive`. Orders rung on the shift open now, in piastres:

| Invoice | Subtotal | VAT | Total |
|---|---|---|---|
| MAIN-2026-000026 | 13500 | 1658 | 13500 |
| MAIN-2026-000027 | 38000 | 4667 | 38000 |

38000 x 14 / 114 = 4667, so the VAT is taken out of the price and the customer paid 380.00.
A throwaway test (scratchpad, not in the repo) built the Arabic slip for a 380.00 item in both modes with the current source. The VAT label is the same in both modes; only the amounts differ.

## 3. Root cause
**The receipt never learns that prices include tax.** The engine does it right (`ticket.dart:879`), but `ReceiptData` has no field for the mode (`receipt_data.dart:165-190`), and `ReceiptDocument` always prints `receiptVat(rate)`, "VAT (14%)" / «ضريبة القيمة المضافة (14%)» (`receipt_document.dart:415-436`, `app_strings.dart:4288`, `:10145`). So the slip reads 380.00 + 46.67 = 380.00.
Contributing: the saved order does not record the mode, so reprints have nothing to read either.

## 4. Evidence and alternatives ruled out
- Tax charged twice (XORD-144): ruled out by the orders above.
- Setting not reaching the till: ruled out, the till priced both orders as inclusive.
- `tax_mode_test` and `money_config_codec_test`: 26 passed, so the arithmetic and the decoding hold.

## 5. Impact
- Money, stored orders and tax amounts: correct. This is wording only.
- Every venue with inclusive prices, all four models. Customers can think they were taxed twice.
- Same unmarked row: till cart (`cart_panel.dart:486-493`), order detail (`order_detail_pane.dart:520`), dashboard order sheet (`OrdersView.vue:734-737`). The diner menu cart already says "Tax included" (`CartDrawer.vue:199`).
- `docs/features/service-charge-inclusive/FEATURE.md` BR-9 says the VAT line already carries "included". It does not.

## 6. Fix options
1. **Keep the figure, say it is included (recommended).** Move it under the total: "Total includes VAT (14%): 46.67" / «الإجمالي شامل ضريبة القيمة المضافة (14%)». Same wording idea in the cart, order detail and dashboard sheet.
2. **Hide the VAT row when prices include tax.** Cleanest slip, but the customer no longer sees the tax amount. Whether a receipt must show it is UNVERIFIED: ask the accountant.
3. Keep the row in place and only add "(included)" to its label. Smallest change; the column still looks like a sum.

Reprints need no schema change: an order is inclusive when `total = subtotal - discount + service` with VAT above zero. Must not change: totals, stored `vat_minor`, wire shapes, the ETA filing, or how exclusive slips look.

## 7. Tests the fix needs
- `receipt_document_test`: inclusive slip, Arabic and English, fresh and reprint; exclusive slip unchanged; zero VAT; two rates.
- Cart and order-detail widget tests for both modes; a Vue test for the dashboard sheet.

## 8. Approvals the fix needs
Owner's choice of option and wording. No migration, contract or money change.

## 9. Open questions and what could not be verified
- The owner's screenshot of MAIN-2026-000027 (2026-12-29) shows the row as described. The till app was not driven.
- Whether Egyptian rules require the VAT amount on the slip: UNVERIFIED.
- Lead, not investigated: a refund by amount makes VAT absorb the difference (`refund_engine.dart:285-296`), which on an inclusive order looks as if it would record no VAT. The refunded total is not affected.

## 10. Decision
Owner, 2026-12-29: option 2, hide the row. Built for the till's bill, reprint and cart; see `docs/features/tax-rules/CHANGELOG.md`.
