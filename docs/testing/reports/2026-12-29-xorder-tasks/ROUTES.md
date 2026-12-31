# Dashboard and Super Admin routes (agent B)

Read from `apps/web/src/router/index.js`, `pages/dashboard/nav.config.js`, `pages/dashboard/settings/settings.config.js`, `pages/admin/AdminLayout.vue` and the pages, 2026-12-29.

- **Capability**: the router sends a user without it to the portal home. The API is the real gate.
- **Plan feature**: only hides the menu entry (the API still refuses). A direct link opens the page, which then shows its own error or "not in your plan" state. The restaurant owner has every capability.
- **Empty** = what the page shows with no rows. **Hidden** = dialogs and confirmations that must be opened by hand. "confirm" is the shared `ConfirmDialog`.
- Every list also has a loading skeleton and an error state.

## Both hosts
| Route | Component | Gate | Hidden |
|---|---|---|---|
| `/login` | `LoginView` (agent A) | guests only | error message, password show/hide |

## Restaurant: `http://<slug>.localhost:5280/admin/...`
| Route | Component | Capability | Plan feature | Empty state | Hidden dialogs |
|---|---|---|---|---|---|
| (index) | `HomeView` | none | cards follow features | no shift, staff with no rights | set-up checklist (dismissible) |
| `insights` | `InsightsView` | `analytics.view` | parts: `system_ordering` | no views, no top items | – |
| `shifts/:id` | `ShiftView` | `analytics.view` | – | – | force close |
| `orders`, `?order=ID` | `OrdersView` | `orders.view` | any of `system_ordering`, `whatsapp_ordering` | no orders, plan | receipt sheet, cancel, payment actions |
| `pos-orders` | `PosOrdersView` | `orders.view` | `pos` | none, none in period, plan | – |
| `tables` | `TablesView` | `tables.view` | `table_management` | no tables | add/edit, QR (`qr_menu`), 3 confirms |
| `items` | `ItemsView` | `menu.view` | – | no items, no match | import, row menu, 2 confirms |
| `items/create`, `items/:id/edit` | `ItemForm` | `menu.create` / `menu.update` | – | – | image picker |
| `categories` | `CategoriesView` | `menu.view` | – | none, no match | add/edit, 2 confirms |
| `extras` | `ExtrasView` | `menu.view` | – | none | add/edit, confirm |
| `menu-popup` | `MenuPopupView` | `menu.view` | – | none | add/edit with preview, confirm |
| `customers` | `CustomersView` | `customers.view` | – | none | – |
| `customers/:id` | `CustomerDetailView` | `customers.view` | – | no addresses, no orders | – |
| `reviews` | `ReviewsView` | `reviews.view` | `internal_reviews` | none | review detail |
| `reports/products` | `ProductPerformanceView` | `reports.view` | `product_analytics` | no sales | – |
| `reports/areas` | `AreasComparisonView` | `reports.view` | `product_analytics` | no sales | – |
| `inventory/stock` | `inventory/StockView` | `purchase.manage` | `purchasing` | none | adjust stock |
| `inventory/stock/:itemId` | `inventory/StockMovementsView` | `purchase.manage` | `purchasing` | none | adjust stock |
| `inventory/items` | `inventory/StockItemsView` | `purchase.manage` | `purchasing` | none, no match | add/edit, confirm |
| `purchasing/suppliers` | `purchasing/SuppliersView` | `purchase.manage` | `purchasing` | none, no match | add/edit, 2 confirms |
| `purchasing/suppliers/:id` | `purchasing/SupplierAccountView` | `purchase.manage` | `purchasing` | no open invoices, payments, statement | – |
| `purchasing/orders` | `purchasing/PurchaseOrdersView` | `purchase.manage` | `purchasing` | none, no match | – |
| `purchasing/orders/new`, `…/:id/edit` | `purchasing/PurchaseOrderForm` | `purchase.manage` | `purchasing` | – | – |
| `purchasing/orders/:id` | `purchasing/PurchaseOrderView` | `purchase.manage` | `purchasing` | – | receive, reason, confirm |
| `purchasing/invoices` | `purchasing/SupplierInvoicesView` | `purchase.manage` | `purchasing` | none, no match | – |
| `purchasing/invoices/new`, `…/:id/edit` | `purchasing/SupplierInvoiceForm` | `purchase.manage` | `purchasing` | – | – |
| `purchasing/invoices/:id` | `purchasing/SupplierInvoiceView` | `purchase.manage` | `purchasing` | no payments | reason |
| `purchasing/payments` | `purchasing/SupplierPaymentsView` | `purchase.manage` | `purchasing` | none, no match | – |
| `purchasing/payments/new` | `purchasing/SupplierPaymentForm` | `purchase.manage` | `purchasing` | no open drawer | – |
| `purchasing/payments/:id` | `purchasing/SupplierPaymentView` | `purchase.manage` | `purchasing` | – | reason |
| `team/users` | `StaffView` | `staff.view` | PIN needs `pos` | none | till PIN, row menu, 3 confirms |
| `team/users/create`, `…/:id/edit` | `StaffForm` | `staff.create` / `staff.update` | – | – | – |
| `team/roles` | `RolesView` | `staff.view` | – | none | move staff to another role, confirm |
| `team/roles/create`, `…/:id/edit` | `RoleForm` | `staff.create` / `staff.update` | – | – | ready-made roles |
| `team/waiter-shifts` | `WaiterShiftsView` | `staff.view` | `table_management` | none | – |
| `settings` | `ProfileView` | `settings.view` (else the first allowed section) | – | – | – |
| `settings/password` | `settings/PasswordView` | none | – | – | – |
| `settings/branches` | `BranchesView` | `branches.view` | `multi_branch` | none | confirm |
| `settings/branches/create`, `…/:id/edit` | `BranchForm` | `branches.create` / `branches.update` | create: `multi_branch`; parts: `table_management` | no Wi-Fi | map |
| `settings/dining-areas` | `DiningAreasView` | `tables.view` | `table_management` | none | add/edit, confirm |
| `settings/qr-codes` | `settings/QrBuilderView` + `qr/DynamicQrPanel` | `settings.view` | `qr_menu` | no dynamic codes | add/edit code, 2 confirms |
| `settings/counter-qr` | `settings/PagerQrView` | `settings.view` | `guest_paging` | – | – |
| `settings/devices` | `PosTerminalsView` | `pos.provision` | `pos` | none | add device, pairing code, 3 confirms |
| `settings/taxes` | `PosMoneyView` | `settings.view` | `pos` | no taxes, no fees | tax, fee, confirm |
| `settings/payment-methods` | `settings/PaymentMethodsView` + `FinancialAccountsPanel` | `settings.view` | `pos` | no methods, no accounts | account add/edit, confirm |
| `settings/receipt` | `PosReceiptView` | `settings.view` | `pos` | – | – |
| `settings/units` | `inventory/UnitsView` | `purchase.manage` | `purchasing` | none | add/edit, confirm |
| `print/qr` (no menu around it) | `qr/QrPrintView` | `settings.view` or `tables.view` | `qr_menu` | nothing to print | browser print |

Redirects: `plan`, `live` → home; `reports` → `reports/products`; `team` → `team/users`; `profile`, `settings/profile` → `settings`; `staff*`, `settings/users*` → `team/users*`; `roles*`, `settings/roles*` → `team/roles*`; `branches*`, `dining-areas` → `settings/…`; `inventory/units` → `settings/units`; `pos/terminals` → `settings/devices`; `pos/money` → `settings/taxes`. Any unknown path → `/admin`.

## Super Admin: `http://admin.localhost:5280/...`
| Route | Component | Capability | Empty state | Hidden dialogs |
|---|---|---|---|---|
| `/` | `admin/DashboardView` | none | – | – |
| `insights` | `admin/InsightsView` | `insights.view` | none | – |
| `restaurants` | `admin/RestaurantsList` | `restaurants.view` | none | row menu, 2 confirms |
| `restaurants/create`, `restaurants/:id/edit` | `admin/RestaurantForm` | `restaurants.manage` | – | wizard steps |
| `restaurants/:id` | `admin/RestaurantDetails` | `restaurants.view` | no plan, licence, tills | 5 confirms, export |
| `users`, `users/create`, `users/:id/edit` | `admin/UsersList`, `admin/UserForm` | `platform_users.manage` | none | 2 confirms |
| `plans`, `plans/create`, `plans/:id/edit` | `admin/PlansList`, `admin/PlanForm` | `plans.manage` | none | confirm |
| `pos/licences` | `admin/pos/LicencesList` | `licences.manage` (Super Admin only) | none | 4 confirms |
| `pos/licences/new` | `admin/pos/ClientKindChoice` | `licences.manage` | – | – |
| `pos/licences/offline`, `pos/licences/create` | `admin/pos/OfflineLicenceForm`, `admin/pos/LicenceForm` | `licences.manage` | – | licence issued |
| `pos/licences/:id` | `admin/pos/LicenceDetails` | `licences.manage` | no activations, no tills | renew, suspend/expire, new key, 4 confirms |
| `leads` | `admin/LeadsView` | `leads.manage` | none | lead detail |
| `audit-logs` | `admin/AuditLogsView` | `audit.view` | none | – |
| `settings/{seo,hero,whatsapp,highlights,features,industries,demo,faq,lead-cta}` | `admin/settings/*Settings` in `SettingsView` | `landing.manage` | no items (demo, faq, features, industries) | unsaved-changes confirm |
| anything else | `admin/NotFoundView` | – | – | – |

Roles without every capability: ADMIN (no users, no licences), MODERATOR, SALES, SUPPORT; lists in `packages/api-client/src/auth.js`.
