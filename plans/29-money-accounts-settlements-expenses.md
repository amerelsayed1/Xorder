# 29 — Money in the cloud: "money now", card settlements, transfers, expenses

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 3) · **Mode:** both · **Related:** plan 06 (supplier payments reduce the drawer), plan 26 (shift history).

## What exists today (verified 2026-12-15)
- **Cloud:**
  - `FinancialAccount` (`app/Models/FinancialAccount.php`, XORD-015): cash/bank/wallet accounts, per branch or business, never deleted.
  - `TenderAccountDefault`: which tender pays into which account. Owner rule 2026-10-26: cash → cash account, card → bank.
  - API `routes/api.php:762–767` (index/store/update).
  - Dashboard: "Payment methods and accounts" page (Accounts column "—" in this tenant).
  - `SupplierPayment` + allocation; `PosCashMovement`; `PosShift`.
- **POS:** `domain/models/financial_account.dart`, `finance_report.dart` (`TaxReport`, `PaymentEntry`), `management_settlements_pane.dart`, expenses (`test/data/finance_expenses_test.dart`), supplier ledger UI; permission `finance.accounts`.
- **No cloud:**
  - "money now" view
  - card-settlement record with fees
  - transfer between accounts
  - way to move a closed shift's drawer cash to the safe/bank

  Tabrick can't do the last one either (its GAP-01), so it's an opening.
- **No cloud expenses module** (no model). The POS has expenses.

## Goal
1. **Dashboard "Money now" card:**
   - drawers (open shifts), safe, bank, wallets
   - card and wallet takings not yet settled
   - owed by customers (plan 28), owed to suppliers (exists), VAT payable (plan 24/31)
   - stock at cost (plan 27)
2. **Card/wallet settlement:** pick the unsettled payments of a tender and a period; enter the gross, fee and net received; the account receives the net; the fee becomes an expense; the payments are marked settled.
3. **Transfers:** between accounts, and **closed-shift drawer cash → safe/bank**, with a reference and date. **Never allows an account to go negative** (Tabrick BUG-07), unless the owner explicitly allows it per account.
4. **Expenses (cloud):** category, amount, tax, paid from (account or drawer), branch, attachment. POS expenses sync in.
5. **Bank statement matching:** in plan 31.

## Work breakdown
1. Data (additive):
   - `settlements(tender_type_id, account_id, period, gross_minor, fee_minor, net_minor, ref)`
   - `settlement_payments` link
   - `account_transfers`
   - `expenses` + `expense_categories` (seeded: rent, salaries, utilities, maintenance, cleaning, marketing, bank fees, other)
2. Balance service: account balance = opening + inflows − outflows. Drawer cash per shift from `PosShiftService::report()`.
3. Dashboard pages:
   - Money (accounts with balance, history)
   - Settlements
   - Transfers
   - Expenses
   - "Money now" dashboard card
4. POS: sync of expenses and settlements made on the till; the existing settlements pane reads the platform when online.
5. Permissions: re-use `finance.accounts`; add `finance.expenses` and `finance.transfer` (cloud role matrix; POS map).
6. Plan 31 hook: every row posts a journal entry when the ledger lands.

## Acceptance criteria
- Visa payments 65 settled with fee 1.95 → bank +63.05, fee expense 1.95, Visa unsettled 0.
- A transfer of 100 from a bank holding 63.05 → refused with "insufficient balance" (or allowed only with the per-account switch).
- Closed shift Z#1 with counted 550 → "move to safe 550" → drawer 0, safe 550. Shows in both histories.
- Money-now totals equal the sum of their sources on a fixture day.
- Tenant isolation; amounts in minor units; idempotent settlement (no double settle of a payment).

## Risks
- Overlap with plan 06 (supplier payment from the drawer). Implement 06 on the till first; this plan reads the result.
- Money rules → `/security-audit` before release.

## Open decisions
- **P29-D1:** may an account go negative (overdraft) at all? Recommended: bank yes, with a per-account switch; cash and safe never.
- **P29-D2:** expenses entered on the POS: allowed for cashiers, with `cash.pay_out.max` limiting the amount? Recommended: yes.
