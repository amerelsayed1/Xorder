# service-charge-inclusive — technical plan (awaiting the owner's go)

Plan of 2026-12-27 for `FEATURE.md`. Not built. Verified against monorepo `6d1c8246` plus the uncommitted tree.

**Builds on tax-change-safety** (`../tax-change-safety/TECHNICAL.md`): money revisions and the per-shift pinning are what make a mode switch safe mid-shift. Build that first, or these stages wait for its stages 1-3 and 6-8. **Includes XORD-147** (the till ignores `taxable`), because the included-service maths depends on it.

## 1. Stages (cloud first, additive; POS after; the dashboard choice switched on last)
| # | Repo · paths | Change | Tests | Rollback |
|---|---|---|---|---|
| 1 | cloud · migration `charges.mode` string(12) not null default `exclusive`; `StoreChargeRequest.php:21-31`; `app/Models/Charge.php` | Validation: `mode` in:exclusive,inclusive; `inclusive` prohibited on `fixed` (BR-2); refuse two overlapping included charges that differ in `taxable` (BR-11); refuse `inclusive` while an active terminal's `app_version` is below the first POS build that prices it (BR-12, version constant set at release). | Feature: AC-2, AC-12, AC-13, AC-14; a charge with no mode is exclusive (AC-3). | Column stays; validation reverts. |
| 2 | cloud · `PosPricingEngine.php:152-162, 302-345` | BR-3..8: extract included charges and VAT from `base` in the order BR-4/5 sets; food takes the remainder; `total_minor = base + added-on-top charges + exclusive tax`. `charges_minor` and `tax_minor` keep their meaning. | Unit: AC-4..7 with the worked numbers; a property test that the parts always add to the total (AC-11); every existing pricing test unchanged (AC-3). | Revert the function. |
| 3 | cloud · `PosBootstrapService.php:126-130`; money revisions (tax-change-safety stage 1) | `charges[].mode` in the bundle and in each stored revision. | Bootstrap feature test (AC-8). | Remove the key. |
| 4 | cloud · `PosMoneyView.vue:487-548`; i18n en/ar | The mode select on percent charges, hidden behind a flag until stage 8; a list chip like the tax rules' (`:340`). | Vitest for the form state; a person checks Arabic/RTL and both themes (AC-1). | Hide the select. |
| 5 | POS · `domain/models/service_charge.dart`, `domain/models/ticket.dart` (`TaxConfig`, `serviceFor`, totals `:760-842`) | `isInclusive` on a charge; the totals per BR-4..8, sharing one table of cases with the platform's tests. | Ticket tests with the same numbers as stage 2 (AC-9, AC-11). | Charges read as exclusive. |
| 6 | POS · `data/postgres/money_config_codec.dart:21-41`, `providers.dart:1765` | Map **every** bundle charge onto the till's existing `ServiceCharge` list (`TaxConfig.withServiceCharges`, already used for the offline back office): percent or fixed, order types, `taxable` (XORD-147), `mode`; charges scoped to other branches are dropped at the codec. This replaces "first percent charge only", so BR-8 (included plus on-top) and several charges price the same on the till as on the platform. Unknown or absent `mode` → exclusive. | `money_config_codec_test.dart`: old payload unchanged for a single taxable percent charge; `taxable: false` respected; two charges, a fixed one, a branch-scoped one, an included one; parity table with the platform. | Revert the codec. |
| 7 | POS · `features/receipt/receipt_document.dart`, `app_strings.dart` en/ar | The "included" service line (BR-9). | Receipt document test (AC-10); a person compares one printed slip. | Revert. |
| 8 | cloud · flag | Turn the dashboard choice on once the POS build with stages 5-7 is on every till. BR-12 still refuses for any till left behind. | Feature: the flag on shows the field. | Turn the flag off. |

## 2. XORD-147 first
Fixing `taxable` changes the bill for any cloud till whose platform charge is untaxed (it stops adding VAT on service). That is the platform's figure, so sales the platform refuses today start being accepted. It is still a money change, so it is in this approval. The finding is in `docs/qa/XORDER_QA_FINDINGS.md` (open, unticked); the stage 6 codec test is what may tick it.

## 3. Verification commands
- Cloud: `cd apps/xorder-cloud/apps/api && php artisan test --filter 'PosPricing|Charge|PosOrders|Bootstrap'`, then the full suite.
- Vue: `cd apps/xorder-cloud && pnpm test && pnpm --filter @xorder/web build`.
- POS: `cd apps/xorder-pos/packages/shared_module && flutter analyze && flutter test` (and `POS_TEST_ENGINE=sqlite`); `apps/xorder_pos_cloud` tests.

## 4. Approvals needed
1. Cloud migration: `charges.mode` (additive, defaulted; no backfill needed).
2. Contract: `charges[].mode` in POS-BE-013 (additive), logged in `BACKEND_TO_POS.md`.
3. Money: the platform's totals for included charges; the till's totals; the till pricing every charge the platform sends (not only the first); XORD-147's change to VAT on untaxed service.
4. The two new refusals on saving a charge (BR-11, BR-12).
5. The release sequence: cloud, then POS to every till, then the dashboard flag.

## 5. Risks and gaps
- Stage 6 also changes the till's bill for any venue with more than one charge, a fixed charge, or a branch-scoped charge: it starts matching the platform (today it prices only the first percent charge). That is a money change in the approval.
- Category- or item-scoped VAT rules on the platform, and per-item tax groups on the till (for example a zero-rated bottle of water), together with included service: FEATURE open question 5. Proposed: take the included service out of the whole base first, then extract each line's VAT at its own rate from that line's share. Until you agree, saving an included charge is refused while such rules or groups exist.
- Receipt wording for "included" (FEATURE open question 6) is settled at stage 7.
- Offline app: out of scope.
