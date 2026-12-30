# Technical design: Roles, capabilities and gates

Verified against: 2026-10-20 · cloud `main 06bc8e3` · POS `main d592db8` (uncommitted files in both repos are documentation, agent/script files and two POS files outside this feature; none is cited as evidence unless stated). Core state: `drafted` (author self-check, mechanical citation check; five independent passes (rounds 1-5), criterion not met: `docs/validation/2026-10-20-batch1-*-report.md`). Path prefixes: `C:` = `apps/xorder-cloud/apps/api/`, `P:` = `apps/xorder-pos/`, `W:` = `apps/xorder-cloud/apps/web/`, `K:` = `apps/xorder-cloud/packages/`, `A:` = `apps/xorder-cloud/apps/`.

## Architecture and modules
Enums (`Capability`, `TenantCapability`, `RoleEnum`, `Feature`) → gates in `AppServiceProvider` → middleware aliases in `bootstrap/app.php` → route groups → controllers/requests; `Role` model + `TenantRoleService` for tenant roles; Vue mirrors via `useCaps` and `ROLE_CAPS`.

## Cloud implementation
| Layer | Files |
| --- | --- |
| Enums | `C:app/Enums/Capability.php`, `TenantCapability.php`, `RoleEnum.php`, `Feature.php` |
| Gates | `C:app/Providers/AppServiceProvider.php:118-164` |
| Middleware | `C:app/Http/Middleware/EnsureRole.php`, `EnsureFeatureEnabled.php`, `EnsureSubscriptionAllowsWrites.php`; aliases `C:bootstrap/app.php:57-63` |
| Role CRUD | `C:app/Http/Controllers/Dashboard/RoleController.php`, requests `StoreRoleRequest.php`, `UpdateRoleRequest.php`, `Concerns/GrantsTenantCapabilities.php`, resource `RoleResource.php` |
| Services | `C:app/Services/TenantRoleService.php`, `TenantUserService.php` (`reassignRole`), `PlanEntitlementService.php`, `RestaurantFeatureService.php` |
| Models | `C:app/Models/Role.php`, `User.php` |

## Web frontend implementation
| App | Files | Notes |
| --- | --- | --- |
| `apps/web` | `W:src/pages/dashboard/RolesView.vue`, `RoleForm.vue`, `W:src/lib/capabilities.js`, `useCaps.js`, `W:src/router/index.js:260-291` | matrix vs list layout; implied views locked |
| shared client | `K:api-client/src/auth.js:12-71` | `ROLE_CAPS`, `can()`, `isReadOnly` |

## Desktop POS implementation
`P:lib/domain/models/permissions.dart` (keys, rename map, risk levels, system role templates), `P:lib/domain/services/permission_resolver.dart`, `P:lib/data/cloud/bootstrap_seeder.dart:465-487`.

## Source references
See `FEATURE.md`.

## State and data flow
Roles in `roles` (JSON capabilities); staff point at them with `role_id`; tills receive resolved capability strings.

## Local persistence and caching
POS `pos_staff.capabilities`, `pos_roles`.

## Offline operation and synchronization
A till applies capability changes from a downloaded bundle whose `pos_config_version` is newer than the one it holds (`FEATURE.md` POS paragraph); consequences for role edits: `BEHAVIORAL_ANALYSIS.md` I.

## Dependencies
Plans/features (`PlanEntitlementService`), subscription state.

## Failure handling and observability
403/404/422 JSON; `RoleController` has no explicit audit call (grep), but `Role` uses the `Auditable` trait (`C:app/Models/Role.php:21`) which records model created/updated/deleted events.

## Platform-specific behavior
None.

## Compatibility and rollout
Compatibility notes (what adding or removing a capability touches) are a lead: `BEHAVIORAL_ANALYSIS.md` K.

## Plan: quick role presets on the Add role page (2026-12-28)
Status: IMPLEMENTED 2026-12-28 as planned; the owner approved all six presets that day. Uncommitted, on top of `456542f0`.

**Goal.** On `/admin/team/roles/create`, one click on a common job fills the role names and ticks its permissions; the user can edit everything before saving. Frontend only: no API, schema, contract or permission-enforcement change. Nothing is saved until the user presses Add role.

**Presets** (names follow the till's `SystemRoles`, `apps/xorder-pos/packages/shared_module/lib/domain/models/permissions.dart`; Waiter follows the preset in `docs/features/waiter-app/TECHNICAL.md` WS5):

| Preset | Permissions |
| --- | --- |
| Manager / مدير | `orders.view/update`, `bills.view/update`, all `menu.*`, all `tables.*`, `branches.view`, `customers.view/create`, `reviews.view/update`, `analytics.view`, `reports.view`, `settings.view/update`, and the Supervisor `pos.*` set |
| Supervisor / مشرف | `orders.view/update`, `bills.view/update`, `menu.view`, `tables.view`, `customers.view/create`, `reports.view`, `pos.operate/discount/price_override/void/refund/shift_open/shift_close/cash_movement/reprint` |
| Cashier / كاشير | `menu.view`, `customers.view/create`, `pos.operate/shift_open/shift_close/reprint` |
| Waiter / نادل | `pos.operate` |
| Inventory manager / مسؤول المخزون | all `menu.*`, `purchase.manage`, `reports.view` |
| Accountant / محاسب | `menu.view`, `orders.view`, `reports.view` |

In no preset: `staff.*`, `finance.accounts`, `pos.provision`, `pos.settings.order_types.manage`.

**Assumptions (approved with the plan).** The till and cloud vocabularies do not map 1:1. `catalogView` → `menu.view`, `catalogManage` → `menu.*` and `orderViewAll` → `orders.view` are choices, not an existing mapping. `customers.create` implies `customers.view`, so a cashier can open the customer list. `pos.cash_movement` also lets its holder open the drawer without a sale on the till. The accountant omits reprint because `pos.reprint` implies `pos.operate`. The dashboard entries for bills, reviews and tables on Supervisor/Manager have no till equivalent.

**Acceptance criteria**
- QR-1: The create page offers the presets; the edit page does not.
- QR-2: Choosing one replaces the ticked permissions with exactly the preset plus implied views, all still editable.
- QR-3: It fills English and Arabic names when blank or still holding another preset's name; a typed name is never overwritten.
- QR-4: A preset is offered only if the signed-in user holds every permission in it, so it cannot cause a `role_capability_above_self` error or silently give a reduced role.
- QR-5: English and Arabic, RTL, both themes, keyboard operable.

**Change.** New `W:src/lib/rolePresets.js` (data and pure functions) and `rolePresets.test.js`; a card in `RoleForm.vue`; strings in both locales of `K:ui/src/i18n/index.js` (already has unrelated uncommitted edits; add lines only).
**Tests.** Vitest: every preset value is an active case parsed from `TenantCapability.php`; QR-2, QR-3, QR-4 logic; both-locale labels. Then `pnpm test`, `pnpm --filter @xorder/web build`, and a manual preview for QR-1 and QR-5.
**Venues.** Helps all four models; Waiter is irrelevant to counter-only cafés, food trucks and cloud kitchens and can be ignored.
**Rollback.** Revert the frontend change; saved roles are ordinary custom roles.
