# 32 — Online payments: Paymob (cards and wallets), pay-at-table, payment links, InstaPay confirmation

**Written:** 2026-12-15 · **Parent:** plan 23 (competitive win) · **Mode:** platform + diner menu + dashboard; the till records platform payments · **Why now:** Tabrick's Stripe/Paymob integration **is not configured on its production server** (doc 21 BUG-15: "PAYMENTS_ENCRYPTION_KEY missing"). Only manual InstaPay + WhatsApp screenshot works there. Working online payment is an outright advantage, and matches the earlier Xorder direction "Arabic-first with local payment rails".

## What exists today (verified 2026-12-15)
- **Cloud:** `TenderType`, `OrderPayment`, `FinancialAccount`, `TenderAccountDefault`. Payment methods page shows Cash, Card, InstaPay (manual tenders); `/admin/pos/money` redirects to the taxes page.
- **No payment-gateway code** in `app/` or `config/` (no Paymob, Stripe or Fawry references).
- **Diner menu:** no payment step (ORD-20: "the restaurant will contact you on WhatsApp").

## Goal
1. The restaurant connects **its own Paymob account** (cards, mobile wallets, and later Valu/installments if wanted). Money goes straight to the restaurant. The keys are encrypted at rest; the app refuses to start without the encryption key (don't repeat Tabrick's leak of the variable name to customers).
2. **Pay now** for pickup/delivery QR orders (optional per restaurant), using the plan 24 total.
3. **Pay at table:** the guest scans the table QR, sees the open check (cloud tables, plan 22), and pays all or part, with an optional tip.
4. **Payment link** from any order (dashboard or till) over WhatsApp/SMS.
5. **InstaPay:** show the restaurant's IPA/link. The guest uploads the transfer screenshot in the menu, not on WhatsApp; staff confirm with one tap, which records an InstaPay tender.
6. Every online payment becomes an `OrderPayment` on a clearing account, settled by plan 29 and posted by plan 31.

## Work breakdown
1. Integration settings per tenant: encrypted credentials (Laravel encrypted casts plus a dedicated key; startup check), connection test, webhooks per tenant (HMAC verified).
2. Payment intents: an `online_payments` table (order, amount, provider, status, provider ref, idempotency key). The webhook is the source of truth; client redirects are ignored for status.
3. Diner flows: checkout "pay now / pay at pickup"; pay-at-table (needs the plan 22 shared checks); split by amount.
4. Dashboard and till: payment status on the order; refunds through the provider API (full/partial), audited, with reason codes.
5. InstaPay upload: an image on the order, a staff confirm/reject action, a notification.
6. Reconciliation: provider payouts → settlement (plan 29), fees from the provider report.
7. Legal/ops: refund policy text, receipt with transaction ref; PCI scope stays with Paymob (hosted page or iframe only).

## Acceptance criteria
- A test-mode card payment on a pickup order → webhook → order "paid online", clearing account +amount; a duplicate webhook is ignored.
- A failed or abandoned payment leaves the order unpaid; a restaurant setting decides whether such orders are sent to the kitchen.
- Pay-at-table partial payment reduces the open check on the till (plan 22) exactly once.
- A refund from the dashboard calls the provider, records the refund, reverses stock per plan 27 if chosen, and posts per plan 31.
- Credentials are never shown again after saving; there are no secrets in logs.

## Risks
- Provider sandbox access and merchant onboarding time (an owner task).
- Webhook reachability for offline-only restaurants: online payments need the platform, so they're unavailable in offline-only mode. Say so in settings.
- Fraud and chargebacks: rely on the provider; log everything.

## Open decisions
- **P32-D1:** first provider: Paymob only, or also Fawry/Kashier? Recommended: Paymob first (cards + wallets, Egypt + Gulf).
- **P32-D2:** do unpaid "pay now" orders go to the kitchen? Recommended: no, until paid or the guest switches to pay-at-counter.
- **P32-D3:** does Xorder take a fee per online payment? A business decision; not needed for v1.
