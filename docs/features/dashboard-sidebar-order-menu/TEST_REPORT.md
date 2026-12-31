# Test report — dashboard-sidebar-order-menu

2026-12-28, on `456542f0` + working tree.

| Command (in `apps/xorder-cloud`) | Result |
|---|---|
| `npx -y pnpm@9.12.0 test` | Test Files 19 passed (19); Tests 142 passed (142) |
| `npx -y pnpm@9.12.0 build` | Tasks: 3 successful, 3 total |

Browser: real dashboard code on a local dev server, with a **stub API** (not the Laravel API).
- Fresh browser, Arabic, on Dashboard: all 7 sections folded; Orders heading shows badge 1.
- Opened by hand: Orders lists Orders, POS orders, Tables. An opened Menu section stayed open after reload and closed on click.
- English, on Tables: only Order Management open.
- 375x812, Arabic: drawer shows the same folded menu.

Not covered: dark theme, a limited staff role in the browser (gates covered by unit tests), the real API.
