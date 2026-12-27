# Dashboard side menu: footer stays in view — dashboard-sidebar-sticky-footer

Status: built, uncommitted (2026-12-27) · described 2026-12-26 · Source: the user's request, "Side menu in the cloud dashboard shod have the footer sticky" · Verified against: monorepo `3caa61f5`

## 1. Summary
The footer of the dashboard's side menu (the signed-in person's name and the sign-out button) stays pinned at the bottom of the side menu. Only the menu list between the search box and the footer scrolls.

## 2. Why
The whole side menu scrolls as one block, so with a long menu (a restaurant with POS, purchasing and settings) the footer is pushed below the fold and sign-out disappears until the person scrolls. Affects every venue model and both portals.

## 3. Goal and success
On any screen height, with any menu length, the footer is visible without scrolling, and the menu list scrolls on its own.

## 4. Users, roles and permissions
Everyone who uses the dashboard: restaurant owners and staff, and Super Admin (both layouts use the same component, `AdminLayout.vue:5`, `DashboardLayout.vue:5`). No permission change.

## 5. Today
- The side menu is `<aside class="sakai-sidebar">` in `packages/ui/src/SakaiLayout.vue:168-262`: search box (`:169`), menu list (`:177`, `:192`), footer row `.sakai-profile-side` (`:255`).
- The `aside` itself is the scroll container: `position: fixed; … display: flex; flex-direction: column; overflow-y: auto` (`SakaiLayout.vue:304-306`), so the footer scrolls with the list.
- The footer row is styled to sit at the bottom edge (`:292-296`) but is not pinned.
- Below 1024 px the side menu is a slide-in drawer (`:376-385`).

## 6. Scope
**In:** the side menu layout in `SakaiLayout.vue`, for both portals, desktop and mobile drawer, LTR and RTL, light and dark.
**Out:** changing what the footer shows; the top bar; menu contents.

## 7. Behavior and business rules
- **BR-1** The search box stays at the top, the footer stays at the bottom, and only the menu list scrolls between them.
- **BR-2** The same in the mobile drawer.
- **BR-3** No change to menu items, search results, or footer content.

## 8. Acceptance criteria
- **AC-1** Given a menu taller than the window, when the page loads, then the footer is visible at the bottom of the side menu without scrolling.
- **AC-2** Given the same, when the person scrolls the menu, then the list scrolls and the search box and footer do not move.
- **AC-3** Given a short menu, then the footer still sits at the bottom of the side menu (no gap under it).
- **AC-4** Given the mobile drawer (below 1024 px), then AC-1 to AC-3 hold inside the drawer.
- **AC-5** Given Arabic (RTL) and dark theme, then the layout is the same, mirrored.
- **AC-6** Given search results longer than the window, then the results list scrolls and the footer stays visible.

## 9. Edge cases and failure modes
Very short windows (landscape phone): the list area may be only a few rows tall; it must still scroll. Long names in the footer must not push the sign-out button out (already `flex: 1` on the name, `:297`). Offline, tenant, plan: not applicable.

## 10. Impact
`packages/ui/src/SakaiLayout.vue` only (CSS and possibly one wrapper element). Builds of `apps/web`. No API, data, permission or contract change. No translation change.

## 11. Dependencies, known gaps, risks
Low risk. The RTL drawer has a known overflow quirk handled with a delayed visibility transition (`:376-382`); the change must keep it.

## 12. How it will be tested
`pnpm build` of the web app; a person checks AC-1 to AC-6 in the browser at desktop and phone widths, Arabic and English, light and dark. No automated layout test exists for the dashboard.

## 13. Decisions and open questions
Decided (2026-12-26, owner): the footer is sticky. Open: none.

Next: `/implement dashboard-sidebar-sticky-footer`. Needs approval only for reaching `xorder-cloud` `main`.
