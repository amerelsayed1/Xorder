# Test report — dashboard-sidebar-sticky-footer

2026-12-27 · Change: CSS only in `apps/xorder-cloud/packages/ui/src/SakaiLayout.vue` (uncommitted, on top of `3caa61f5`) · Environment: macOS, Node with pnpm 9.12.0, built-in browser pane

## Automated
| Command | Result |
|---|---|
| `cd apps/xorder-cloud && npx -y pnpm@9.12.0 test` | Test Files 16 passed (16); Tests 120 passed (120) |
| `cd apps/xorder-cloud && npx -y pnpm@9.12.0 build` | `@xorder/landing`, `@xorder/menu`, `@xorder/web` built; Tasks: 3 successful, 3 total |

No layout test exists; jsdom computes no layout, so these prove only that nothing else broke.

## Browser measurements (harness)
The `web` dev server (port 5180) was started. Signing in needs a local database and credentials, which were not used. Instead, on the login page, the **real stylesheet** of `SakaiLayout.vue` (fetched raw from the dev server) was applied to a sidebar with the component's markup: search box, a `ul.sakai-menu` of 40 or 3 items, and the footer. The positions were then measured with JS.

| AC | Case | Result |
|---|---|---|
| AC-1, AC-2 | 1024×768, Arabic (RTL), 40 items | Footer bottom = sidebar bottom = 768. Menu scrolls (`scrollTop` 500). Sidebar `scrollTop` stays 0. Search box top stays 80, footer top stays 722. |
| AC-1, AC-2 | 1024×768, English (LTR), 40 items | Same; sidebar at left 0–268. |
| AC-3 | 3 items | Footer still at the bottom (768); the menu does not scroll. |
| AC-4, AC-5 | 375×812, RTL, dark | Footer bottom = 812, the list scrolls, the sidebar does not; dark background `rgb(24, 24, 27)`. Screenshot checked. |
| Control | **Old CSS**, same 40 items at 768 high | Footer bottom at 1926: off screen. This confirms the bug the change fixes. |

## Not covered
- The real signed-in dashboard was not opened (no local credentials). A person should look once at a long menu in both portals.
- AC-6 (search results) was not measured separately. Results render in the same `ul.sakai-menu`, so the same rule applies.
- The expand animation of collapsible groups inside the now-scrolling list, and the mobile drawer's slide animation, were not exercised.
