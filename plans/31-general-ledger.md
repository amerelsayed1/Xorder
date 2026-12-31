# 31 — Full double-entry ledger: chart of accounts, automatic postings, statements, VAT, period close

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 5) · **Owner decision D6 (2026-12-15): full ledger, matching Tabrick.** · **Mode:** platform (postings from synced events); the offline till keeps its local P&L · **Hard dependency:** plan 11 (sync contract and data authority), plans 24, 27, 28, 29.

## What exists today (verified 2026-12-15)
- **Cloud:** `FinancialAccount` (money accounts, not a chart of accounts), `SupplierLedgerService`, `SupplierAccountService` (payables), `StockLedger` (stock value), `ReportService`. **No journal, no chart of accounts, no trial balance or balance sheet, no period close.**
- **POS:** `profit_and_loss.dart`, `profit_report.dart`, `finance_report.dart` (tax collected by rate, refunds), supplier ledger UI, expenses, settlements; ETA filing/signing services (`eta_filing.dart`, `eta_signer.dart`).
- **Tabrick reference** (doc 21 §8, §C5): 48 system and editable accounts, an automatic entry per event, a balanced trial balance, P&L, balance sheet, VAT return, cash flow, aging, KPIs, budgets, opening balances, period lock, year close. **All verified against hand calculations.**

## Goal
A ledger an Egyptian accountant accepts, with no manual bookkeeping for normal operations.
1. **Chart of accounts:** a seeded template (4-digit, Arabic/English) with system accounts the posting engine uses, and editable expense/income accounts. Template list in §Appendix.
2. **Posting engine:** one balanced journal entry per source event, idempotent on (source type, source id, version). Append-only; corrections are reversing entries.
3. **Statements:** trial balance, P&L (by branch, period, comparison), balance sheet, cash flow (direct), VAT return (output − input, by rate, period), AR/AP aging, journal browser with drill-down to the source document.
4. **Manual journal entries** (permission `finance.journal`), **opening balances** (with an equity balancing account), **period lock date**, **fiscal year close** into retained earnings (reopen only the last closed year).
5. **Bank reconciliation** (statement balance, tick entries, difference to zero).
6. **Exports:** CSV/Excel of the journal and statements for the accountant.

## Posting map (first version)
| Event (source) | Debit | Credit |
|---|---|---|
| Sale created (order) | Unpaid orders (AR-orders) + Discounts given | Sales + Service income + Delivery income + VAT payable + Tips payable |
| Payment (tender) | Drawer cash / card clearing / wallet clearing / customer account | Unpaid orders |
| Refund | Refunds/returns + VAT payable (reverse) | Tender account |
| Cancel before payment | Reverse of the sale entry | |
| Stock issue (plan 27) | Cost of goods | Stock |
| Stock count / waste | Count differences / Waste | Stock (or reverse) |
| Receive goods (PO) | Stock (+ input VAT if invoiced) | Goods received not invoiced (GRNI) |
| Supplier invoice | GRNI (+ input VAT) | Supplier accounts (AP) |
| Supplier payment | AP | Cash/bank |
| Settlement (plan 29) | Bank + Bank fees | Card clearing |
| Transfer | Destination | Source |
| Expense | Expense account (+ input VAT) | Paid-from account |
| Shift close over/short | Cash over/short | Drawer cash (or reverse) |
| Customer on-account payment (plan 28) | Tender account | Customer accounts (AR) |

## Work breakdown (in order, each shippable)
1. **Foundation:** `accounts`, `journal_entries`, `journal_lines` (append-only, integer minor units, branch dimension); the seeded template; a posting service with idempotency keys; replay/rebuild command.
2. **Sales side:** sale, payment, refund, cancel, tips, discounts, delivery and service fees, drawer over/short. → **P&L (revenue) + VAT output.**
3. **Cost side:** stock issue/receipt/count/waste (needs plan 27); supplier invoices and payments (exists); expenses and settlements (plan 29). → **Full P&L + VAT return.**
4. **Statements:** trial balance, balance sheet, cash flow, aging (AR from plan 28, AP exists), journal browser with drill-down.
5. **Control:** opening balances, manual journals, period lock, year close, bank reconciliation, exports.
6. **POS alignment:** the till's local P&L keeps working offline. The dashboard says "books are up to date to the last synced event" per till.

## Acceptance criteria
- **Golden-day test:** replay the exact Tabrick runtime day (doc 21 A + B) in Xorder fixtures. Every entry balances; trial balance totals equal; P&L, VAT and balance-sheet figures match hand calculations to the piastre.
- Re-sending the same event creates no second entry; editing a source creates a reversal plus a new entry, never an update.
- A locked period refuses back-dated postings and routes them to the first open day (shown to the user).
- Year close moves P&L to retained earnings; reopen works only for the last closed year.
- An offline till's events posted late land in the correct period (or the first open day if locked, flagged).
- Tenant isolation; money in minor units; `/security-audit` passed.

## Risks
- **Largest item in the roadmap.** It depends on complete, idempotent sync (plan 11). Starting before 11 means books that silently miss till events.
- PostgreSQL migrations: additive, with indexes on (tenant, account, date) and (source type, source id). Tests run on SQLite: review locks by reading.
- Accounting correctness: have an Egyptian accountant review the template and posting map before step 2 ships.
- **ETA (plan 04):** e-invoice totals and VAT return must agree. Use the same rounding (per rate) everywhere.

## Open decisions
- **P31-D1:** template accounts in Arabic first with English names? Recommended: both, Arabic default.
- **P31-D2:** cash basis or accrual? Recommended: accrual (Tabrick-equivalent; supports GRNI and AR).
- **P31-D3:** budgets and KPIs: in this plan or plan 33? Recommended: plan 33, after the statements are trusted.

## Appendix: starter chart of accounts (to review with an accountant)
| Range | Accounts |
|---|---|
| 1xxx Assets | 1100 drawer cash, 1110 safe, 1120 bank, 1130–1190 card/wallet clearing per tender, 1200 unpaid orders, 1210 customer accounts, 1220 cash with drivers, 1300 stock, 1310 goods in transit, 1400 input VAT |
| 2xxx Liabilities | 2100 supplier accounts, 2110 goods received not invoiced, 2200 VAT payable, 2300 tips payable |
| 3xxx Equity | 3100 owner capital, 3200 opening balances, 3300 retained earnings |
| 4xxx Income | 4100 sales, 4110 discounts given, 4120 returns/refunds, 4200 service charge, 4300 delivery fees, 4900 other income |
| 5xxx Cost of sales | 5100 food and beverage cost, 5200 waste, 5300 count differences |
| 6xxx Expenses | 6100 rent, 6200 salaries, 6300 utilities, 6400 maintenance, 6450 cleaning, 6500 marketing, 6600 bank/payment fees, 6700 cash over/short, 6800 bad debts, 6900 other |
