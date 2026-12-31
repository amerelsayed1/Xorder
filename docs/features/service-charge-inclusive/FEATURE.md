# Service charge included in prices — service-charge-inclusive

Status: proposed · 2026-12-27 · Source: the owner, on Settings › Taxes & Fees: "Taxes should have inclusive option in all times", then "Same for service also it should have option", then "Write it up" · Verified against: monorepo `6d1c8246` plus the uncommitted tree of 2026-12-27 (xorder-cloud and xorder-pos are one repository)

**The request, restated:** a tax rule can already be "included in prices" or "added on top". The owner wants the same choice on a **service charge**, available whenever they edit the charge, so a venue whose menu prices already contain service can say so, and the bill and receipt then show the service inside the price instead of adding it again.

## 1. Summary
A percent service charge gets a second setting next to its rate: **added on top** (today's only behavior, stays the default) or **included in prices**. When it is included, the customer pays the menu price (less any discount), and the platform and the till take the service amount, and any VAT, out of that price for the receipt and the books. The platform still owns the totals. The till prices the same way so it can keep selling offline.

## 2. Why
- Venues that print one all-in price on the menu (common for cafés and many Egyptian restaurants that advertise "prices include service and tax") cannot set Xorder up that way today. They either leave service off, and their reports and e-receipts show no service income, or they add it on top, and customers are charged 12% more than the menu says.
- Who is hurt: the owner (wrong revenue split, wrong filing), the cashier (a customer disputing a bill above the menu price) and the customer.
- Venue models: mostly **restaurants and cafés**. Food trucks and cloud kitchens rarely charge service, but nothing here breaks them: the default stays "added on top" and a venue without a service charge sees no change.

## 3. Goal and success
- An owner can mark a percent service charge "included in prices" on the dashboard, and from then on the bill total for an order equals the menu prices less discount. The receipt shows the service and VAT that are inside it, and the platform and the till agree on every figure to the piastre.
- Success: on a test order of 100.00 with 12% taxable service and 14% VAT, both included, the platform and the till both record total 100.00 = food 78.32 + service 9.40 + VAT 12.28, and the platform accepts the till's sale with no `totals_mismatch`.

## 4. Users, roles and permissions
- Who may change it: whoever may edit service charges today. That is the Taxes & Fees screen in the restaurant dashboard, behind the same `role:` + `feature:` + `can:` + `subscription.writable` stack as the existing charge routes (`Dashboard\ChargeController`, 4 routes). No new permission. The exact `TenantCapability` on those routes was not re-read for this description: **UNVERIFIED**, carried over unchanged.
- Who sees it: the cashier, on the till's bill and receipt, and the customer, on the printed slip. Nobody at the till can change it.

## 5. Today
| What | Where | State |
|---|---|---|
| Charge schema | `apps/xorder-cloud/apps/api/database/migrations/2026_09_02_000400_create_pos_money_config_tables.php:35-46` | `kind` percent or fixed, `rate_bp`, `amount_minor`, `taxable` (default **false**), `applies_to`, `sort_order`. **No mode column.** |
| Dashboard validation | `apps/api/app/Http/Requests/Dashboard/StoreChargeRequest.php:21-31` | No `mode`. Update uses the same rules. |
| Dashboard form | `apps/web/src/pages/dashboard/PosMoneyView.vue:487-548` | Name, kind, rate or amount, taxable, scope, order. No mode. (Tax rules do have one: `:418-423`.) |
| Platform pricing | `apps/api/app/Services/PosPricingEngine.php:152-162, 302-345` | Every charge is **added**: `total = base + charges + exclusive tax`. An inclusive tax rule is taken out of `base + taxable charges`, so service is computed on a price that still holds the VAT. |
| Bundle to the till | `apps/api/app/Services/PosBootstrapService.php:126-130` | `charges[]`: id, name, kind, rate_bp, amount_minor, taxable, applies_to. **No mode.** Contract POS-BE-013 is **READY** (`apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:207`). |
| Cloud till reading it | `apps/xorder-pos/packages/shared_module/lib/data/postgres/money_config_codec.dart:21-41` | Keeps only the **first percent charge** as one `serviceBp`, and only "dine-in only" or "everywhere" as its scope. **Ignores `taxable`.** |
| Till arithmetic | `packages/shared_module/lib/domain/models/ticket.dart:515-546` (`serviceFor`), `:760-842` (totals) | Service = rate × net, always added. With inclusive VAT, VAT is extracted from net + service and the total is `net + service`. With no charge rows (the cloud till's case), the one `serviceBp` is treated as **taxable**. |
| Till charge model | `packages/shared_module/lib/domain/models/service_charge.dart:18-80` | Rate or fixed, order types, taxable, automatic, optional. **No mode.** |
| Offline back office | `apps/xorder-pos/apps/xorder_pos_offline/lib/features/admin/presentation/service_charge_dialog.dart`, table `pos_service_charges` (`migrations.dart:2267`) | Its own charges, no mode. |

**Found while reading, separate from this feature (XORD-147, in the QA tracker):** a platform charge saved with `taxable` off (the default) is not taxed by the platform, but the cloud till taxes it, because the codec drops `taxable` and the single-rate path treats service as taxable. Such a till would add VAT on service that the platform does not, and every sale would be refused as over its total. Read from source only; **not reproduced**.

## 6. Scope
**In:**
- A mode on **percent** service charges: `exclusive` (added on top, the default) or `inclusive` (included in prices).
- The dashboard form and list (a chip like the tax rules have).
- Platform validation and pricing.
- The bundle field.
- The cloud till's codec, ticket arithmetic and receipt line.

**Out:**
- Fixed-amount charges. A flat fee per order cannot be inside item prices, so they stay added on top.
- The **offline** till's own back office and `pos_service_charges` table. That is a follow-up, if offline venues want it.
- Charges the cashier adds by hand (`isAutomatic` false; no screen offers them yet).
- Tips.
- Changing how many charges the cloud till honours. It still reads one percent charge; see section 11.
- How and when a mode switch reaches tills mid-shift. That follows the rule tax-change-safety settles (section 13).

## 7. Behavior and business rules
- **BR-1** A percent charge has a mode, `exclusive` or `inclusive`. Absent or unknown means `exclusive`, so every existing charge, and every older till or platform, changes nobody's bill.
- **BR-2** A fixed charge is always `exclusive`. The platform refuses `inclusive` on a fixed charge.
- **BR-3** Base is unchanged: `base = menu prices − discounts` (floor 0). Discounts still come off the menu price, before anything is extracted.
- **BR-4** Let `s` = the sum of the included percent charges' rates that apply to the order, `S` = the taxable part of `s`, `v` = the VAT rate. With both **included**:
  - Computed in this order:
    1. If all included service is taxable: VAT = round(base × v / (1+v)); then service = round((base − VAT) × s / (1+s)); food = base − VAT − service.
    2. If all included service is untaxed: service = round(base × s / (1+s+v)); VAT = round(base × v / (1+s+v)); food = base − service − VAT.
    3. Mixed taxable and untaxed included charges are refused on save (decided 2026-12-27).
  - The total is `base`. Food is always the remainder, so the parts add to the total exactly.
- **BR-5** Service **included**, VAT **added on top**: service = round(base × s / (1+s)), food = base − service, VAT = round((food + taxable service) × v) added, total = base + VAT.
- **BR-6** Service **added on top**, VAT **included**: today's behavior, unchanged (service = round(net × s), VAT extracted from net + taxable service, total = net + service).
- **BR-7** Rounding is half-up in integer minor units, once per amount, as today. When an order has two included charges, each charge's amount is rounded once; the last charge takes the remainder of the included service so the parts still add up. (Proposed. The platform rounds each charge on its own today.)
- **BR-8** An order with both included and added-on-top charges: the included ones are extracted first by BR-4/5, then the added ones are computed on food and added. Allowed (decided 2026-12-27).
- **BR-9** The receipt and order record keep today's fields. `charges_minor` still means "service on this order", whether included or added. `total_minor` no longer includes an included charge a second time. The receipt shows the service line with the word "included" (en "Service 12% (included)", ar «خدمة ١٢٪ (شاملة)», wording to settle at build time), as the VAT line already does for inclusive VAT.
- **BR-11** Saving two included percent charges that could apply to the same order, one taxable and one not, is refused with 422 naming `mode`.
- **BR-12** Saving `inclusive` is refused with 422 while any active till of the restaurant runs a build older than the first that prices included service; the message names those tills.
- **BR-10** The platform stays the authority (POS-BE-013): the till computes the same figures only to keep selling offline, and the platform compares, never trusts, the till's totals.

**Worked example (owner's numbers), menu 100.00, 12% service, 14% VAT, service taxable:**

| Service | VAT | Food | Service | VAT | Customer pays |
|---|---|---|---|---|---|
| on top | on top | 100.00 | 12.00 | 15.68 | 127.68 (today) |
| on top | included | 86.25* | 12.00 | 13.75 | 112.00 (today) |
| **included** | **included** | **78.32** | **9.40** | **12.28** | **100.00** |
| **included** | on top | 89.29 | 10.71 | 14.00 | 114.00 |

\*Today's arithmetic as read from source: service is 12% of the VAT-inclusive 100.00, and VAT is extracted from 112.00, so "food" here is 112.00 − 12.00 − 13.75. Shown for comparison only; this feature does not change it.

## 8. Acceptance criteria
- **AC-1** Given the Taxes & Fees screen, when an owner adds or edits a **percent** service charge, then they can choose "Added on top" or "Included in prices", in both Arabic and English, and the list shows the chosen mode. A **fixed** charge offers no choice.
- **AC-2** Given a fixed charge, when a request saves it with `mode: inclusive`, then the platform answers 422 naming `mode`.
- **AC-3** Given a charge saved before this change, when it is read, priced or bundled, then it behaves as `exclusive` and every total is what it was.
- **AC-4** Given 12% taxable service and 14% VAT, both included, and one line of 100.00, when the platform prices the order, then subtotal 100.00, charges 9.40, tax 12.28, total 100.00.
- **AC-5** Given the same order with service untaxed, when priced, then charges 9.52, tax 11.11, total 100.00. (100 × 0.12/1.26 = 9.52; 100 × 0.14/1.26 = 11.11; food 79.37.)
- **AC-6** Given 12% included service and 14% VAT on top, when priced, then charges 10.71, tax 14.00, total 114.00.
- **AC-7** Given a discount of 10.00 on a 110.00 order with both included, when priced, then the extraction starts from 100.00 and matches AC-4.
- **AC-8** Given the bundle, when a till downloads it, then each charge carries `mode`, and an older till that ignores the field still parses the bundle.
- **AC-9** Given a cloud till on the new build with the AC-4 configuration, when it rings up the same order, then its ticket shows the same four figures, and the platform accepts the sale without `totals_mismatch`.
- **AC-10** Given AC-4, when the till prints the receipt, then the service line is marked as included, the total is 100.00, and the slip's parts add up to it.
- **AC-11** Given any of AC-4 to AC-7, then food + service + VAT − nothing else = total, to the piastre, on both the platform and the till (property test over many prices and rates).
- **AC-13** Given an included taxable charge, when the owner saves a second included charge that is untaxed and overlaps it in scope, then 422 (BR-11).
- **AC-14** Given an active till on an older build, when the owner saves `inclusive`, then 422 naming that till; once that till is revoked or updated, the save succeeds (BR-12).
- **AC-12** Given another restaurant's charge, when an owner tries to change its mode, then 404 (existing tenant scope, retested).

## 9. Edge cases and failure modes
- **Old till, new platform:** an older cloud till does not read `mode`. On an included charge it would add service on top, and the platform would refuse the sale as above its total (the XORD-144 pattern). This is the rollout risk. Decided: the platform refuses `inclusive` while any active till runs an older build, naming those tills.
- **Mid-shift switch:** saves at once; each till picks it up at its next shift and the platform prices each sale by its shift's settings (tax-change-safety BR-2a). This feature depends on that being built first or together.
- **Offline and retry:** no new request. The sale's idempotency key and outbox are unchanged.
- **Zero base** (fully discounted order): everything is 0. There is no division by zero, because the divisors are 1 + rates.
- **Rate 0% included:** the same as no charge.
- **Scoped charges** (order types, branches): an included charge that does not apply to an order type leaves that order's menu price untouched, so a takeaway at 100.00 pays 100.00 with no service in it.
- **Category- or item-scoped VAT rules on the platform** (`PosPricingEngine::ruleBase`) together with included service: the per-line extraction is not settled here, so **open question 5**.
- **Arabic and RTL:** the new labels are in both languages. Numbers stay in Western digits, as on the rest of the screen.
- **Plans and licences:** none. This is behind the same feature flag as the charges screen.

## 10. Impact
| Area | Change |
|---|---|
| Cloud schema | Additive: `charges.mode` string(12) not null default `exclusive`. **Migration: needs approval.** |
| Cloud API | `StoreChargeRequest`: `mode` in:exclusive,inclusive; prohibited inclusive on fixed. Charge list returns it. |
| Platform pricing | `PosPricingEngine::charges()` / `tax()` / totals per BR-3..8. Order and receipt response shapes are unchanged (no new keys). |
| Contract | POS-BE-013 bundle `charges[].mode`, additive. Log it in `BACKEND_TO_POS.md` (cloud-owned) and mirror it in the POS copy. **Contract change: needs approval.** |
| Dashboard | `PosMoneyView.vue` form select and list chip. i18n en/ar in `packages/ui/src/i18n/index.js`. |
| Cloud till | `money_config_codec.dart` reads `mode` (and, with XORD-147, `taxable`). `TaxConfig` carries the service mode. The ticket totals in `ticket.dart`. The receipt line in `receipt_document.dart` and `app_strings.dart`. |
| Offline till | None (out of scope). |
| Docs | This folder; `docs/features/tax-rules/`; FEATURE_INVENTORY row `service-charges` (currently `pending`, UNVERIFIED). |
| Deploy order | 1) Cloud: column, validation, pricing, bundle field, with the dashboard choice hidden or disabled. 2) POS release to every till. 3) Enable the dashboard choice. A till must never meet an included charge it cannot price. |

## 11. Dependencies, known gaps, risks
- **Depends on tax-change-safety BR-2a** (platform prices a sale by its shift's settings); build it first or together.
- **Cloud till reads one percent charge only** (`money_config_codec.dart:25-27`). A venue with two percent charges is already priced differently by platform and till. Not fixed here; noted as a risk.
- **XORD-147 (proposed):** the till ignores `taxable`. It should be fixed first or together, because the included-service maths depends on taxable versus untaxed.
- **Old tills** (section 9) are the main risk, and the reason for the deploy order.
- Known domain gaps leaned on: none (no tips, aggregators or loyalty).

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1 | A person checks the dashboard in both languages and both themes (no Vue component tests exist). |
| AC-2, AC-12 | Laravel feature tests on the charge routes (validation, cross-tenant 404). |
| AC-3 | Laravel feature test: a charge with no mode prices as today. Existing `PosOrdersTest` and `PosTableDiscountTest` stay green. |
| AC-4..7, AC-11 | Laravel unit tests on `PosPricingEngine` with the worked numbers, plus a property test over random prices and rates. |
| AC-8 | Bootstrap feature test (field present). POS codec test: an older payload with no `mode` still parses. |
| AC-9, AC-11 | `money_config_codec_test.dart` and ticket totals tests in `shared_module`, with the same figures as the platform tests (one shared table of cases). |
| AC-10 | Receipt document test (`receipt_document` tests), plus a person comparing one printed slip. |
| Cross-check | A cloud till integration test ringing AC-4 and syncing to a local platform. It needs the local stack, so a person or `integration_test/` decides whether it runs. |

PostgreSQL behavior of the new column is reviewed by reading only (cloud tests run on SQLite).

## 13. Decisions and open questions
**Decided**
- 2026-12-27 (owner): service charges get the same included / added-on-top choice as taxes.
- 2026-12-27 (owner): **switch at next shift.** Changing a charge's mode always saves; each till applies it when its next shift opens, and the platform prices each sale with its own shift's settings (tax-change-safety BR-2a). Closes open question 1. While a till has a shift open, the dashboard says so before and after saving and names the tills to close if the change is needed now (tax-change-safety BR-2b).
- 2026-12-27 (owner, taking the suggestions): (2) two included charges on one order where one is taxed and one is not are **refused on save**; (3) included and added-on-top service on the same order are **allowed** (BR-8); (4) the platform **refuses `inclusive`** while any active till of the restaurant reports a build older than the one that understands it.

**Open**
1. *(closed — switch at next shift)*
2. *(closed — refused on save)*
3. *(closed — allowed)*
4. *(closed — refused while an older till is active; whether the heartbeat already reports the build is **UNVERIFIED**, to check in `/implement plan`)*
5. **Category- or item-scoped VAT (platform) or per-item tax groups (till) together with included service.** Suggestion: take the included service out of the whole base first, then extract each line's VAT at its own rate from that line's share. Until decided, saving an included charge is refused while such rules or groups exist.
6. **Receipt wording** for "included" in Arabic and English.

Next: `/implement service-charge-inclusive`. It will need approval for: the additive `charges.mode` migration, the POS-BE-013 bundle field (contract change), the change to the platform's totals (money), and the deploy order above, since the cloud part reaches `main` and production.
