# Technical plan — dashboard-sidebar-sticky-footer

Status: **built, uncommitted** · plan approved and built 2026-12-27 · Spec: `FEATURE.md` (AC-1…AC-6) · Verified against: monorepo `3caa61f5`

## Re-checked in source
- `packages/ui/src/SakaiLayout.vue:167-262`: `<aside class="sakai-sidebar">` holds three children: the search box `.sakai-search` (`:169`, only when `searchable`), **one** `<ul class="sakai-menu">` (search results `:177` *or* the menu `:192`, never both), and the footer `.sakai-profile-side` (`:255`).
- `:304-306` `.sakai-sidebar` is the scroll box (`display:flex; flex-direction:column; overflow-y:auto`), so everything scrolls together. `:307` `.sakai-menu { flex: 1 }` already pushes the footer down on short menus.
- `:293-295` the footer uses `margin: 0 -16px -16px` to sit flush against the sidebar's 16 px padding.
- `:376-385` the mobile drawer only changes `transform`/`visibility`, not layout. So the same fix covers it.
- Both portals use this component (`AdminLayout.vue:5`, `DashboardLayout.vue:5`). No spec discrepancy found.

## Change (one file, CSS only, no markup)
`apps/xorder-cloud/packages/ui/src/SakaiLayout.vue`, `<style>`:
1. `.sakai-sidebar`: `overflow-y: auto` → `overflow: hidden` (the aside stops scrolling as a whole).
2. `.sakai-menu`: add `min-height: 0; overflow-y: auto; overscroll-behavior: contain; margin-inline: -16px; padding-inline: 16px;`. The menu list becomes the only scrolling part. The negative margin and matching padding keep the items where they are today and put the scrollbar at the sidebar's edge, as now. The padding also keeps focus rings from being clipped.
3. `.sakai-search` and `.sakai-profile-side`: add `flex: none` so they never shrink.

Nothing else changes: menu items, search, badges, the RTL drawer quirk fix, and footer contents stay as they are (BR-3).

## Reuse and regressions to protect
- Group and submenu expand animation inside the list (`.sakai-submenu-wrap`). It now animates inside a scroll box; check that it still opens fully.
- Search results replace the list in the same `<ul class="sakai-menu">`, so AC-6 comes with the same rule.
- The drawer's slide and `visibility` transition (`:376-385`) are untouched.

## Domain, data, contract
Not applicable: a layout-only change. No API, schema, permission, translation or POS impact. It serves all venue models equally.

## Verification
| AC | How |
|---|---|
| AC-1, 2, 3, 6 | In the browser preview (`web` from `.claude/launch.json`, dashboard on a `*.localhost` subdomain): measure with JS that the footer's bottom equals the sidebar's bottom and is inside the viewport, that `.sakai-menu` has `scrollHeight > clientHeight` on a short window, and that scrolling the menu leaves the footer's and search box's positions unchanged. Same with a search query typed. |
| AC-4 | The same checks at 375 px width with the drawer open. |
| AC-5 | The same in Arabic (RTL) and dark theme, plus a screenshot. |
| Build and regressions | `cd apps/xorder-cloud && pnpm test` (Vitest, 120 tests today) and `pnpm build` (3 apps). |

**Not automated:** there is no layout test in the repo, and jsdom computes no layout. So the AC checks are browser measurements done once by me, plus screenshots for you to look at. I will not add a test framework.

## Stages and rollback
One stage. Rollback = revert the CSS lines in this one file.

## Approvals
- Building this: your go.
- Committing and anything reaching `xorder-cloud` `main`: separate approval, after `/release-check`.

## Open questions
None.
