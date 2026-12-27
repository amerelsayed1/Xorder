# Test plan — dashboard-sidebar-sticky-footer

| AC | Test | Kind |
|---|---|---|
| AC-1 footer visible with a long menu | Browser measurement: footer bottom = sidebar bottom, inside the viewport | browser (harness), person |
| AC-2 only the list scrolls | Browser measurement: list `scrollTop` changes, sidebar `scrollTop` 0, search and footer positions unchanged | browser (harness) |
| AC-3 short menu | Browser measurement with 3 items: footer at the bottom | browser (harness) |
| AC-4 mobile drawer | Same at 375×812 with the drawer open | browser (harness) |
| AC-5 RTL and dark | Same in `dir=rtl` and dark; screenshot | browser (harness), person |
| AC-6 search results | Same `ul.sakai-menu` element; covered by the AC-2 rule | **gap**: not measured separately |
| Regressions | `pnpm test` (Vitest) and `pnpm build` | automated |

Gap: no automated layout test (jsdom has no layout); a person checks the signed-in dashboard once.
