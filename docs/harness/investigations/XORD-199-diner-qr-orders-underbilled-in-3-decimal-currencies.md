# XORD-199 — Diner QR table orders are billed at one tenth in 3-decimal currencies

Status: investigated · 2026-12-30 · Confidence: **confirmed** · Verified against: `xorder-cloud` `1d2e6705` (clean export of the commit; the working tree has only an uncommitted QA-list edit)

## 1. Symptom

A restaurant whose currency has three decimals (KWD, BHD, OMR, JOD: `app/Enums/CurrencyEnum.php:70-76`) takes a table order from the diner's QR menu. The till's bill for that table shows each of those items at one tenth of its menu price, the diner's own quote shows the same wrong figure, and the till accepts payment of the wrong total and refuses the right one.

- Expected: a 1.500 KWD tea is 1500 minor units (fils) on the bill.
- Actual: it is 150, which is 0.150 KWD.
- How often: every diner QR table order of such a restaurant. Never for 2-decimal currencies (EGP, SAR, AED and the rest), where 100 is the right factor.
- Since when: the fixed factor is on `main` (the lines are not in the diff of this branch against `origin/main`), so it is in production now. The diner quote added on this branch repeats it.
- Found by: security review of the new routes, 2026-12-30, by reading. Nobody reported it from a restaurant.

All paths below are under `apps/xorder-cloud/apps/api/`.

## 2. How it was reproduced

A throwaway feature test, a copy of the setup of `tests/Feature/Pos/DinerTableQuoteTest.php` with the restaurant's currency set to KWD, run in a scratch export of the commit (nothing was added to the repository). SQLite `:memory:`.

Command: `./vendor/bin/phpunit tests/Feature/Pos/Xord199ReproTest.php` (with a throwaway `APP_KEY`). Both tests fail, as predicted:

**Test 1: one tea at 1.5 ordered from the table QR.** `Failed asserting that 150 is identical to 1500.`

| Read | Value |
|---|---|
| `menu_items.price` | 1.5 |
| `order_items.unit_price` | 1.5 |
| `order_items.unit_price_minor` | **150** |
| `order_items.line_total_minor` | **150** |
| Diner quote (`POST public/.../orders/quote`) | `total_minor` **150**, `currency` KWD, `exponent` 3 |
| Till check (`GET pos/tables/{id}/check`) | `subtotal_minor` **150**, `total_minor` **150** |

**Test 2: the diner orders one tea, then the cashier adds the same tea on the till.** `Failed asserting that 1650 is identical to 3000.`

| Read | Value |
|---|---|
| Diner's line | `unit_price_minor` **150** |
| Cashier's line, same menu item | `unit_price_minor` **1500** |
| Till check total | **1650** (right: 3000) |
| Settle with 3000 | `422 REFUSED`, reason `payment_total` |
| Settle with 1650 | `201`, order `COMPLETED` |
| Order after settle | `total_minor` 1650, `total` 1.65 |
| Payment recorded | 1650 |

## 3. Root cause

**Cause.** Three places turn a decimal price into minor units by multiplying by a fixed 100, whatever the restaurant's currency:

- `app/Services/DinerOrderPricing.php:220-223` (`minor()`), and its inverse `major()` at `:225-228`, which divides by 100 and formats two decimals.
- `app/Http/Controllers/Public/PublicOrderController.php:512-513`, which stores `unit_price_minor` and `line_total_minor` on the diner's order items.
- `app/Services/WaiterCheckService.php:965` (`quoteRound`), which prices the diner's cart for the quote. Its own comment says it mirrors the controller.

Everything on the till side treats those columns as true minor units of the restaurant's currency: `WaiterCheckService::priced` reads `unit_price_minor` as is and only falls back to `unit_price × 10^exponent` when the column is null (`:1186-1194`). The diner path always fills the column, so the fallback, which would have been right, is never used.

**Symptom.** The till bill, the diner quote, the settle total, the recorded payment and the order's final `total` are all one tenth for the diner's lines.

**Contributing conditions.**
- Only table (dine-in) orders reach the till's bill. The mismatch shows only when a currency has exponent 3.
- The round trip inside `DinerOrderPricing` (×100 then ÷100) is self-consistent, so the decimal `unit_price`, the order `total` before settle and the dashboard's order card are right. That is why nothing looks wrong until the bill is priced.
- No test covers a 3-decimal currency on this path. `WaiterWireTest` has a KWD case, but for lines added by staff.

## 4. Evidence and alternatives ruled out

- **Prediction checked:** if the cause is the fixed factor on the diner path only, a line of the same menu item added by the till must be right. It is: 1500 beside the diner's 150 (test 2).
- **Not the menu price:** the stored price and the item's decimal `unit_price` are both 1.5.
- **Not the pricing engine or tax rules:** no tax or charge was configured; the wrong figure is already in the stored column before the engine runs.
- **Not a display problem:** settle accepts the wrong amount and refuses the right one, and writes the wrong total.
- **Not SQLite-specific:** it is integer arithmetic in PHP. PostgreSQL was not run.

## 5. Impact

- **Money.** Each diner QR table line is billed at 10% of its price; the restaurant loses 90% of it unless the cashier notices and corrects the bill by hand. The cashier cannot simply take the right amount: the server refuses it.
- **The diner sees it too.** The quote in the menu app returns the same one-tenth total with `exponent: 3`. How the menu app prints it was not checked in a browser.
- **Records already written.** For any such order already settled, `order_items.unit_price_minor` and `line_total_minor`, the order's `total_minor` and `total`, the payment, and everything built on them (till order views, refunds by line, sales reports, cash-up) hold the low figure. No database was read, so whether any exists is unknown.
- **Venue models.** Restaurants and cafés with tables and diner ordering. Food trucks and cloud kitchens are not affected through this path (no tables). Diner takeaway and delivery orders also store the wrong item minor values, but their order `total` (decimal) is right; which screens read the item minor values for those orders was not traced (`PosOrderResource:67-68`, `PosRefundService:199` do read them).
- **Who.** Only restaurants in KWD, BHD, OMR or JOD. **UNVERIFIED whether any live restaurant uses one**: it needs a look at production, which I did not do.
- **No tenant or permission exposure.**

## 6. Fix options

1. **Narrowest: use the currency's exponent in the three places.** Pass the restaurant's currency into `DinerOrderPricing::minor`/`major`, and use `10 ** exponent` in `PublicOrderController:512-513` and `WaiterCheckService:965`. Trade-off: `major()` then needs three decimals for these currencies, and `orders.total`, `order_items.unit_price` and `line_total` are cast `decimal:2` (`app/Models/Order.php:77`, `OrderItem.php:22`), so check that a 3-decimal amount survives storage; if the columns are 2-decimal in the database, that is a schema question.
2. **Stop storing the minor columns on the diner path** and let the till's existing fallback (`unit_price × 10^exponent`) do it. Smaller, but leaves the diner quote to fix separately and leaves the columns null for diner orders, which other readers then see as 0.
3. **Refuse diner table ordering for 3-decimal currencies** until fixed. A stopgap only if a live restaurant is affected and the fix cannot ship quickly.

Must not change: the response shapes of the order, quote and check endpoints; the 2-decimal behaviour (every existing test must stay green); who prices (the server).

Data already wrong is a separate decision: a correction of settled orders touches payments and reports and needs the owner's approval and a look at real data.

## 7. Tests the fix needs

- The regression test that would have caught it: in `tests/Feature/Pos/DinerTableQuoteTest.php`, a KWD restaurant, one diner QR line at 1.5: the check and the quote both say 1500, a line added by the till for the same item matches it, and settle accepts the sum.
- A unit case in `tests/Feature/DinerOrderPricingTest.php` for exponent 3, including a price with three decimals if the schema allows one.
- Run: `DinerTableQuoteTest`, `DinerOrderPricingTest`, `RepeatedDinerOrderTest`, `WaiterWireTest`, `PosTableChecksTest`, then the whole API suite.

## 8. Approvals the fix needs

- It changes how money is computed on an order path, and it reaches `xorder-cloud` `main` (production): plan and approval first, `/release-check` before any push.
- A migration only if the decimal columns turn out to be too narrow.
- Any correction of existing records: separate, explicit approval.

## 9. Open questions and what could not be verified

- Does any live restaurant use KWD, BHD, OMR or JOD? Decides the priority (P1 if yes).
- Can a 3-decimal price (for example 1.250) be stored at all? Menu prices are cast `decimal:2` (`app/Models/MenuItem.php:36-37`), which suggests the platform as a whole rounds such prices to two decimals. That is a wider question than this finding and was not investigated.
- How the menu app prints the quote for these currencies: not looked at.
- Diner takeaway and delivery orders: which readers use the wrong item minor values: not traced.
- PostgreSQL: not run.

---

## Fix plan (XORD-199)

Status: **approved, built and committed 2026-12-31**; see "As built" below · planned 2026-12-30 · Verified against: `1d2e6705` · Priority stays P2: the owner confirmed on 2026-12-30 that no live restaurant uses KWD, BHD, OMR or JOD, so there are no wrong records to correct.

Kept here, beside the root cause, because `diner-orders` has no feature folder yet (inventory row: docs pending).

### What I re-read for the plan

- Every price column is `decimal(10,2)`: `menu_items.price`, `options.price`, `orders.total`, `order_rounds.total`, `order_items.unit_price` and `line_total`. So a price can never carry a third decimal, and the decimal figures on a diner order are already right.
- `DinerOrderPricing` multiplies by 100, adds, and divides by 100 again. Those are hundredths used only inside it; it strips them before returning (`:76-78`). It is exact for 2-decimal prices in any currency and **does not need to change**. This is narrower than option 1 in section 6.
- The defect is only where a decimal is handed to the till's world as true minor units: `PublicOrderController.php:512-513` and `WaiterCheckService.php:965`.

### Change (cloud API only; no migration, no contract change, no till or menu-app change)

1. `app/Http/Controllers/Public/PublicOrderController.php` (`recordRound`): compute `unit_price_minor` and `line_total_minor` with `10 ** exponent` of the restaurant's currency, the same source the till's check uses (`WaiterCheckService::priced`, `:1186`), in place of the fixed 100.
2. `app/Services/WaiterCheckService.php:965` (`quoteRound`): the same, with the `$restaurant->currency` it already has.
3. No other file. For 2-decimal currencies the result is byte-for-byte what it is today.

### Tests (mandatory, in the same change)

In `tests/Feature/Pos/DinerTableQuoteTest.php`, a KWD restaurant:
- one diner QR line at 1.5: the stored `unit_price_minor` and `line_total_minor` are 1500, and the check and the quote both say 1500;
- the diner's line and the same menu item added on the till carry the same unit price; the check total is 3000; settle accepts 3000 and refuses 1650;
- the quote equals the check with a tax rule and a service charge set (the existing EGP test, repeated for KWD);
- the existing EGP tests stay as they are and must pass unchanged.

Both new cases were run as throwaway tests during the investigation and fail today, so they prove the fix.

### Verification

`./vendor/bin/phpunit tests/Feature/Pos/DinerTableQuoteTest.php tests/Feature/DinerOrderPricingTest.php tests/Feature/RepeatedDinerOrderTest.php tests/Feature/Pos/WaiterWireTest.php tests/Feature/Pos/PosTableChecksTest.php`, then the whole suite, then `./vendor/bin/pint --test` on the changed files. SQLite only; the change is PHP integer arithmetic, so PostgreSQL adds no risk I can see.

### Impact and rollout

- Venue models: helps restaurants and cafés with tables in a 3-decimal currency; no effect on any 2-decimal venue, on food trucks or on cloud kitchens.
- Compatibility: the till and the menu app read the same fields with the same meaning; only wrong values become right. Any deploy order.
- Rollback: revert the commit. No data is rewritten.
- It reaches `xorder-cloud` `main` (production) and changes a money computation: `/release-check` before any push.

### Not in this change

- Correcting existing records: none exist, per the owner.
- Diner takeaway and delivery orders get the corrected item values through the same line; no separate work, but no separate test either unless asked.
- A price with three decimals (1.250) still cannot be stored anywhere on the platform. That is a product question for selling in those countries, not part of this bug.

### Open question

- Should a KWD case also be added for diner takeaway orders (one more test)? Planned: no.

### As built (2026-12-31, on top of `1d2e6705`)

- `app/Http/Controllers/Public/PublicOrderController.php` (`recordRound`): the two item minor values use `10 ** $order->restaurant->currency->exponent()`.
- `app/Services/WaiterCheckService.php` (`quoteRound`): the diner's cart lines use `10 ** $restaurant->currency->exponent()`.
- Nothing else changed. The line numbers in sections 3 and 6 above are those of `1d2e6705`, before the fix.
- Three tests added to `tests/Feature/Pos/DinerTableQuoteTest.php`: stored, quoted and billed in the currency's own minor units; the diner's line and the till's line cost the same and settle takes 3000 and refuses 1650; the quote equals the check with tax and service.

| Command (from `apps/xorder-cloud/apps/api`, throwaway `APP_KEY`, SQLite `:memory:`) | Result |
|---|---|
| `./vendor/bin/phpunit tests/Feature/Pos/DinerTableQuoteTest.php` | 12 passed, 135 assertions |
| the same with the two source files stashed (fix removed) | the 3 new tests fail (150 for 1500; `[150, 1500]`; 13335 for 133350), the other 9 pass |
| `./vendor/bin/phpunit` (whole suite) | 1,888 passed, 12,209 assertions |
| `./vendor/bin/pint --test` on the three changed files | passed |

Independent code review (read-only): no blocker, nothing to fix in the change. It checked by script that the conversion is exact for every 2-decimal amount it tried at both ×100 and ×1000, that `recordRound` has one caller and always has its restaurant, and that the menu app already divides the quote by the currency's own exponent. One nit not taken: pass the restaurant into `recordRound` to save one query per order.

**Not proven:** a second round onto an existing order, takeaway and delivery diner orders, and size or add-on prices in a 3-decimal currency (all go through the same line, none has its own KWD test); PostgreSQL; nothing was looked at in the menu app or on a till.

**Found beside it, not fixed (XORD-212):** when a table is settled, the order's decimal `total` is written as `total_minor / 1000` into a 2-decimal column, so a 3-decimal total such as 1.575 becomes 1.58 and the reports and the "is this table priced" check read the rounded figure. By reading only.
