# 28 — Customer accounts: sell on account, statement, payments, credit limit, aging

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 2) · **Mode:** both · **Owner decision D4 (2026-12-15):** an offline till may sell on account up to the limit cached at shift start.

## What exists today (verified 2026-12-15)
- **Cloud:**
  - `Customer` (`app/Models/Customer.php:14`: name, phone, email, note), `CustomerAddress`, `CustomerDirectory`, `PosCustomerService`.
  - `/admin/customers` lists customers and order counts.
  - **No balance, account tender, statement or credit limit.**
- **POS:** `domain/models/customer.dart` (id, platformId, name, phone, email, address, note), `customer_summary.dart`, `tender_method.dart`; permission `customers.create`. **No on-account tender.**
- **Tenders:** cloud `TenderType`, `TenderAccountDefault` (which tender pays into which financial account), POS `tender_method.dart`.
- **Reference behaviour:** Tabrick doc 21 §B5.
  - The "customer account" tender appears once a customer is attached.
  - Statement with running balance; payment received in any tender; credit limit with manager override.
  - Aging 0-30/31-60/61-90/90+.
  - Its warning shows the wrong overshoot (BUG-08); avoid that.

## Goal
1. A customer can buy **on account** at the till (offline or cloud) and on the dashboard (manual order).
2. A **statement**: charges, payments, refunds, adjustments, running balance.
3. **Receive payment** against the account (cash/card/InstaPay/bank). Allocated oldest-first, or to chosen orders.
4. **Credit limit** per customer (none = unlimited, 0 = prepaid only). The till warns with the **true overshoot** (balance + this sale − limit) and needs a permission to override.
5. **Aging** report; dashboard card "customers over limit"; statement PDF to share on WhatsApp.

## Per-mode behaviour
| Mode | Sale on account | Limit check | Balance of record |
|---|---|---|---|
| Cloud till / dashboard | Online | Live balance | Platform |
| Offline till | Allowed (D4) | Balance + limit cached at shift start, minus this shift's local on-account sales | Platform after sync; the till shows "as of sync time" |

**Conflict:** two offline tills spending the same headroom. Both sales stand (money truth), the customer shows "over limit" after sync, and the dashboard flags it. Never reject a synced sale.

## Work breakdown
1. **Data (cloud, additive):**
   - `customer_ledger_entries(customer_id, branch_id, kind[charge|payment|refund|adjustment], order_id NULL, payment_id NULL, amount_minor, occurred_at, actor_id, reason_code NULL)`, append-only like `StockMovement`.
   - `customers.credit_limit_minor NULL`.
   - Balance = sum of entries, cached and recomputable.
2. **Tender:** a system tender `on_account` (kind `account`), shown only when a customer is attached. Payment status of such an order = "charged to account" (not "paid"); fixes the Tabrick confusion BUG-14.
3. **POS:**
   - new tender, cached customer balance and limit in the shift bootstrap
   - local ledger rows in the outbox
   - receive-payment screen
   - permission `customer.credit.override` with a max (pattern of `discount.max`)
4. **Contract:** `apps/xorder-cloud/docs/coordination/` (and the POS copy) entries for the ledger sync and bootstrap fields. Additive, versioned, rollout order written (platform first, then till).
5. **Dashboard:**
   - customer page: balance, statement, receive payment, set limit
   - aging page
   - "over limit" card
   - statement PDF/CSV
6. **Reports:** sales by tender show "on account" separately; cash-up never counts on-account as cash.
7. **Plan 31 hook:** postings to "customer accounts" (1210-style) when the ledger lands.

## Acceptance criteria
- Yousef buys 270 on account → statement +270, balance 270; order shows "charged to account".
- He pays 100 by card → balance 170, card takings +100, cash drawer unchanged.
- Limit 150 + a new 15 sale → warning "over limit by **35**", blocked without `customer.credit.override`.
- Offline till: limit cached 150 / balance 170 at shift start → a sale warns locally; once synced, the balance is correct and appears exactly once.
- Aging puts each charge in the right bucket by charge date; payments clear the oldest first.
- Tenant isolation on every customer and ledger endpoint.

## Risks
- Phone numbers are the customer key on the till: normalise (exists: `normalisePhone`).
- **PII:** statements contain names and phones. No logs or exports outside the tenant.
- Refund of an on-account sale must credit the account, not cash.

## Open decisions
- **D5 (open):** who may override a limit? **Recommended:** Manager and above, with a per-role max over the limit, and a reason code.
- **P28-D2:** interest or late fees? Recommended: no.
- **P28-D3:** may customers see their own statement via a link? Recommended: later.
