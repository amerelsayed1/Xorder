# Changelog — dashboard-pos-orders

- 2026-12-27 — Built (uncommitted). Migration `2026_12_27_000100` (waiter and waiter shift on orders, 4 indexes, no FKs: quiet-hour deploy). `GET dashboard/pos/orders`, `/filters`, `/export`. The Orders page, its counts, export and badge no longer include till or waiter orders (reverses S2-1). The Orders menu item is hidden for POS-only plans. New Vue page `PosOrdersView.vue`. API 1,644 passed, Vue 124 passed, builds 3/3.
- 2026-12-27 — Plan approved; owner answers D5–D9.
- 2026-12-26 — Described.
