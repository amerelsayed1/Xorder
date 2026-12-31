# Safer tax and fee changes — tax-change-safety

Status: built, not committed or deployed (cloud stages 1–5, till stages 6–9; see TECHNICAL §7) · was proposed 2026-12-27 (guard 2 changed the same day: switch at next shift, see section 13) · Source: the owner, after XORD-144: "I think we need to add flag or something refer this before change taxes", then "Write docs/features FEATURE.md: warning, mode-switch block, till notice; no code" · Verified against: workspace monorepo `6d1c8246` (xorder-cloud and xorder-pos in one repository)

## 1. Summary

Changing tax on the dashboard today takes effect at once on every till, with no warning. This adds three guards: (1) the Taxes & Fees page explains what a change does to prices and asks for confirmation before saving; (2) the platform refuses to switch a tax rule between **inclusive** and **added on top** while any of the restaurant's tills has an open shift or sales it has not sent, and names those tills; (3) a cloud till that receives new tax or fee settings during a shift tells the cashier.

## 2. Why

On 2026-12-27 the VAT rule was switched to inclusive while a till was in a shift. Because of a till bug (XORD-144, now fixed) the till went on adding 14% on top, charged two customers too much, and the platform refused both sales; they are stuck on the till with no way out (XORD-146). Even with the bug fixed, a mode switch mid-shift mixes two pricing rules in one cash-up, and any sale still waiting to send was priced under the old rule. A rate change has the same effect on a smaller scale. Every venue model with a cloud till is exposed: café and food truck (counter sales, shifts all day), restaurant (open table checks repriced mid-meal), cloud kitchen (delivery orders).

## 3. Goal and success

- No sale is stuck or mispriced because of a tax mode switch made during a shift.
- An owner never changes tax without being told, in their language, what it does to a price.
- A cashier is never surprised by a total that changed without notice.

Success: the XORD-144 sequence (switch to inclusive while a shift is open) can no longer happen; after a permitted change, every open till shows the notice within one sync.

## 4. Users, roles and permissions

| Who | What | Permission (existing) |
|---|---|---|
| Owner (`RESTAURANT_ADMIN`) | Changes tax and fees; sees the warning and the refusal | bypasses every capability |
| Staff with `settings.update` | Same | `can:settings.update` + `subscription.writable` + `feature:pos` (`apps/xorder-cloud/apps/api/routes/api.php:756`, `:823-829`) |
| Staff with `settings.view` only | Sees the rules; cannot save; no change | `can:settings.view` (`routes/api.php:790-803`) |
| Cashier on a cloud till | Sees the notice | none needed |

No new permission. No permission is narrowed. Super Admin does not edit a restaurant's tax rules (no admin route found).

## 5. Today

| Piece | What exists | Where |
|---|---|---|
| Tax rule edit | `POST/PUT/DELETE api/dashboard/tax-rules[/{id}]`; saves whatever is valid, no check of till state | `TaxRuleController.php:22-41`, `routes/api.php:824-826` |
| Fee (charge) edit | `POST/PUT/DELETE api/dashboard/charges[/{id}]`, same | `ChargeController`, `routes/api.php:827-829` |
| Telling tills | every write bumps `pos_config_version`; tills re-pull at the next heartbeat | `app/Services/PosConfigVersion.php:65` |
| Dashboard page | Taxes & Fees, `mode` select (exclusive/inclusive) and a worked-example hint; saves with no confirmation. `confirm()` from `@xorder/ui/confirm.js` is already imported and used for deletes | `apps/web/src/pages/dashboard/PosMoneyView.vue:19,136,156-166,168,196,250,281` |
| What the platform knows about tills | heartbeat stores `shift_open`, `pending_count`, `oldest_pending_at`, `last_seen_at` per terminal | `PosProvisioningService.php:473-485`, `HeartbeatRequest.php:26-28` |
| Held sales count | the till sends `held_count` in the heartbeat, but the platform does not validate or store it, so it is dropped | till log 2026-12-27; `HeartbeatRequest.php` has no `held_count` rule |
| Shifts on the platform | `pos_shifts` with `status` `open`/closed per terminal, from shifts the till has uploaded | `app/Models/PosShift.php:20,46,77` |
| Till receiving new settings | a sync reseeds `pos_money_config`; the live ticket takes the new `TaxConfig` in place, with no message | `packages/shared_module/lib/app/providers.dart:1348` (`applySyncOutcome`), `:1765` (`taxConfigProvider`), `:1896` |
| Till notice helper | `posToast` (flat, 3 s) | `packages/shared_module/lib/core/ui/widgets/pos_widgets.dart:334` |
| Overpayment refusal | the platform refuses a sale whose payments exceed its own total | `PosOrderService.php:145` |

**UNVERIFIED:** whether parked or held table checks on the till are repriced when settings change (only the live ticket is confirmed, `providers.dart:1896`); how stale `shift_open` gets for a till that stopped sending heartbeats.

## 6. Scope

**In:** the confirmation on Taxes & Fees for tax rules and fees (add, edit, delete); the platform refusal of a mode switch while a till is in a shift or has unsent sales; the platform keeping every version of the money settings and pricing each sale by the one it was rung up with; the heartbeat reporting which version each till is on, for the dashboard list; the notice on the cloud till.

**Out:** the offline app's own back office tax pane (it authors its own rules and has no dashboard); recovering sales already stuck (XORD-146); scheduling a change for later (see suggestions); payment methods and financial accounts (they do not change prices).

## 7. Behavior and business rules

- **BR-1 Confirm before saving.** Any add, edit or delete of a tax rule or a fee opens a confirmation that states, in the page's language: the change (for example "VAT 14%: added on top → included in prices"), a worked example on one price ("a 100.00 dish: 114.00 today, 100.00 after"), and "Open tills switch at their next sync; sales already rung up keep the price they were charged." Cancel saves nothing.
- **BR-2 (superseded 2026-12-27 by BR-2a; kept for the record) Mode switch refused during service.** Changing a tax rule's `mode` (exclusive ↔ inclusive), on edit, is refused by the platform when any active terminal of the restaurant has an open shift (an open `pos_shifts` row, or `shift_open` true on its last heartbeat) or unsent sales (`pending_count` > 0 or `held_count` > 0 on its last heartbeat). The refusal is a 422 with a stable code and lists each blocking till by name with its reason (shift open / N sales waiting / N sales held).
- **BR-2a Mode switch takes effect at each till's next shift** (owner, 2026-12-27). A mode switch (exclusive ↔ inclusive) on a tax rule **or a service charge** always saves. A till with a shift open keeps pricing with the settings its shift opened with, and applies the new ones when its next shift opens. The platform prices every sale with the settings **of that sale's shift**, not the current ones, so a sale rung up before the switch is never refused because of it. Mechanism (`TECHNICAL.md`): the platform keeps every version of the money settings (a revision); the till pins the settings on its shift when the shift opens; each sale carries the revision it was rung up with and the platform stores it on the order, using it for every later payment and re-pricing. Table checks keep the revision current when they opened. A sale with no shift or no revision is priced with the current settings, as today. Rate and scope changes, and adding or deleting a tax rule or fee, follow the same rule (owner, 2026-12-27: "rate changes wait too"): every money setting a till prices with switches at its next shift.
- **BR-2b Dashboard message about open shifts** (owner, 2026-12-27: "show message on dashboard if you need it immediate active you need to close the [shift] or wait until it finished"). When a till has a shift open, the Taxes & Fees page shows, in the confirmation before saving and on the page after saving until every till has switched: "Open tills keep the current setting until their shift ends. To apply it now, close the shift on: <till names>. Otherwise it applies when each shift ends." It lists each till still on the old settings by name, in Arabic and English, and the list empties as each till opens a new shift. With no shift open, the message says the change applies at once.
- **BR-3 The server decides.** BR-2 is enforced in the API, not only in the page; the page shows the same list before the user tries, from the same data.
- **BR-4 What stays allowed.** Name, sort order, and every change while no till is in a shift or has unsent sales. A new rule's mode is whatever the user picks (adding a rule is a price change covered by BR-1, not a mode switch). Rate and scope changes are not blocked; they get BR-1's warning.
- **BR-5 Revoked terminals do not block.** Only active terminals count.
- **BR-6 Till notice.** When a sync brings tax or fee settings that differ from the ones in use and a shift is open on that till, the till shows a notice naming what changed, in the till's language, that stays until the cashier dismisses it (not a 3-second toast, since it changes totals). Nothing else about selling changes.
- **BR-7 Existing rules kept.** The platform remains the author of tax (POS-BE-013); `pos_config_version` still bumps on every write; the overpayment refusal (`PosOrderService.php:145`) is unchanged.

## 8. Acceptance criteria

- **AC-1** Given the Taxes & Fees page, when the user saves an edit to a tax rule, then a confirmation shows the before → after and a worked example, and nothing is sent until they confirm.
- **AC-2** Given a fee or a tax rule, when the user adds or deletes it, then the same confirmation appears with the right wording.
- **AC-3..AC-8 (superseded by AC-3a..AC-6a)** Given a till of this restaurant with an open shift, when anyone sends `PUT tax-rules/{id}` changing `mode`, then the API answers 422 with the agreed code, names that till, and the rule is unchanged and `pos_config_version` does not move.
- **AC-4 (superseded with AC-3..8)** Given no open shift but a till reporting `pending_count` > 0 or `held_count` > 0, when the mode is changed, then the same refusal, naming the till and the count.
- **AC-5** Given every till idle (no open shift, nothing waiting or held) or revoked, when the mode is changed, then it saves as today and `pos_config_version` bumps.
- **AC-6** Given an open shift, when only the name, sort order, rate or scope changes, then it saves (BR-4).
- **AC-7** Given a till of **another** restaurant with an open shift, when this restaurant changes its mode, then it is not blocked.
- **AC-8** Given the page with a till in a shift, when the user opens a tax rule, then the mode control shows why it cannot change now and lists the tills (Arabic and English, RTL).
- **AC-3a** Given a till with an open shift, when the owner switches a rule's mode, then it saves, `pos_config_version` bumps, and the page says the open tills switch at their next shift, naming them.
- **AC-3b** Given a till with an open shift, when the owner edits a tax rule's or service charge's mode, then before saving and after saving the page shows the BR-2b message naming that till (Arabic and English, RTL); after the till opens its next shift, the till is no longer listed; with no shift open, the message says the change applies at once.
- **AC-4a** Given that shift, when the till sends a sale rung up after the switch at the old mode, then the platform prices it with the shift's settings and accepts it (no `totals_mismatch`, no overpayment refusal).
- **AC-5a** Given the same till, when it closes the shift and opens the next one, then its tickets use the new mode, and the platform prices those sales with the new mode.
- **AC-6a** Given a till of another restaurant, then nothing about this restaurant's switch reaches it (tenant scope).
- **AC-9** Given a cloud till in a shift, when a sync brings a different VAT rate, mode or service rate, then a notice describes the change and stays until dismissed; given no shift open, then no notice.
- **AC-10** Given the heartbeat, when the till sends `money_revision`, then the platform stores it (additive), and an older till that omits it is unaffected. *(Replaces the `held_count` criterion, dropped 2026-12-27 because nothing is refused.)*

## 9. Edge cases and failure modes

- **A till that went silent with a shift open:** its last `shift_open` stays true and blocks the switch. Open question 2 decides whether a stale till still blocks.
- **A shift opened offline and not yet uploaded:** the platform does not have the `pos_shifts` row; the heartbeat's `shift_open` covers it once the till is online. A till offline the whole time is invisible to the platform (UNVERIFIED how common).
- **Race:** a shift opens between the page's check and the save; BR-3 makes the API the judge, so the save is refused.
- **Tenant boundary:** only the restaurant's own terminals count (AC-7); the rule itself is already tenant-scoped (cross-tenant id → 404).
- **Idempotency:** a repeated refused PUT changes nothing; a repeated allowed PUT is the same as today.
- **Arabic/RTL and digits:** worked-example amounts use the app's money formatter and Western digits as elsewhere on the page; till names may be Arabic (`كاشير ١`).
- **Plan and licence:** applies only where `feature:pos` is on; a restaurant without POS has no tills and is never blocked.
- **Many tills:** the refusal lists every blocking till; for more than ~10 show the first ones and "and N more" (UNVERIFIED limit).
- **Delete:** deleting an inclusive rule changes prices like a mode switch. BR-1 covers it with a warning; whether it should also be blocked is open question 3.

## 10. Impact

| Area | Change |
|---|---|
| Cloud API | *(rewritten 2026-12-27 for BR-2a)* money revisions appended on every tax-rule and charge write; `money_revision` accepted on sales and the heartbeat and stored; a read-only `dashboard/pos/money-status` for the BR-2b list. Details: `TECHNICAL.md` |
| Database | cloud: `pos_money_revisions` (new, backfilled), `orders.money_revision`, `pos_terminals.money_revision`; POS: `pos_shifts.money_payload` (both engines). All additive; need approval |
| Vue dashboard | `PosMoneyView.vue`: confirmation on save/delete for taxes and fees, mode control disabled with the list of tills; strings in `packages/ui/src/i18n` (en + ar) |
| POS (shared) | detect a changed `TaxConfig` during an open shift in the sync handler and show a dismissible notice; strings in `AppStrings` (en + ar) |
| Contract | additive: bundle `money.revision`, sale `money_revision`, heartbeat `money_revision`. Record in `BACKEND_TO_POS.md` |
| Deploy order | platform first (harmless to tills in the field: no revision → current rules, as today); then the POS release; a till is protected only once it runs that release |
| Docs | `docs/features/tax-rules/` CHANGELOG; QA tracker XORD-144/146 cross-reference |

## 11. Dependencies, known gaps, risks

- Depends on XORD-144 (fixed in `6d1c8246`): without it the till misreads inclusive VAT whatever the dashboard does.
- Does not fix sales already stuck: XORD-146.
- Risk: a 24-hour venue whose shifts never close never picks up a switch; the till notice (BR-6) and the page's list of tills still on the old settings make that visible. A tax-law date may still need the owner to close and reopen shifts at midnight.
- Risk: the platform must keep each shift's settings; pricing by the current settings would bring back XORD-144 for every sale of an open shift.
- Risk: blocking on `pending_count` > 0 can block for a long time when a till is offline; the message must say which till and why.
- The domain gap list (tips, aggregators, KDS, recipes, loyalty, multi-brand) is not touched.

## 12. How it will be tested

| AC | Test |
|---|---|
| AC-1, 2, 8, 3b | Vue unit test of the confirmation text and disabled state (Vitest, beside the page), plus a person checking Arabic/RTL in both themes |
| AC-3, 4, 5, 6, 7 | API feature tests (PHPUnit, SQLite): refused with open shift, with pending, with held; allowed when idle or revoked; allowed for name/rate/scope; another tenant's shift ignored; version unchanged on refusal |
| AC-9 | POS widget test: sync outcome with a changed `TaxConfig` and an open shift shows the notice; without a shift, none |
| AC-10 | API feature test: heartbeat with and without `money_revision` |
| Whole flow | a person on the local stack: open a shift on the cloud till, try the switch, close the shift, switch, see the notice on a second till |

## 13. Decisions and open questions

**Decided (owner, 2026-12-27):** all three guards: the warning, the mode-switch refusal, and the till notice. No code until `/implement` is approved.
**Decided (owner, 2026-12-27): rate, scope, add and delete changes also wait for each till's next shift** — one rule for every money setting.
**Decided (owner, 2026-12-27, later the same day): switch at next shift.** A mode switch always saves; each till applies it when its next shift opens, and the platform prices each sale with its own shift's settings (BR-2a). This replaces the refusal (BR-2) and the "no override" decision below, which no longer applies because nothing is refused. It applies to tax rules and service charges alike (`docs/features/service-charge-inclusive/`).
~~**Decided (owner, 2026-12-27): no override.**~~ Superseded by the line above.

**Open:**
1. *(closed — no override, see above)*
2. *(no longer applies: nothing is refused)* **Silent tills.** Should a till that has not sent a heartbeat for a long time (for example 24 hours) still block? *(Recommended: yes, but the message shows "last seen …" so the owner can revoke it if it is gone.)*
3. *(no longer applies: deleting waits for the next shift like any change)* **Deleting an inclusive rule.** Block it like a mode switch, or warn only? *(Recommended: block, since it changes every price the same way.)*
4. **Suggestion, not requested:** schedule a change for a set time (for example the start of tomorrow's shift) instead of refusing it.
5. **Suggestion, not requested:** the same guard for the offline app's own back office tax pane.
6. *(closed 2026-12-27 — rate and scope changes wait for the next shift too)*
7. **A sale priced with old settings long after a change** (a shift left open, or a till offline for days). Proposed: never refuse it (the decision above), accept it and **flag it for the owner to review** once it is more than 48 hours past the change; refuse only a version that never applied to that shift. Alternative: refuse past 48 hours, which can leave sales stuck like XORD-146.

Next: `/implement tax-change-safety`. Approval needed for: see `TECHNICAL.md` section 5 (cloud migrations `pos_money_revisions`, `orders.money_revision`, `pos_terminals.money_revision`; POS migration `pos_shifts.money_payload`; additive contract fields on the bundle, sales and heartbeat; pricing sales by their revision), and anything reaching `xorder-cloud` `main`.
