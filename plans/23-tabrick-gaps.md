# 23 — Close the gaps found against Tabrick: master roadmap

**Written:** 2026-12-15 (rewritten as the master plan the same day) · **Evidence:** `product-analysis/` docs 20–22 (20 = code comparison, 21 = Tabrick runtime test, A–C, 22 = local Xorder hands-on), plus code checks recorded in each child plan.

## Why
Tabrick (Codpark, Cairo; EGP 499 / 999 / 1,799 per branch per month) wins on back-office:
- recipes with deduction on sale
- customer credit
- a full ledger
- money accounts
- an order-workflow builder
- an AI assistant and training

It loses on:
- reliability (the web till froze after every order, 4/4)
- online payment (not configured in its production)
- missing cancel reasons and per-role limits
- reports that disagree with its own ledger

Xorder already leads on:
- an offline POS
- ETA e-invoice data (signing code exists; e-seal and submission are plan 04, not started)
- tax rules per order type
- weight pricing
- the waiter app
- reviews and area analytics
- the counter QR
- 41 permissions with reason codes and max limits

## Owner decisions (2026-12-15)
| ID | Decision |
|---|---|
| D0 | Release the 377 uncommitted changes **alongside** new work (not first) |
| D1 | Recipes deduct stock **when the order is placed**; cancel before preparing restores it |
| D4 | The offline till may sell **on account up to the limit cached at shift start** |
| D6 | **Full double-entry ledger** (match Tabrick) |

**Still open, with recommendations in the child plans:**
- D2: where recipes deduct (plan 27)
- D3: option/extra recipes (plan 27)
- D5: who overrides a credit limit (plan 28)
- Per-plan decisions P24–P32

## The plans
| # | Plan | Phase | Depends on | Size (rough, 1 dev + Claude) |
|---|---|---|---|---|
| — | **Release hygiene:** commit the 377 changes in reviewed slices, `/release-check`, release. XORD-085 must ride in the first push. | runs alongside 0 | — | 1–2 wk, part-time |
| [24](24-qr-order-pricing-all-types.md) | QR orders priced like the till, every order type (extends XORD-083) | 0 | — | 1 wk |
| [25](25-qr-order-routing-links-and-acceptance.md) | QR orders: branch routing (XORD-145), working links (XORD-144), guest tracking default, labelled accept/reject | 0 | — | 1 wk |
| [26](26-owner-shift-history.md) | Owner shift history and Z reports (XORD-123) | 0 | — | 3–5 days |
| [27](27-recipes-and-stock-deduction.md) | Recipes, deduction on sale, live food cost, variance | 1 | 11 (sync of movements) for offline→cloud | 3–4 wk |
| [28](28-customer-accounts.md) | Customer accounts: on-account tender, statement, payments, credit limit, aging | 2 | 11 (ledger sync) | 3 wk |
| [29](29-money-accounts-settlements-expenses.md) | Money now, card settlements, transfers (no overdraft), closed-shift cash → safe, cloud expenses | 3 | 06, 26 | 2–3 wk |
| [30](30-order-flow-and-cancel-control.md) | Preparing/Ready stages, shared reason codes for cancels, refund on paid cancel | 4 | 24 | 2 wk |
| [31](31-general-ledger.md) | Full ledger: chart of accounts, automatic postings, statements, VAT return, period lock, year close, bank reconciliation | 5 | **11**, 24, 27, 28, 29 | 6–10 wk, in 5 shippable steps |
| [32](32-online-payments.md) | Online payments: Paymob, pay now, pay at table, payment links, InstaPay upload | can start after 24 | 24, 22 (pay at table), 29 | 3–4 wk + merchant onboarding |
| [33](33-growth-backlog-vs-tabrick.md) | Growth backlog: price lists/tiers, budgets/KPIs, AI assistant, training, fleet, combos QA, schedules/tags, activity feed, bulk price, status page | later | 31 for budgets/KPIs, 28 for price lists | per item |

Sizes are rough planning estimates, not commitments. Re-estimate at each plan's step 0 (re-verify against source).

## How this fits with plans 01–22
| Track | Order |
|---|---|
| POS safety (existing) | 01 hard reset → **02 + 03 + 07** (money and data safety) → 08 + 09 → 04 + 05 + 06 (ETA, tax correctness, drawer) |
| Sync foundation (existing) | **11** sync contract and data authority, then 12 licensing. **Plans 27, 28 and 31 depend on 11**, so it moves earlier than "Phase 4". |
| Gap closing (new) | 24 + 25 + 26 → 30 → 27 → 28 → 29 → 32 → 31 → 33 |

## Suggested calendar (rough)
| When | Work |
|---|---|
| Weeks 1–2 | Release hygiene; plans 24, 25, 26 (small, visible, demo-critical) |
| Weeks 3–6 | POS 02 + 03 + 07; plan **11** contract design; plan 30 |
| Weeks 7–12 | Plan 27 (recipes), then 28 (customer accounts), on the plan 11 contract |
| Weeks 13–16 | Plan 29 (money), plan 32 (Paymob), with merchant onboarding started in week 7 |
| Weeks 17–26 | Plan 31 (ledger) in its 5 steps; accountant review before step 2 |
| After | Plan 33 items by sales demand; ETA plans 04/05 per the legal deadline (may need to move earlier: check the ETA timeline for your clients) |

## Rules for every child plan
- Step 0: re-verify "what exists" against source; update the plan if it changed.
- `/develop-feature` writes FEATURE.md. Then `/implement` handles plan → approval → build → test → review → `/project-documentation update`.
- Money, tenancy and order integrity: `/security-audit` before release.
- Cross-app changes: an additive contract in `apps/xorder-cloud/docs/coordination/` (compare with the POS copy), with the rollout order written down (platform first, till second).
- Never push to `main` without `/release-check`; production runs `migrate --force`.
- QA rows: new findings XORD-144 (menu links) and XORD-145 (QR orders without branch) to be added to `docs/qa/XORDER_QA_FINDINGS.md`; XORD-083 stays open for pickup and delivery until plan 24 ships.

## Win themes for sales (no code)
- "Never freezes, works offline": Tabrick's web till froze after every order.
- "Pay online for real": Tabrick's online payment isn't set up in production. Ship plan 32.
- E-invoice ready (ETA); tax per order type; weight menus; waiter app; reviews; area and response-time analytics; counter QR.
- Control: reason codes and per-role max limits on void, refund, discount and pay-out. Tabrick has neither.
