# XOrder audit — restaurant dashboard (tenant `mahsoub-restaurnt`) — 2026-11-24

**Scope:** owner view of the restaurant dashboard on the local Docker stack (`http://mahsoub-restaurnt.localhost:8080/admin`, user `owner`), plus the public menu it links to. Driven in the built-in browser; API responses read with the owner's own token. Local data only; nothing touched on production.
**Not covered:** the cashier-only role, Super Admin, the desktop till, sync cadence, the Arabic/English toggle, and anything that needs the plan features to be on (see S2-1). `scripts/check.sh`, `php artisan test` and `pnpm build` were not run.

## Verdict
This local dashboard cannot be shown to a restaurant as is, mainly because the owner sees roughly half the product: the tenant's real features don't match its plan. The diner-facing menu works on the tenant address; only the dashboard's "View menu" link goes to the wrong host. Most of the "missing" pages exist in code and are hidden or erroring because of tenant data, not missing code.

## Findings

### S3-0 (was S1-1, corrected) The dashboard's "View menu" link opens a page that never loads
- **Correction:** I first reported the public menu as broken. It is not. After rebuilding the local stack from the current branch, the menu loads normally at `http://mahsoub-restaurnt.localhost:8080/menu/` (restaurant name, categories, items all render).
- **What is still wrong:** the owner's "عرض القائمة" button and the dashboard link point at `http://localhost:8080/r/mahsoub-restaurnt?preview=1`, the landing host. There the page sits on the splash logo: no API call is made and the menu fonts (`/menu/fonts/*.woff2`) come back as HTML (`text/html`, "invalid sfntVersion"). The menu is only served correctly on the tenant subdomain.
- **Likely cause:** the local `APP_URL` is `http://localhost:8080` and the link is built from it, instead of the tenant's own host. Production uses real subdomains, so it may not happen there — to verify.
- **Fix:** api/config. Build the preview link from the tenant host, or serve `/menu/` and `/r/<slug>` correctly on the landing host.

### S2-1 The plan says "Restaurant Pro" but only one feature is actually enabled
- **Who it hurts:** the owner, who sees no Tables, Reviews, Reports, Devices, Taxes or Receipt pages.
- **Where:** `restaurants.subscription_plan` vs `restaurant_features`.
- **Evidence:** `plans` row 3 "Restaurant Pro" lists `qr_menu, internal_reviews, product_analytics, multi_branch, guest_paging, system_ordering, dine_in, table_management, bill_requests, pickup, delivery`. `restaurant_features` for restaurant 1 has one row: `whatsapp_ordering`. `GET /api/dashboard/tables`, `/dining-areas`, `/reviews`, `/reports/products-by-time` all return 403 "This feature is not enabled for your restaurant." The sidebar has 12 links; no Tables, Branches, Devices, Reports, Purchasing or Inventory.
- **Why:** features come from `restaurant_features`, not from the plan label. This tenant's rows were never filled in from the plan (data/config).
- **Fix:** data/config, then api. Decide whether assigning a plan should enable its features automatically; if so make the plan-assign path write them.

### S2-2 `pos` and `purchasing` are in no plan at all
- **Where:** `plans.feature_keys` for all three plans; `app/Enums/Feature.php` defines `pos` and `purchasing`.
- **Evidence:** none of "Menu Starter", "Menu Plus", "Restaurant Pro" lists `pos` or `purchasing`. So Devices (`/admin/settings/devices`), Taxes, Payment methods, Receipt, Suppliers, Stock and Waiter shifts can only be reached by enabling the feature on the tenant by hand. This matters because the cloud POS needs `pos` to be paired.
- **Fix:** config. Add `pos` (and `purchasing` where intended) to the plan that should include the till.

### S3-1 Gated pages open directly show "Something went wrong" instead of a plan message
- **Who it hurts:** an owner who follows a bookmark or link.
- **Evidence:** by direct URL these render the page shell, then the generic error and a Retry button, even though the server says plainly "not enabled": `/admin/settings/devices`, `/admin/reports/products`, `/admin/reviews`, `/admin/purchasing/suppliers`, `/admin/inventory/stock`, `/admin/settings/taxes`, `/admin/settings/payment-methods`, `/admin/settings/receipt`, `/admin/team/waiter-shifts`. Only `/admin/tables` says "not included in your plan" (known F15), and even that page still shows 0 tables with a Create button and filters.
- **Why:** the 403 body is not mapped to the plan sentence on these views, and the route guard mirrors only capability, not feature.
- **Fix:** web. One shared "feature not in plan" state used by every gated view, and a route guard on `meta.feature`.

### S4-1 Empty states say nothing
- **Evidence:** `/admin/settings/branches` shows "0 فرع" with no message or Create hint; `/admin/settings/dining-areas` shows "0 منطقة" and nothing else; `/admin/extras` shows an empty library. The home card "الأقسام 4" links to categories fine.
- **Fix:** web, copy.

### S4-2 `/admin/plan` page body was empty on first load
- **Evidence:** `get_page_text` on `/admin/plan` returned only the heading and subtitle (the API `/api/dashboard/plan` answered 200). Not reproduced twice; may be a load-timing artefact. Treat as a hunch.

## Worked well
- Login, session and redirect to `/admin` work with the username, not the email.
- Home, Orders, Items (13), Categories (4), Customers (2), Insights, Users, Roles and Settings → Profile all load with data and no errors.
- Arabic is the default and the layout is right-to-left.
- The server refuses gated features correctly (403, clear message) — the problem is only how the web app shows it.

## Suggested order of work
1. **S2-1 / S2-2** fix the tenant's features and the plans' feature lists, then re-walk the dashboard with Tables, Devices and Reports visible.
2. **S3-1** one shared "not in your plan" state, plus the route guard.
3. **S3-0** the "View menu" link host.
4. **S4** empty-state copy.
5. A second pass: cashier-only role, Super Admin, and the POS flows (pairing → sale → dashboard), which need S2-2 fixed first.

## Update — local tenant features enabled (2026-11-24)
All 15 feature keys were enabled for the local tenant `mahsoub-restaurnt` (data change in `restaurant_features`, local database only). Result: the sidebar grew from 12 to 18 links, the five 403 endpoints now answer 200, and all 12 previously erroring pages load. With features on, the empty states are sensible ("no branches yet, add the first branch", "add a branch first"), so S4-1 is mostly a plan-gating issue. S2-1, S2-2 and S3-1 are unchanged as findings about the product: the plan-to-feature link, `pos` missing from every plan, and the generic error shown when a feature is off.
