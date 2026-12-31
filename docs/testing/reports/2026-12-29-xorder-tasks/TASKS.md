# XOrder implementation and review tasks

Repository [amerelsayed1/Xorder](https://github.com/amerelsayed1/Xorder/tree/feat/floor-sections-timers) · Base branch `feat/floor-sections-timers` · 29 December 2026

> **Status, 29 December 2026.** A tick means every part of that line was verified. Most open lines are largely done but hold at least one part that was not: `REPORT.md` sections 5 and 7 say which.

## Instructions for the coordinating agent

Start independent agents concurrently. Use the selected feature branch as the base for every worktree. Record its SHA and preserve existing changes. Read repository and project instructions first. This document is the task brief. Check off work only after verification.

**Implement** the agreed start screen, familiar wording, Arabic RTL, alignment fixes and image cropping with accurate previews. **Investigate** the operational findings and reproduce them with tests. Report proposed changes to financial rules, workflows and new features separately for owner decisions. Do not silently change those policies. Findings below come from selected source paths and need runtime verification.

### Parallel assignments

Launch A–H together where capacity allows. Queue remaining independent assignments immediately as slots free up. Give each agent a separate worktree or exclusive file ownership. No agent should overwrite another agent’s changes.

| Agent | Owns | First independent deliverable |
|---|---|---|
| A | Cloud shared UI and theme | Layout tokens, shared controls, Arabic and English examples |
| B | Super Admin and restaurant dashboard pages | Page inventory, header, filter, table and form fixes |
| C | Customer menu and landing site | Responsive layout fixes and actual image placement specifications |
| D | Shared image editor, upload integration and media tests | Upload inventory, crop prototype and preview fixtures |
| E | Flutter shared POS, offline and cloud shells | Start screen changes and desktop layout review |
| F | Waiter app and kitchen workflow review | Handheld RTL tests and operational scenarios |
| G | API and business consistency | Reproduction tests, business impact and proposed fixes |
| H | Independent QA | Baseline screenshots, end-to-end fixtures and regression matrix |

A owns shared theme files. D owns new image components. B and C wire these into pages they own. E owns shared Flutter files. F sends shared Flutter changes to E. G owns backend changes and coordinates any media contract with D. Only the coordinator resolves shared dependency files and final integration.

1. Capture current screenshots and route inventory before editing. Include permissions, plans, empty states and hidden dialogs.
2. A publishes shared control contracts and C sends image placement rules to D. B–F can inspect and test immediately. Integrate shared components after contracts are agreed.
3. Merge shared changes before consumers. H reruns the full matrix on the combined revision. Assign failures back to the owning agent. Avoid unrelated rewrites.
4. Each agent returns changed paths, tests and results, screenshots where relevant, remaining risks and owner decisions. Coordinator supplies one consolidated report. Do not deploy as part of this task.

## A–C, E–F · Global alignment, direction and wording

- [ ] Audit every reachable route across admin, restaurant dashboard, customer menu, landing, cloud/offline POS, waiter and kitchen. Include sign-in, setup, drawers, confirmations, dropdown portals, errors, skeletons, print previews, receipts and invoices. Mark inaccessible screens explicitly.
- [ ] Arabic sets RTL at the application root and in detached overlays. English sets LTR. Language switching must update the current screen without a reload or lost form data. Mirror navigation, breadcrumbs, tabs, steps, pagination, back/forward icons, slide transitions, table order and validation placement.
- [ ] In Arabic, align titles, labels, input text, placeholders and errors to the right. Place the sidebar, first column, search icon and checkbox at the right. Put page actions, modal close, clear, password visibility, dropdown arrow and row actions at the left. Reverse in English. Preserve intentional centered compositions and physical floor plans.
- [ ] Keep phone numbers, email, URLs, SKUs, barcodes, Latin IDs such as ORD-27 and numeric runs readable using bidirectional isolation inside the correct layout. Keep currency and amount together. Avoid double mirroring, reversing strings and flipping logos, photos or universal icons.
- [ ] Web uses logical properties, text-start/end, ms/me, ps/pe, inset-inline and correct lang/dir. Flutter uses Directionality, AlignmentDirectional, EdgeInsetsDirectional, PositionedDirectional and TextAlign.start/end. Check keyboard focus order and screen reader order.
- [ ] Use familiar restaurant language in Arabic and English. Prefer تسجيل الدخول، الطلبات، الفرع، الطاولة، الحساب. Avoid literal translations and unnecessary instructions. Preserve business names and user-entered data. Keep wording consistent across staff, customer and printed views.
- [ ] Align heading groups and their actions consistently. Align controls by their input edges even when labels wrap. Match column headings to values. Use a common row alignment for equivalent content. Prevent chips, icons and amounts from drifting or overlapping. Keep actions reachable on narrow screens.

Suggested starting dimensions in CSS pixels or Flutter logical pixels. Reuse existing tokens and verify visually before adopting them globally.

| Element | Target |
|---|---|
| Desktop / tablet / phone gutters | 24 / 20 / 16 |
| Card padding / section gap | 20 / 24 |
| Field gap / label gap / button gap | 16 / 6 / 8 |
| Dashboard controls / POS touch targets / table rows | 44 / 48 / 56 minimum |
| Standard icon | 20 |

### Source checkpoints

Paths below are relative to `apps/xorder-cloud/` unless marked Flutter.

- [x] A inspects `packages/ui/src/SakaiLayout.vue` and `theme.css`. Review 28px content gutters on phones, asymmetric profile padding, automatic input top margins and opposite-direction placeholders moving on focus.
- [x] B compares `apps/web/src/pages/dashboard/{OrdersView,CustomersView,BranchesView,PosOrdersView}.vue`, settings and `admin/LeadsView.vue`. Headers mix items-start and items-end. Filter rules specify 40px while shared selects specify 44px. Check computed sizes. POS orders uses a 1000px minimum table width. Provide readable compact rows or cards on phones and preserve every action.
- [ ] C checks `apps/menu/src/components/Header.vue`, `apps/menu/src/app.css`, cart, product details, checkout, tracking and `apps/landing/src/LandingView.vue`. Review fixed directions on header actions, cart, language and contact controls. Keep intentional isolation for numbers. Check pricing cards, CTAs and lead forms with long copy.
- [ ] E and F check tables, filters, timers, keypad, split payments, shift screens, table badges, printer output and handheld screens. Test mixed Arabic and English names and long branch names.

## D · Image upload, crop and accurate preview

**Acceptance goal** — A restaurant owner can see exactly what customers will see before committing an upload. A square preview alone cannot represent a wide product card.

- [x] Inventory every image picker, drag-and-drop and replace flow. Cover product and combo photos, categories, logos, covers, offers, banners, marketing and any other discovered image destinations. Identify the consuming component, breakpoint, rendered size, aspect ratio, fit, position, corner clipping, overlays and upload limits. Exclude document uploads. Record any surface that cannot be exercised.
- [ ] Share one editor for web uploads. Apply equivalent behavior to native image upload paths where present. After file selection, open a localized crop dialog before saving. Show destination, recommended source dimensions derived from actual rendering and device density, plus a low-resolution warning. Avoid invented global size limits.
- [ ] Support drag, touch pan, pinch/slider zoom, keyboard adjustments, reset, replace, cancel and confirmation. Respect EXIF orientation. Arabic actions include تعديل الصورة، معاينة، تكبير، تصغير، إعادة ضبط، إلغاء، حفظ. Keep the photograph unmirrored in RTL.
- [ ] Render live phone and desktop previews with the real card components or shared rendering rules. Include mock prices, badges, rounded masks and overlay text where applicable. Show a safe area for important subjects. For logos using contain, preserve transparency and show full artwork on actual backgrounds.
- [x] Start with the product rules below from `apps/menu/src/app.css` around lines 883, 2373–2379 and 2606. Confirm computed styles including more specific selectors at boundary widths. Other placements need their own rules.

| Product placement | Expected frame |
|---|---|
| Desktop default | 16:10 cover |
| Up to 900px, multiple products above the compact breakpoint | 3:2 cover |
| Up to 900px, only product above the compact breakpoint | 16:9 cover |
| Up to 560px compact layout | 88 × 88 square, 12px corner radius. Check single and multiple products |

- [ ] Use the same crop calculation in preview and production. Preserve the original for re-editing where supported. Prefer a shared normalized focal point and zoom with per-placement overrides when needed. Avoid cropping a previously cropped thumbnail again. If storage changes are needed, document compatibility, rollback and cleanup with G. Existing images retain their current framing until edited.
- [ ] Cancel leaves the existing image untouched. Saving must respect the parent form’s save/cancel behavior. Handle invalid, oversized, corrupted, transparent, rotated and low-resolution images. Preserve supported formats and server validation. Show upload progress, recoverable errors and retry. Prevent double submission, stale cached images and unintended replacement on failure.
- [x] Test portrait, landscape, square and transparent assets with visible edge markers. Move a subject off-center, preview, save, reload and compare against the published card at the same viewport. Verify subject position, clipping and overlays. Repeat after replacing, cancelling and re-editing. Attach side-by-side evidence for each distinct frame.

## E · Simplify the configured POS start screen

Flutter root `apps/xorder-pos/packages/shared_module/lib/`. Target `features/start/start_screen.dart` and the start route’s footer. Preserve the setup welcome screen, staff authentication and authenticated footer.

- [x] Remove the upper XOrder mark, strings.pointOfSale with no replacement, orange divider, _identityGrid branch/device card, strings.signInOnlyHelp and their unused gaps. Remove a private helper only if unused.
- [x] Center business logo, dynamic business name and login button as a group above the footer. Try a 200 × 110 maximum logo with contain, 20px gap to name and 32px to login. Missing or invalid image leaves no gap. Long names wrap. Keep the dark theme, orange accent and light theme support.
- [x] Preserve start-sign-in, _signIn(), existing button width, 72px height, ENTER shortcut, focus, loading, disabled states and login rules. Keep insecure LAN, terminal rejection, licence, renewal, ETA and other actionable warnings visible when applicable.
- [ ] Footer keeps branch, device, version, Powered by XOrder and useful connection/sync warnings. Hide pending and reserved counters only on the start screen. Confirm both desktop builds and all roles.

## F–G · Business review and regression scenarios

Each item below is a verification task. Report the observed behavior, reproduction steps, business impact and smallest proposed correction. Distinguish a confirmed defect from an intentional trade-off or a missing product decision.

### P0 · Orders, payments and accounting

- [ ] Trace QR, waiter, cashier, system-only, WhatsApp-only and combined orders from submission through kitchen, settlement, refund and reporting. In menu App.vue and OrderSuccessModal.vue, reproduce slow responses, rejected items, blocked WhatsApp and timeouts after commit. Check premature success, cart clearing, ignored combined-mode errors and analytics counted before confirmation. Separate attempt, recorded order, restaurant acceptance and WhatsApp handoff.
- [ ] Check duplicate taps and retries after unknown outcomes. One submission must create one order and one charge. Preserve the basket on rejection. Revalidate price, stock, options, opening hours, table visit and required customer fields. Confirm changed totals with the diner. Verify order number, status and tracking across all channels.
- [ ] In dashboard OrdersView.vue, test two employees updating the same order. Confirm status, removed rows, active filters, counts, pagination, reconnect, new-order alerts and visible stale-data warnings. Investigate polling that only prepends unseen IDs.
- [ ] Compare inclusive tax, service, discounts, rounding and currency across menu, table, takeaway, waiter, POS, receipt and reports. Change settings mid-shift and compare live table pricing with shift snapshots. Document intended effective time before changing it.
- [ ] In Flutter features/payment/payment_screen.dart, test partial tender idle locking. Propose safe resume by original cashier or authorized supervisor without losing recorded money. Test split cash/card, card success with save failure, app restart, simultaneous checkout, pending rounds, moved tables, separate bills, wrong tender and cross-shift refund.
- [ ] Verify permission and audit history for voids, kitchen removals, discounts, overrides, refunds, cash drawer, reopening bills, payment edits and cash discrepancies. Reconcile sales, tenders, change, refunds, shift totals, dashboard and exports. Test offline recovery and cloud replay with no lost or duplicate entries.

### P1 · Restaurant operations and subscriptions

- [ ] Walk through seating, ordering, preparation, serving, requesting the bill, settlement, cleaning and availability. Evaluate which stages need explicit controls. Distinguish seating duration, last order and bill wait. Verify section changes, table moves, ownership, waiter reassignment and shift handover.
- [ ] On waiter devices test Wi-Fi loss, unsent drafts, stale floor indicators, simultaneous edits, unavailable items and safe recovery. In the kitchen check station routing, drinks, additions, cancellations, partial readiness, preparation timers, pickup alerts and printer recovery.
- [ ] Review stock deductions, low-stock warnings, purchasing, returns, waste and void adjustments. Check dashboard net sales, completed/cancelled/refunded orders, waiting orders, occupancy, average value, popular items, cash discrepancies and active shifts against fixtures.
- [ ] Review onboarding, trial activation, plan permissions, renewal, expiry, cancellation, export and reactivation without data loss. Verify plan behavior across devices and offline periods.

### P2 · Sales and acquisition

- [x] Inspect Super Admin LeadsView.vue for lead owner, follow-up date, last contact, demo, lost reason, estimated value and conversion reporting. Record existing behavior before proposing additions.
- [ ] Check whether the landing page explains price, benefits, hardware, offline use, demo, trial and contact. Test unavailable content, retry and fallback contact. Assess demo flows for menu, waiter and cashier.

## H · Release evidence and completion

- [ ] Test AR and EN, direct loads and language switching. Web widths include 360, 390, 560/561, 760/761, 900/901, 1023/1024 and 1440. Desktop POS includes 1024×768, 1366×768 and 1920×1080. Test waiter phones/tablets, light/dark where supported and text scaling.
- [ ] Cover long and mixed-language text, empty/loading/error states, keyboards, keyboard-only operation, narrow dialogs, drawers, zoom, scrolling, permission restrictions and connection loss. No clipped actions, accidental horizontal page scrolling, overlapping text or reversed numeric identifiers.
- [ ] Run project-defined web lint, builds, component and browser tests, API tests, Flutter analysis, widget/golden and relevant integration suites. Record exact commands, revision, environment and results. Never mark a blocked or unrun check as passed.
- [ ] Deliver a route-by-route matrix, before/after screenshots, crop versus saved comparisons, regression results, remaining risks and decisions required. For each defect include priority, route, role, viewport, locale, expected/actual behavior, evidence and owner. Keep operational proposals separate from completed changes.
