# Technical — dashboard-sidebar-order-menu

- `apps/xorder-cloud/packages/ui/src/SakaiLayout.vue`: `sectionOpen()` is true only when the stored value is `false` (opened by hand) or the section holds the current page. Same storage key; no migration.
- `apps/xorder-cloud/apps/web/src/pages/dashboard/nav.config.js`: `home` is a flat item; section `orders-group` replaces `main`.
- `apps/xorder-cloud/packages/ui/src/i18n/index.js`: reuses `nav.group_orders`; unused `nav.section_main` removed (en, ar).

Rollback: revert these files.
