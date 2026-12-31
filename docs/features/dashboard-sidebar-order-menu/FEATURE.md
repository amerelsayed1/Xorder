# Dashboard side menu: folded by default, one Orders menu — dashboard-sidebar-order-menu

Status: built, committed locally, not deployed (2026-12-28) · Source: owner's request, "make this default collapse not expanded, For order make menu for it contain anything related to orders" · Verified against: monorepo `456542f0` + working tree

## Behavior
- **BR-1** Menu sections start folded. The section holding the current page is always open.
- **BR-2** A section opened by hand stays open in that browser until it is closed (localStorage `xorder.nav.collapsed`).
- **BR-3** "Order Management" / "إدارة الطلبات" holds Orders, POS orders and Tables. Each keeps its own plan and permission gate; the section is hidden when none is available.
- **BR-4** While folded, the section heading shows the new-orders badge.
- **BR-5** Dashboard is a plain link above the sections; the "Main" heading is gone.

Tables is included because the page shows live occupancy and open orders (implementer's reading of "anything related to orders"). Supplier purchase orders stay under Inventory & purchasing.

## Scope
Restaurant dashboard only. Super Admin uses the same component but no sections, so it is unchanged. No API, database, permission or POS change. All venue models: a venue without tables or POS sees only the entries its plan has.
