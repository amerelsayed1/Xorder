# 24 — QR orders priced like the till, for every order type

**Written:** 2026-12-15 · **Parent:** plan 23 (Phase 0.1) · **QA:** extends XORD-083 · **Mode:** cloud platform + diner menu; the POS only reads.

## What exists today (verified 2026-12-15)
- `apps/api/app/Services/DinerOrderPricing.php:34`: "Tax, service and discounts are not applied: a diner order carried none". It prices lines and combos only (`price()` :48, `priceItem()` :87, `priceCombo()` :135).
- `apps/api/app/Http/Controllers/Public/PublicOrderController.php`:
  - `store()` :39 stores `total` from `DinerOrderPricing` (:90–98), so there's no tax or service on the order.
  - `quote()`, documented at :239–244, prices subtotal / service / tax **only for a live table session**. "A counter, pickup or delivery order carries no tax or service on the platform."
  - Route: `routes/api.php:988` (`public/restaurants/{slug}/orders/quote`, throttle `diner-quote`).
- `apps/api/app/Services/PosPricingEngine.php` and `WaiterCheckService::quoteRound` already price service and tax the till's way.
- Tax rules: `TaxRule` model; settings page `/admin/settings/taxes` holds VAT 14% "added on top" for dine-in, takeaway, delivery and drive-thru, plus service 12% (taxable, dine-in only).
- **Observed:** ORD-20, a pickup order, shown to the guest and stored at **605.00**, with no tax line and no invoice number in the details dialog.

## Goal
Every diner order (dine-in round, counter, pickup, delivery) shows the guest, before sending, the same **subtotal → service → tax → delivery fee → total** the till will bill. The order stores those amounts, so dashboard, reports and the till agree.

## Behaviour
| Order type | Service | Tax | Stored on order |
|---|---|---|---|
| Dine-in (table session) | per rules (12% today) | per rules | already quoted (XORD-083); also store the breakdown |
| Pickup / counter | per rules (none today) | per rules | new |
| Delivery | per rules + delivery fee (if configured) | per rules (fee taxable per rule) | new |

- **Inclusive rule:** the menu prices already contain tax; the cart shows "includes VAT x".
- **Exclusive rule:** the cart adds a VAT line.
- **The server stays authoritative.** Client totals are discarded, as XORD-047 already does for lines.

## Work breakdown
1. Extract a `DinerQuoteService` that prices any cart for an order type, using `PosPricingEngine` and `TaxRule` (no new pricing logic). Return lines, service, tax by rate, fee, total, in minor units.
2. Make `quote()` accept `order_type` with no table session, and keep the table-session path unchanged.
3. `store()`:
   - persist `subtotal_minor`, `service_minor`, `tax_minor`, `total_minor` and the tax breakdown. **Additive migration**: nullable columns, old orders stay null and are read as "not quoted".
   - Keep the `total` column for compatibility.
4. Diner cart (menu SPA): call `quote` on cart change (debounced) and show the breakdown, with "Prices include/exclude VAT".
5. Dashboard order details and list: show the breakdown when present.
6. POS import of online orders (POS-BE-033 when built): use the stored breakdown. Contract note in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` (compare with the POS copy), marked PROPOSED, additive.
7. Docs: `docs/features/<diner-pricing>/`, the QA file entry (XORD-083 → partially fixed; new row for pickup/delivery).

## Acceptance criteria
- With "VAT 14% on top", a pickup of 605 shows VAT 84.70 and total 689.70, and stores the same.
- An inclusive rule shows "includes VAT" and the total is unchanged.
- Delivery with fee F: the fee is taxed only if its rule says so.
- The till's bill for the same cart equals the stored total, to the piastre. Test this across every order type × inclusive/exclusive × service on/off.
- Tampered client totals are ignored (existing XORD-047 test pattern).

## Tests
- `DinerTableQuoteTest` pattern, extended: `DinerQuoteAllTypesTest` with tax rules, inclusive/exclusive, combos, weight options, zero-rated item (ties to plan 05).
- Feature test that a stored order's breakdown is returned in the dashboard order API.

## Risks
- **API shape change:** additive fields only; old menus ignore them.
- **Rounding:** round per rate the way the POS does. Compare against `PosPricingEngine` output in tests.
- **SQLite vs PostgreSQL:** the migration is additive and nullable. Review locks by reading.

## Open decisions
- **P24-D1:** show prices to guests tax-inclusive even when the rule is "on top"? Recommended: show the breakdown; don't change menu prices.
- **P24-D2:** delivery fee: a flat fee per branch, per zone, or none for now? Needed only for delivery.
