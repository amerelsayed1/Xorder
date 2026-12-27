# "Needs a check" flag on dine-in QR rounds: dine-in-order-review-flag

Status: built, uncommitted (2026-12-28; plan approved "approve, build all") · first proposed 2026-12-28 · Source: the user's request, "review flag on dine-in orders, from old branch cloud-src/feat/order-review-flag", and their answers of 2026-12-28 (decisions D1–D2) · Verified against: monorepo `ac3bdbc4` (branch `feat/floor-sections-timers`, clean tree), covering both xorder-cloud and xorder-pos · Origin: old xorder-cloud branch `feat/order-review-flag` (commits `8a180384`, `2417c346`, `ad79a9e8`, 2026-07-30), recorded as merged without its content by `ac3bdbc4`

Knowledge-layer gaps: `docs/FEATURE_INVENTORY.md` now has a row for this flag (2026-12-28) but still none for table sessions or presence (geofence and branch Wi-Fi). Everything in section 5 comes from reading the current source.

## 1. Summary
When a diner sends a dine-in round from a table QR and something about it suggests they may not be at the table, the round is **flagged "needs a check"**. The order is **never refused**. The flag appears on the **POS table check** (the till and the waiter app), and a staff member clears it once they have confirmed the diner is really seated. Four signals raise the flag: a first-time phone, no phone, an address that isn't the branch Wi-Fi, and a device location outside the branch geofence.

## 2. Why
- **The risk today.** Anyone holding a table QR link (a photo of the sticker, a shared link, a diner who left) can send a round to the kitchen from anywhere. The geofence is switched off platform-wide (`apps/xorder-cloud/apps/api/config/platform.php:76-89`, `geofence_enforcement => false`). The branch Wi-Fi rule refuses outright but is opt-in per branch (`PublicOrderController.php:366-368`). Most branches therefore have no presence control at all.
- **Hard blocks are blunt.** A blocking geofence or Wi-Fi rule turns away real diners whose GPS is fuzzy or who are on mobile data. A flag keeps the order moving and puts a person in the loop.
- **Who is hurt:** restaurants with table QR ordering, through food made for nobody, a table bill holding a round no one at the table ordered, and wasted staff time.
- **Venue models:** **restaurant** (tables, QR rounds) is the target. **Café** only if it uses table QR. **Food truck** and **cloud kitchen** have no tables and no table sessions, so they are untouched (domain handbook section 6, Q1 and Q5).

## 3. Goal and success
- No dine-in QR round is lost or refused because of this feature.
- A round that matches at least one signal shows as "needs a check" on the POS table check within the normal refresh of the floor and check, with the reason in plain Arabic and English.
- Staff clear it with one action, and the clearance is recorded (who and when).
- Success can be measured on the cloud: the share of flagged rounds per branch, and how long they take to clear (per-round timestamps).

## 4. Users, roles and permissions
| Actor | What they do | Permission |
|---|---|---|
| Diner (public, no login) | Sends a round from a table QR session | none. Table session token (`menu_sessions.session_token`) |
| Cashier or waiter on the POS | Sees the flag on the table check and clears it | POS device auth (`pos/tables/{table}/*` routes, `routes/api.php:962-966`). Any signed-in staff member may clear (D5) |
| Owner or manager | Turns the geofence signal on (it uses the branch's existing fence) | existing branch settings permission, unchanged |

No new dashboard permission is proposed (decision D1: the POS only).

## 5. Today
**Exists:**
- One open dine-in order per table visit, with each QR submission saved as an `OrderRound` with its own items (`PublicOrderController.php:127-145`, `recordRound` at `:372-400`). The round row has `menu_session_id`.
- Table-session evidence is already stored at scan time: `client_ip`, `latitude`/`longitude`/`accuracy_m`, `presence_source`, `on_branch_network` (null = branch has learned no Wi-Fi addresses yet) (`database/migrations/2026_08_16_000100_add_presence_evidence_to_menu_sessions_table.php:21-40`, written in `PublicTableController.php:72-96`).
- Branch geofence geometry and tolerance (`app/Support/GeoFence.php`). It is enforced only when `config('platform.presence.geofence_enforcement')` is true **and** the branch has `geofence_enabled` and an enforceable fence (`PublicTableController.php:172-180`). The flag is off, so no GPS is asked for at scan.
- Branch Wi-Fi match: `BranchEgressIpService::matches()` returns true, false or null (`PublicTableController.php:96`, `PublicOrderController.php:366-367`).
- The customer directory upsert by phone (`app/Services/CustomerDirectory.php:25-55`). It does **not** report whether the phone already existed (`firstOrNew` then `save()`).
- An expired or closed session is refused with 422 (`PublicOrderController.php:347-350`), so the old branch's `stale_session` reason cannot happen any more.
- The POS sees table orders through `GET /api/pos/floor` and `GET /api/pos/tables/{table}/check` (POS-BE-034 and amendments, `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:851`, `:1046`). The POS online-order inbox deliberately leaves out table orders (`app/Services/OnlineOrderInbox.php:197-198`).

**Missing:**
- Any review or flag column on orders or rounds. `review_reason`, `reviewed_at` and `needs_review` appear nowhere in the current code.
- Any "this phone is new" signal from the directory upsert.
- Any way to collect device location without enforcing the geofence.
- Any flag field on the POS floor or check payload, or any POS UI for it.

**UNVERIFIED:**
- Exactly how the POS apps (`apps/xorder-pos/apps/xorder_pos_cloud`, `xorder_pos_waiter`) render rounds from `pos/tables/{table}/check`. Not traced for this description.
- How the POS identifies the signed-in staff member on a cloud check call, to record who cleared (D5).

## 6. Scope
**In:**
- Flag a **round** (not the whole order) when it is a dine-in round from a table QR session sent through in-system ordering and at least one signal matches (BR-2).
- Store the reasons and the clearance (who and when) on the server.
- Expose the flag, the reasons and the clearance additively on the POS floor (a per-table "has a flagged round" marker) and the table check (per round), as a new contract item `POS-BE-038`.
- A POS endpoint to clear a flagged round, idempotent.
- POS UI on the cloud till and the waiter app: a marker on the table, a banner on the flagged round with its reasons, and a "Checked" action.
- A geofence *signal* that does not block: for a branch with an enforceable fence, the menu asks for location, and a refused, failed or outside reading flags the round (BR-4, Q1).

**Out:**
- Refusing or holding any order, or keeping a round from the kitchen. The kitchen flow is unchanged.
- Dashboard badges or filters (D1). The old branch's `OrdersView.vue` change is not ported.
- WhatsApp-mode orders: they are already PENDING until staff accept them (`PublicOrderController.php:72`).
- Waiter-entered rounds and counter or till sales. Staff entered them, so there is nothing to check.
- Pickup and delivery: off-site by nature.
- The old branch's restaurant-level `require_table_presence` setting, `PATCH /public/sessions/{token}/presence` and `Support/Geo.php`. They were replaced by the branch-level geofence and Wi-Fi rule.
- Turning on `geofence_enforcement` (blocking). Unchanged.
- The offline POS (`xorder_pos_offline`) has no cloud QR sessions. Not applicable.

## 7. Behavior and business rules
- **BR-1 Never block.** The flag never changes whether a round is accepted, priced, sent to the kitchen or added to the bill. Totals, `check_version` and kitchen flow are exactly as today.
- **BR-2 Who is checked.** Only a round with a `menu_session_id` on a dine-in order from in-system ordering (`source = system`, not PENDING). Every such round is evaluated on its own, including the 2nd and later rounds of the same visit, because different phones at the table may send them.
- **BR-3 Signals and codes** (stored as a list, since one round can match several):
  | Code | Raised when | Data |
  |---|---|---|
  | `new_customer` | The phone given has never been in this restaurant's customer directory before this round | captured **before** the upsert saves |
  | `no_phone` | The round carries no phone | request |
  | `off_network` | The branch has learned or declared Wi-Fi addresses **and** this request's IP is not one of them (`matches() === false`). `null` (nothing learned yet) does **not** flag | `BranchEgressIpService` at order time |
  | `off_site` | The branch has an enforceable geofence **and** the session's location was refused, missing, or outside the fence with tolerance | session evidence (BR-4) |
- **BR-4 Geofence as a signal.** While `geofence_enforcement` is false, a branch with `geofence_enabled` and an enforceable fence still asks the diner for location at scan. Refusing never blocks the scan. The result is stored with the session evidence that already exists. When enforcement is true, today's blocking behavior is unchanged and `off_site` never fires, because an outside reading is already refused. (D4.)
- **BR-5 Clearing.** One staff action on the POS marks a flagged round as checked, storing when and by which terminal and staff member. Clearing again is a no-op that returns the same state. A cleared round stays cleared. A new round is flagged on its own.
- **BR-6 Tenant and branch.** A POS terminal can see and clear flags only on its own restaurant's and branch's tables, the same as today's check routes.
- **BR-7 Preserve.** Today's refusals (expired session, branch Wi-Fi requirement, enforced geofence) stay as they are. The flag adds to them and replaces none.

## 8. Acceptance criteria
- **AC-1** Given a table session and a phone never seen at this restaurant, when the diner sends a round, then the round is saved and priced as today and carries reason `new_customer`.
- **AC-2** Given a returning phone and a branch with no learned Wi-Fi addresses and no fence, when a round is sent, then it carries no reasons.
- **AC-3** Given no phone, when a round is sent, then it carries `no_phone`.
- **AC-4** Given a branch with learned Wi-Fi addresses and a request from another IP, when a round is sent, then it carries `off_network`. Given the branch has learned none, then it does not.
- **AC-5** Given a branch with an enforceable fence and enforcement off, when the session's location is outside the fence, refused or missing, then the round carries `off_site` and the scan and order still succeed.
- **AC-6** Given a pickup or delivery order, a WhatsApp-mode order, or a waiter-entered round, then no reasons are stored.
- **AC-7** Given a flagged round, when the till reads `GET /api/pos/tables/{table}/check`, then that round shows its reasons and `checked_at: null`, and `GET /api/pos/floor` marks the table as having a flagged round. Every key that exists today is unchanged.
- **AC-8** Given a flagged round, when the POS clears it, then `checked_at` and who cleared it are stored and returned. A second clear returns the same result without changing it.
- **AC-9** Given a terminal of another restaurant or branch, when it tries to clear the round, then it gets the same not-found or forbidden answer the check routes give today, and nothing changes.
- **AC-10** Given a flagged round, then the order total, `check_version` behavior and kitchen visibility are identical to an unflagged round.
- **AC-11 (person)** On the cloud till and the waiter app, in Arabic (RTL) and English, the table marker, the round banner with readable reasons, and the "Checked" action are visible and understandable without training.

## 9. Edge cases and failure modes
- **Retry or double submit:** a second identical round is a new round today, and is flagged on its own. No new idempotency is needed for the flag.
- **Concurrency:** two devices at one table already lock the visit (`PublicOrderController.php:137`). Two staff clearing at once end in the same state (BR-5).
- **Directory upsert fails** (it is best-effort): flagged `no_phone` (D6). Never block.
- **Arabic or Persian digits in the phone:** the "new phone" check must use the normalized phone the directory keys on (`MobileNumber::normalizeDigits`).
- **IPv6 or carrier NAT:** `off_network` uses the existing `matches()` semantics, including its false-negative limits (`BranchEgressIpService`). A diner on mobile data at the table is flagged, which is the intended trade-off for a flag.
- **GPS denied or fuzzy:** flags, never blocks (BR-4). Tolerance as today (`GeoFence::contains` with accuracy).
- **Old POS on a new server:** the extra keys are ignored. Rounds behave as today, so it is safe.
- **New POS on an old server:** the keys are missing, and the POS must treat that as "not flagged".
- **Offline till:** the flag lives on the cloud, so a cloud till that is offline sees it when it next refreshes. The offline POS is not applicable.
- **Plans and licences:** follows whatever already gates in-system ordering and table QR. No new plan feature key. (**UNVERIFIED**, whether one is wanted.)
- **Large data:** reasons are a short list per round, and the floor marker is one boolean per table.

## 10. Impact
| Area | Change |
|---|---|
| Cloud API | `PublicOrderController::store` / `recordRound`: evaluate signals, store them on the round. `CustomerDirectory::upsert`: also return "existed before". `PublicTableController`: ask for and store location as a signal when a fence exists and enforcement is off. POS check, floor and new clear endpoint |
| Data | Additive, nullable columns on `order_rounds` (proposed: `review_reasons` json/text, `checked_at` timestamp, `checked_by_terminal_id`, `checked_by_staff` or similar). **Migration, needs approval.** No change to `orders` |
| Contract | New `POS-BE-038`: additive keys on `pos/floor` and `pos/tables/{table}/check`, plus `POST /api/pos/tables/{table}/rounds/{round}/checked` (name to be fixed in the plan). Written in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md` and mirrored to the POS copy. Note: the POS copy currently stops at POS-BE-036 while cloud has POS-BE-037 |
| Diner menu (`apps/menu`) | Ask for location at scan for a fenced branch even when enforcement is off. Never block on refusal |
| POS | Cloud till and waiter app: table marker, round banner and "Checked" action. Strings in Arabic and English |
| Dashboard | none (D1) |
| Docs | this folder, the contract ledgers, and an inventory row |
| Deploy order | Cloud first (additive, so old tills ignore it), then the POS release. The menu change ships with the cloud |

## 11. Dependencies, known gaps, risks
- **Risk: flag fatigue.** With `new_customer` and `no_phone` on, many honest first visits are flagged. If staff learn to tap "Checked" blindly, the feature is worthless. The success metric in section 3 should be watched. Per-branch toggles are a suggestion (Q4).
- **Risk: location prompt friction** for fenced branches while enforcement is off (BR-4).
- **Dependency:** the branch Wi-Fi learning needs geofence-verified sessions (`config/platform.php:85-87`). With enforcement off, addresses only come from manual declaration, so `off_network` only works for branches that declared them.
- **Domain gaps:** depends on none of tips, aggregators, KDS, recipes, loyalty or multi-brand.
- **Contract drift:** the two `BACKEND_TO_POS.md` copies differ (cloud POS-BE-037, POS POS-BE-036). Reconcile before adding POS-BE-038.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1–AC-6, AC-10 | Cloud PHPUnit feature test on the public order route (new, e.g. `RoundReviewFlagTest`), with SQLite in memory |
| AC-5 | The same, plus a scan test on `PublicTableController` with enforcement false and a fenced branch |
| AC-7–AC-9 | Cloud PHPUnit on the POS floor, check and clear routes, including another tenant and branch |
| POS parsing (missing key → not flagged) | Flutter unit test on the check model in `xorder_pos_cloud` / `xorder_pos_waiter` |
| AC-11 | A person, on a real till and waiter device, in both languages |
| PostgreSQL | json column and index behavior reviewed by reading. Not exercised on SQLite |

## 13. Decisions and open questions
**Decided (2026-12-28):**
- **D1** The flag is shown on the POS table check (till and waiter app). Not on the dashboard.
- **D2** All four signals: first-time phone, no phone, not on branch Wi-Fi, outside the geofence.
- **D3** (from the code, not a choice) The flag is per round, because a table visit is one open order with many rounds from possibly different phones.
- **D4** (was Q1, user "ok" 2026-12-28) For a fenced branch while enforcement is off, the menu asks for location only to raise `off_site`. It never blocks, and a refusal flags.
- **D5** (was Q2, user "ok" 2026-12-28) Any signed-in POS staff member may clear a flag. No manager capability.
- **D6** (was Q3, user "ok" 2026-12-28) If the directory upsert fails, the round is flagged `no_phone`.

**Open:**
- **Q4 (suggestion)** Per-branch on/off for each signal, to limit flag fatigue. Not requested.
- **Q5 (suggestion)** Notify the till (sound or push) when a flagged round arrives. Not requested.
