# 33 — Growth backlog: the remaining Tabrick features, each a small plan

**Written:** 2026-12-15 · **Parent:** plan 23 · These come after plans 24–32. Each block is a self-contained mini-plan; promote one to its own `NN-name.md` when it is next.

---

## 33.1 Price lists and quantity tiers (B2B / catering)
- **Exists:** nothing for price lists or tiers in the cloud or the POS. `Combo` and `VariantPricingService` exist; weight pricing per option exists.
- **Tabrick:** quantity tiers work (5+ → 10% applied in the till); price lists are broken (detail page never renders, BUG-10).
- **Goal:**
  - Named price lists, with a customer's default list (plan 28) and per-item prices.
  - Quantity tiers per item: from qty N, % off or a fixed unit price, or free units.
  - Applied by the shared pricing engines (`PosPricingEngine`, till `ticket_engine.dart`), shown on the bill line.
- **Acceptance:** 5 × Latte at 60 with tier "5+ → 10%" bills 5 × 54 = 270 on every till and on the QR quote (plan 24).
- **Decision:** tiers per branch or business-wide? Recommended: business-wide, branch override later.

## 33.2 Budgets and restaurant KPIs
- **Exists:** reports (products, areas), insights; no budgets or KPIs. Depends on plan 31.
- **Goal:**
  - Monthly budget per income/expense account, with budget vs actual.
  - KPI page: net sales, average bill, gross margin, food cost %, labour %, prime cost, waste %, discounts %, net margin, stock days, collection days, supplier days, current ratio. All computed from the ledger.
- **Acceptance:** KPI values recompute from the golden-day fixture to hand-calculated figures.

## 33.3 AI assistant (Arabic, read-only first)
- **Exists:** none.
- **Tabrick:** an assistant with tool calls (orders, customers, branches, low stock) in Egyptian Arabic. It answered gross when asked for net (doc 21 BUG-13); one reply ≈ 35k tokens.
- **Goal:**
  - A read-only assistant over Xorder's report APIs (sales, items, customers, stock, shifts, ledger). Every number comes from a tool, never generated.
  - Shows which tools it used; usage page per member; a monthly token budget per plan.
  - Later: approve-to-act actions (86 an item, change a price) behind permissions.
- **Acceptance:** 20 scripted owner questions in Egyptian Arabic answered with figures equal to the report pages. "Net" is never answered with gross.
- **Decision:** model provider and cost per plan (business).

## 33.4 Video training in Egyptian Arabic
- **Exists:** none.
- **Tabrick:** 32 lessons by role with team progress (doc 21 §C6).
- **Goal:** a "Learn" page with short lessons per role (owner, cashier, waiter, kitchen, stock, finance), progress per user, and links from empty states. Content first (screen recordings in Egyptian Arabic); hosting on existing storage.
- **Acceptance:** each role has a lesson on its first task; a new cashier finishes "open shift → first sale → close" in under 10 minutes of video.

## 33.5 Delivery fleet (own drivers)
- **Exists:** delivery order type, customer addresses, `Feature::DELIVERY`; no drivers.
- **Tabrick:** dispatch, drivers, shifts, zones, a live map, cash with drivers (not activated in the test).
- **Goal (v1):**
  - Driver users (role "driver") on the waiter app or a light PWA.
  - Assign an order to a driver; status picked up / delivered.
  - Cash collected by a driver (account 1220 in plan 31), settled at shift end.
  - Delivery zones with fee and minimum (feeds plan 24 fee).
- **Later:** live map, auto-dispatch.
- **Decision:** own drivers only, or integrate aggregators (Talabat, Elmenus) first? Aggregator integration is listed as a known gap in `docs/domain/FOOD_SERVICE_DOMAIN.md` §3; it may be worth more than a fleet.

## 33.6 Combos and meal deals (finish and expose)
- **Exists:** `Combo`, `ComboGroup`, `ComboGroupItem` (cloud); `combo.dart`, `combo_draft.dart` (POS); `DinerOrderPricing::priceCombo()` :135.
- **Tabrick:** "new combo meal" button (new, untested).
- **Goal:** verify the end-to-end combo flow (dashboard editor → menu → till → stock via plan 27 → reports) and close gaps found. Mostly QA work.

## 33.7 Menu schedules and dietary tags
- **Exists:**
  - Branch opening hours.
  - **Categories already have availability hours** (`database/migrations/2026_08_16_000600_add_availability_hours_to_categories_table.php:22`, `categories.availability_hours` JSON).
  - No item-level windows seen; no dietary tags; allergens not seen in the item form.
- **Goal:**
  - Verify that category hours are enforced on the menu, till and QR quote.
  - Add item-level windows only if needed.
  - **Default week Saturday–Thursday for Egypt**; Tabrick defaults to Mon–Fri (doc 21 UX-03).
  - Dietary tags and the 14 allergens on items, with menu filters.

## 33.8 Activity feed for the owner
- **Exists:** `AuditLog`, `ActivityLogReader`, `AuditLogger`.
- **Goal:** a dashboard "latest activity" filtered by cancels/refunds, cash, discounts, prices, sign-ins, finance (Tabrick has this on its dashboard).
- **Acceptance:** every void/refund/discount/price change/sign-in appears within 1 minute, with actor and amount.

## 33.9 Bulk price change
- **Exists:** item import/export.
- **Goal:** filter by category/supplier, then a % or fixed change on base or option prices, with a preview before applying. Audited. Must respect the XORD-087 inherited size-group rule.

## 33.10 Public status page and version display
- **Exists:** none seen.
- **Goal:** a `/status` page (API and web up, version, last deploy) for support calls; the version in the dashboard footer.

---

## Not planned (Tabrick has it; little value for Xorder now)
- A visual workflow builder (plan 30's per-type switches cover the need).
- The hidden 404 mini-game.
