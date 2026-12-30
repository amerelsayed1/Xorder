# Home button on the till, and order types hidden until a shift opens — pos-home-button-shift-gate

Status: **proposed** · 2026-12-28 · Source: the owner, 2026-12-28, with a screenshot of the cloud till's screen after sign-in: "This should be the home screen and make home in appbar, if shift not started hide the buttons" · Verified against: monorepo `2ca772c0`

Paths are relative to `apps/xorder-pos/packages/shared_module/`.

## 1. Summary
The screen the till shows after sign-in (logo, "بدء الوردية", and the صالة / تيك أواي / دليفري buttons) is the till's **Home**. Two changes: every selling screen gets a visible **Home** button that every cashier can see, and on Home the order-type buttons are **hidden** (not dimmed) until a shift is open.

## 2. Why
- The dimmed order-type buttons look usable before a shift, and the owner wants them out of the way until selling is possible.
- Today the only way back to Home from the sale screen is the Escape key, and only for unseated orders on a branch with more than one order type (`lib/app/router.dart:516-528`). There is no button. The floor shows "back to till" only when the branch has no Home (`lib/features/floor/floor_screen.dart:325-333`).
- The window's top menu bar does have a Home item ("لوحة التحكم"), but it is Admin Mode's back-office dashboard, and the bar is hidden from cashiers (`lib/app/app.dart:276-279, 326-331, 344-350`).
- **Venue models:** restaurant and café with several order types (helps). Food truck and cloud kitchen selling one way skip Home already (`router.dart:170-185`) and are unchanged.

## 3. Goal and success
A cashier in the middle of selling taps Home and is back on the Home screen without losing an order. Before a shift starts, Home shows only sign-in details, Start shift and (for permitted users) Close the day.

## 4. Users, roles and permissions
Whoever is signed in at the till. No new permission; Start shift stays gated by `shift.open` and the licence (`lib/features/home/home_screen.dart:157, 163`), Close the day by `day.close`. Nobody gains or loses access.

## 5. Today
| Fact | Where |
|---|---|
| The screen in the owner's screenshot is `HomeScreen` (route `/home`); after sign-in the till already lands there. | `lib/features/home/home_screen.dart:50`; `lib/app/router.dart:191-207, 426` |
| Order-type buttons `home-type-<wire>` are shown dimmed and disabled before a shift: `onPressed: shiftOpen ? … : null`. | `home_screen.dart:309-340, 336` |
| They show when `shiftOpen \|\| types.length > 1`, with the line "ابدأ وردية لتبدأ البيع." (`home-start-shift-to-sell`). | `home_screen.dart:186, 295-307` |
| Shift state is `shiftProvider`; open = a shift is loaded. | `lib/app/providers.dart:2520`; `home_screen.dart:156` |
| The sale screen's own top bar `PosTopBar` (session, lock, order-type switch) is seen by every cashier; it has no Home. | `lib/features/sale/widgets/pos_top_bar.dart:18-31`; `sale_screen.dart:672` |
| Leaving the sale with a seated ticket parks it on its table (`leaveSaleTo`). | `router.dart:142-150` |
| The floor's close goes to Home when the branch has a choice, else Start. | `router.dart:450-452` |
| Same screens serve the cloud and offline flavours. | `apps/xorder_pos_cloud/lib/main.dart:10`; `apps/xorder_pos_offline/lib/main.dart:10` |
| No till-level "Home" string exists; `tabHome` is "Dashboard" / "لوحة التحكم" for the back office. | `lib/core/l10n/app_strings.dart:1644, 6921, 12665` |
| Test pinning today's dimmed buttons: "Start shift is offered, and the order types wait for it". | `test/features/home_screen_test.dart:280` |

## 6. Scope
**In:** hide order types before a shift on Home; a Home button on the sale screen's top bar and on the floor screen, for everyone signed in; strings EN+AR.
**Out:** the window's top menu bar and Admin Mode's dashboard button (unchanged); the sign-in and lock screens; the waiter handheld app; any cloud change.

## 7. Behavior and business rules
- **BR-1 Hidden before a shift.** On Home, with no open shift, the order-type buttons and the "start a shift to sell" line are not shown at all. Start shift, its help line, sign-in details, Sign out and Close the day (when permitted) stay. This **replaces** the earlier decision in `pos-signin-first-home` Q2 ("disabled with reason").
- **BR-2 Shown once a shift is open,** exactly as today (order, names, number keys).
- **BR-3 Home button for everyone.** The sale screen's top bar and the floor screen show a **Home** button (new string, e.g. "Home" / "الرئيسية") whenever the branch has a Home screen (`hasChoice`). (Decision D1.)
- **BR-4 Nothing is lost.** Home from the sale screen goes through `leaveSaleTo`: a seated ticket is parked on its table; an unseated ticket stays in the cart (existing rule).
- **BR-5 One way of selling = no Home.** A branch with one order type keeps going straight to selling; no Home button is shown (existing `hasChoice` rule).

## 8. Acceptance criteria
- **AC-1** Given a signed-in user and no open shift on a branch with 2+ order types, when Home shows, then no `home-type-*` button and no `home-start-shift-to-sell` line are present, and `home-start-shift` is.
- **AC-2** Given an open shift, when Home shows, then the order-type buttons show and work as today.
- **AC-3** Given the sale screen on a branch with 2+ order types, then a Home button is visible to a cashier without `terminal.manage`, and tapping it opens `/home`.
- **AC-4** Given a seated, non-empty ticket on the sale screen, when Home is tapped, then the ticket is parked on its table (the floor shows it busy) and Home opens.
- **AC-5** Given the floor screen on a branch with 2+ order types, then a Home button is visible and opens `/home`.
- **AC-6** Given a branch with one order type, then no Home button appears on the sale screen or floor.
- **AC-7** The Home label reads correctly in Arabic (RTL) and English.

## 9. Edge cases and failure modes
- **Shift closed on another screen / shift state still loading:** while `shiftProvider` is loading, treat as no shift (buttons hidden) to avoid a flash of usable buttons. **UNVERIFIED** how Home renders during loading today.
- **Offline:** no network involved; works the same.
- **Order types changed in the back office while on Home:** buttons follow `branchOrderTypesProvider` as today.
- **Tenant, money, licence:** not touched.

## 10. Impact
POS shared module only: `home_screen.dart`, `pos_top_bar.dart` (or the sale screen around it), `floor_screen.dart`, `router.dart` wiring, `app_strings.dart` EN+AR; tests. No API, contract, schema or cloud change. Both flavours get it in the next POS build. Docs: `pos-home-screen` and `pos-signin-first-home` (status there is stale: "proposed" though built, evidence paths lack the `packages/shared_module/` prefix).

## 11. Dependencies, known gaps, risks
- Changes a rule decided earlier (signin-first Q2), now overridden by the owner.
- The top bar is already busy (order-type switch, lock); placement must fit at the till's smallest supported width — **a person checks**.

## 12. How it will be tested
| AC | Test |
|---|---|
| AC-1, AC-2 | widget: `test/features/home_screen_test.dart` (update the test at `:280`) |
| AC-3, AC-4, AC-6 | widget/flow: `test/features/home_flow_test.dart` (cashier without `terminal.manage`; parked seated ticket) |
| AC-5 | widget test of the floor screen |
| AC-7 | localisation test + **a person looks** at Arabic on a real till |

## 13. Decisions and open questions
**Decided (2026-12-28, owner):**
- D1 Home goes on the till's own bars (sale screen and floor) for everyone, not in the window's menu bar.
- D2 Before a shift the order-type buttons are hidden, not dimmed (overrides `pos-signin-first-home` Q2).

**Open:** none blocking. Suggestion (not asked for): a keyboard shortcut for Home, like Escape today.

Next: `/implement pos-home-button-shift-gate`. No migration, contract, payment or permission change; approval of the plan only.
