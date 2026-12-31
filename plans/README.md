# Plans — XOrder POS desktop (Offline + Cloud)

**Written:** 2026-11-24 · The index of what to plan and build next. One file per plan in this folder; deeper design stays in `docs/pos/` and is linked, not copied.

> Statuses below come from docs last updated between Sep and Nov 2026 and the git history. Several `production-readiness.md` blockers (printing, installer, backup) have had work since it was written — **re-verify each against source before starting it** (step 0 of every plan).

## Priority order

| # | Plan | Mode | State | Source of truth |
|---|---|---|---|---|
| 01 | **Hard reset for Cloud and Offline** — settings-only (owner decision); `runHard()` exists but is only reachable from the wizard, so the work is reachability + gating | both | ready to build → [01-hard-reset.md](01-hard-reset.md) | this folder |
| 02 | Data-safety P0 fixes: malformed-ack, restore vs unsent sales, quarantined-row release, duplicate terminal registration, parked-ticket codec | both | to re-verify | `docs/pos/20-implementation-roadmap.md` §3 |
| 03 | Printing: receipt + drawer kick through `HardwarePorts` (the button must never claim "queued" when nothing printed) | both | partly built (network + spooler ports exist) — verify settle/reprint path | `docs/pos/production-readiness.md` #1 |
| 04 | Tax / e-invoicing (Egypt ETA): e-seal + submission client, catch-up of missed receipts, refund filing, QR on paper | both | not started per last audit | `production-readiness.md` #2–#5 |
| 05 | Tax correctness: zero-rated products, VAT-save flipping inclusive→exclusive | both | open per last audit | `production-readiness.md` #6–#7 |
| 06 | Cash drawer: supplier payments reduce the drawer | both | open per last audit | `production-readiness.md` #8 |
| 07 | Crash safety: live ticket survives a crash; "Park" actually parks | both | open per last audit | `production-readiness.md` #9 |
| 08 | Security & LAN hardening: OS secret store (done on Win/mac), TLS default, per-till roles, idle lock, privileged writes in DB | offline mainly | Phase 1 | roadmap Phase 1 |
| 09 | Backups & recovery: daily timer, verified external destination, pre-restore snapshot + outbox replay | both | Phase 2 | roadmap Phase 2 |
| 10 | Multi-till live state and ticket locks | offline | Phase 3 | roadmap Phase 3 |
| 11 | Cloud sync contract + data authority (needs backend) | cloud | Phase 4 | roadmap Phase 4; `docs/coordination/` |
| 12 | Licensing and device seats (needs backend) — **would also let plan 01 free the device seat (D5)** | both | Phase 5 | roadmap Phase 5 |
| 13 | Wizard and UX pass | both | Phase 6 | roadmap Phase 6 |
| 14 | Sales floor v1: kitchen routing / KDS, merge / transfer / split bill, ETA signing, business-day open | both | Phase 7 (floor sections + timers already merged) | roadmap Phase 7 |
| 15 | Offline → Cloud upgrade (migration) | offline→cloud | Phase 8, last | roadmap Phase 8; ADR-008 |
| 16 | Windows installer + update path (one installer per app now exists) | both | stage 5 merged — verify update flow | `docs/pos/18-windows-installer.md` |
| 17 | Release gate: CI is manual-only; define the "green check.sh → tag → manual installer run" checklist | both | process | `CLAUDE.md` Testing |
| 18 | **QR code builder** (design for all codes, print templates, dynamic links + scan stats) — platform + dashboard, not POS | platform | spec extended 2026-12-15 (D5–D7); open O1–O9 → `/implement dynamic-qr` | `docs/features/dynamic-qr/FEATURE.md` (untracked) |
| 19 | Waiter handheld app: remaining cloud flavor (POS-BE-033) | waiter | offline flavor built | `docs/pos/21-waiter-handheld-design.md` |
| 20 | **Waiter ↔ cloud desktop till link.** Validated 2026-11-24: a waiter order sent through the cloud-flavor waiter (platform wire) reaches the dashboard (ORD-4, T1, 154.49) but the cloud desktop till still shows T1 free — the cloud till keeps its own tables and open orders and has no inbound channel (POS-BE-033 incoming feed is PROPOSED and covers online orders and table requests, not waiter rounds). Decide the design: waiter over the LAN to the cloud till (host already exists for cloud tills) or the till reading platform table visits | both | gap confirmed, design open | `docs/features/live-board-to-pos/FEATURE.md`; `docs/coordination/BACKEND_TO_POS.md` POS-BE-033 |
| 21 | **Cloud till owner has no `terminal.manage` / `admin.enter` / `backup.manage`.** Found 2026-11-24: the platform sends a cloud owner every platform capability (49) but none of these three — they exist only on the till — so on a cloud till the owner gets no Settings bar (no Waiter devices, printer, reset), and the PIN-gated reset (Cmd+Shift+R) refuses the owner. Proposed fix: translate `pos.provision` (owner has it) to `terminal.manage` in the till's capability map, decide on the other two | cloud | root cause confirmed, fix not made | `PosBootstrapService::staff`, `PosCapability.canonicalAll`, `bootstrap_seeder.dart` |
| 22 | **Cloud tables on one server: waiter and cashier share open checks.** Owner requirement 2026-11-24. Today the waiter shows T1/T3 busy and the cashier shows all free, because the cloud till keeps its own tables. Platform becomes the source of truth for open table checks; till gets a platform-backed table repository; needs a new contract and decisions D1–D5 | cloud | plan written, needs decisions → [22-cloud-shared-tables.md](22-cloud-shared-tables.md) | this folder |
| 23 | **Master roadmap: close the gaps found against Tabrick.** Index of plans 24–33, dependencies, owner decisions D0/D1/D4/D6 (2026-12-15), calendar | both | plan written; D2, D3, D5 open → [23-tabrick-gaps.md](23-tabrick-gaps.md) | this folder; `product-analysis/` 20–22 |
| 24 | QR orders priced like the till for every order type (extends XORD-083) | cloud | plan written → [24](24-qr-order-pricing-all-types.md) | `DinerOrderPricing.php:34`, `PublicOrderController.php:239` |
| 25 | QR orders: branch routing (XORD-145), menu/QR links (XORD-144), guest tracking default, labelled accept/reject | cloud | plan written → [25](25-qr-order-routing-links-and-acceptance.md) | `PublicOrderController.php:160`, `Restaurant.php:273`, `host.js:39` |
| 26 | Owner shift history and Z reports (XORD-123) | cloud | plan written → [26](26-owner-shift-history.md) | `routes/api.php:736`, `PosShiftService.php` |
| 27 | Recipes, stock deducted on sale (D1: at placement), live food cost | both | plan written; D2, D3 open → [27](27-recipes-and-stock-deduction.md) | POS `postgres_orders_repository.dart:831`; `StockMovement.php:28` |
| 28 | Customer accounts: on-account tender (D4: offline up to cached limit), statement, credit limit, aging | both | plan written; D5 open → [28](28-customer-accounts.md) | `Customer.php:14`; POS `customer.dart` |
| 29 | Money now, card settlements, transfers without overdraft, closed-shift cash → safe, cloud expenses | both | plan written → [29](29-money-accounts-settlements-expenses.md) | `FinancialAccount.php`; `routes/api.php:762` |
| 30 | Order stages Preparing/Ready, shared reason codes for cloud cancels, refund on paid cancel | cloud | plan written → [30](30-order-flow-and-cancel-control.md) | `OrderStatus.php`; `Dashboard/OrderController.php:323`; POS `reason_code.dart` |
| 31 | Full double-entry ledger (D6), statements, VAT return, period lock, year close, bank reconciliation | both | plan written; needs plan 11 first → [31](31-general-ledger.md) | none yet (greenfield) |
| 32 | Online payments: Paymob, pay now, pay at table, payment links, InstaPay upload | cloud | plan written → [32](32-online-payments.md) | no gateway code today |
| 33 | Growth backlog vs Tabrick: price lists/tiers, budgets/KPIs, AI, training, fleet, combos QA, schedules/tags, activity feed, bulk price, status page | both | backlog → [33](33-growth-backlog-vs-tabrick.md) | per item |

## Suggested sequence

1. **01 Hard reset** — you asked for it first; small, self-contained; D1 is answered, D2–D6 have sensible defaults.
2. **02 + 03 + 07** — money and data safety, no backend needed.
3. **08 + 09** — security and backups, which are independent of 01 now that it wipes no data.
4. **04 + 05 + 06** — legal/tax correctness for Egypt; start the backend conversation for 04 early.
5. **11 + 12**, then **10, 13, 14**, then **15**.

## Conventions

- One plan per file: `NN-name.md`. Each has: what exists today (with file:line), goal, per-mode behaviour, work breakdown, acceptance criteria, risks, open decisions.
- A plan is "ready" only when its open decisions are answered. Update the state column here when a plan moves.
