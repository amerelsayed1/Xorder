# refund-by-amount-loses-inclusive-vat — A refund by amount records no VAT, and sometimes fails, when prices include tax

Status: 3.1 and 3.2 fixed 2026-12-29, uncommitted (XORD-194); 3.3 open, proposal in section 10 (XORD-195) · 2026-12-29 · Confidence: confirmed (sections 3.1 and 3.2), read only (3.3) · Verified against: xorder-pos `e8df7abc` + uncommitted changes (including XORD-154 in `refund_engine.dart`)

Paths below are under `apps/xorder-pos/packages/shared_module/` unless they say otherwise.

## 1. Symptom
Found by reading, not reported by a cashier. On a till whose prices include VAT, refund part of a bill with "amount" (not by dish).
- Expected: 100.00 back from a 380.00 bill (VAT 46.67) records 12.28 of VAT. Actual: 0.00.
- Expected: any amount up to what is left can be refunded. Actual: with a service charge, some amounts are refused with the general "could not be issued" message, every time they are tried.

The customer is never handed a wrong amount. Refunds by dish, and refunds of everything left, are not affected by this.

## 2. How it was reproduced
Throwaway tests in the session scratchpad; nothing left in the repository.

`flutter test --reporter expanded <scratch>/refund_amount_vat_test.dart` (the real `RefundEngine`, every amount from 0.01 up to the bill):
```
incl 380.00 | refund 100.00: subtotal 10000 service 0 VAT 0 (share would be 1228) | amounts 37999, VAT within 1 of zero 37999, negative 0
incl 380.00 + 12% service | refund 100.00: subtotal 8929 service 1071 VAT 0 (share would be 1228) | amounts 42559, VAT within 1 of zero 42559, negative 1520, first 14
excl 175.00 + service | refund 100.00: subtotal 7974 service 797 VAT 1229 (share would be 1228) | amounts 21944, VAT within 1 of zero 12, negative 0
```
`POS_TEST_ENGINE=sqlite flutter test --plain-name PROBE <scratch>/db_probe_test.dart` (the real `PostgresRefundsRepository`, bill 200.00 = 178.57 + 21.43 service, VAT 24.56 inside):
```
amount 5000 quote VAT 0 -> Instance of 'RefundResult'
amount 10000 quote VAT -1 -> THROWS ... CHECK constraint failed: pos_refunds_parts_sane
stored: [[5000, 0]]
```

## 3. Root cause
### 3.1 VAT becomes zero
`RefundEngine.quoteForAmount` (`lib/domain/services/refund_engine.dart:286-296`) takes a correct share of each part, then corrects rounding with `drift = gross - (subtotal - discount + service + vat)` and puts the drift into VAT. That sum is right only when VAT is added on top. When VAT is inside the subtotal it is counted twice, so the "drift" is the whole VAT share, and it is subtracted.

XORD-154 fixed the same wrong assumption in `_finish` (refund by dish). `quoteForAmount` was not changed.

### 3.2 VAT becomes -0.01 and the refund is refused
With VAT cancelled out, what remains is the rounding of the other parts: -1, 0 or +1. The table requires `vat_minor >= 0` (`pos_refunds_parts_sane`: `lib/data/sqlite/sqlite_schema.dart:864`, `lib/data/postgres/migrations.dart:1173`), so -1 is refused and the transaction rolls back. The sheet shows `refundCouldNotBeIssued`, and retrying the same amount cannot succeed. By calculation, 1,520 of 42,559 amounts on the 425.60 bill, and 5,624 of 38,303 with a 10% discount as well.

The same refusal is possible on a bill with **no VAT** that has both a discount and service (2,625 of 17,324 amounts, by calculation), because the drift is always put into VAT.

### 3.3 Related, by reading only: the e-receipt lists the whole bill
`lib/data/eta/eta_filer.dart` `_fileRefund` treats a refund with no lines as a full refund and files every line of the sale. A partial refund by amount has no lines either, so its credit note would list all the dishes with a smaller total. This applies in either tax mode. Not run; whether the authority would reject it is UNVERIFIED.

## 4. Evidence and alternatives ruled out
- Tax added on top: the VAT share is right, so the tax mode is the condition.
- Refund by dish: `_finish` stores the plain VAT share.
- Refund of everything left: `_remainder` gives back all VAT not yet given back. So a bill refunded in parts and then **closed** ends with the right total VAT; the loss is permanent only when part of the bill is kept.

## 5. Impact
- **Taxes report (till, Finance):** `lib/data/postgres/postgres_reports_repository.dart:695-699` reads the refund's `vat_minor` and skips zeros. Refunded VAT is understated, so VAT owed looks too high.
- **E-receipt (ETA):** `eta_filer.dart` files the stored VAT, so it would report no tax returned. Filing is **off** in normal builds (`etaFilingEnabled`, `lib/domain/services/eta_filing.dart:34`, on only with `--dart-define=XORDER_ETA_FILING=true`), and there is no signer or submission client, so nothing reaches the authority today.
- **Counter:** a blocked refund with no useful explanation. Dine-in with service is the exposed case; takeaway without service or discount showed no blocked amounts.
- **Cloud:** the till sends only the amount (XORD-109), and `PosRefundService` stores no VAT, so platform totals are not affected.
- **Till totals and drawer:** the refund's total is right. Existing refund rows were not inspected.
- Both tills share this code. No permission or tenant exposure.

## 6. Fix options
1. **Recommended, one method.** In `quoteForAmount`, when the order's total equals `subtotal - discount + service` (VAT inside, or no VAT), leave VAT out of the sum and put the rounding unit into the subtotal. Otherwise keep today's rule. Tried on every amount of seven bill shapes in a scratch script: never negative, always adds up, and VAT within half a piastre of the exact share on the inclusive bills.
2. Option 1 plus the credit-note lines (3.3). Needs a decision on what a partial credit note by amount should list; ask the accountant.
3. Correcting refunds already stored: separate, needs approval, and must consider anything already filed.

Must not change: the amount handed back, results where tax is added on top, the refund-by-dish path, the schema, the cloud contract.

## 7. Tests the fix needs
In `test/domain/refund_engine_test.dart`, group "prices that include VAT": 100.00 of 380.00 records 12.28; every amount of a dine-in bill with service has no negative part and adds up; an amount refund followed by the closing refund returns exactly the sale's VAT; a no-VAT bill with discount and service. One database test that such an amount is saved, and one Taxes report test.

Why it was missed: the "an amount refund" group uses only a bill with tax added on top.

Then run `scripts/check.sh`.

## 8. Approvals the fix needs
A money-calculation change on both tills, so the owner's go. No migration, no contract change, nothing for the cloud; any rollout order.

## 9. Not verified
Not tried on a running till. The failure was reproduced on SQLite only; the fixed refund is tested on SQLite and PostgreSQL. No Taxes report test was added. Section 3.3 was not run. Existing refund records were not inspected.

## 10. E-receipt for a partial refund: proposal (XORD-195, not built)
Checked 2026-12-29 against the authority's own pages: [return receipt v1.2](https://sdk.invoicing.eta.gov.eg/documents/return-receipt-v1-2/), [calculations](https://sdk.invoicing.eta.gov.eg/main-calculations/), [issuance FAQ](https://sdk.invoicing.eta.gov.eg/receiptissuancefaq/). Our side is by reading; no document was built or sent.

**What is wrong in the document today**
1. A refund by amount lists every dish of the sale (3.3). The published rules need `totalSales` = sum of the items, so it would not add up.
2. A refund names its sale in `referenceOldUUID`. The published field is `referenceUUID`, mandatory on a return; `referenceOldUUID` is for re-sending a corrected receipt. Affects **every** refund. `docs/pos/production-readiness.md` item 4 has the same mistake.
3. Where prices include VAT, `netSale` and `netAmount` are sent with the VAT inside. The published formulas compute tax on top of `netSale`. Affects **sales too**.
4. The service charge is in `totalAmount` but in no item, while `totalAmount` must equal the sum of the items. Affects **sales too**. The code to use for service is UNVERIFIED (tax types table not read).

**Proposed content of a refund by amount**
- One line per VAT rate on the sale: "Partial refund of invoice <number>", quantity 1. No dish is named, because nobody chose one.
- The line's net value is the amount less its VAT; the VAT is the one stored with the refund.
- Example, 100.00 of the 380.00 bill: net 87.72, VAT 14% 12.28, total 100.00, linked to the sale by `referenceUUID`.
- A refund by dish keeps listing its dishes. A refund of everything left after earlier refunds should also list only the amount left, not the whole bill.

Alternative: every dish in proportion (0.26316 of each; up to 5 decimals are allowed). It mirrors the sale, but states that dishes came back which did not.

**Not found in the pages, so to confirm with the accountant or the authority:** whether a return may contain a line that is not on the sale, and whether several returns per sale are allowed.

**Suggested timing:** fix points 1 to 4 together before e-receipts are switched on. None affects a till today.
