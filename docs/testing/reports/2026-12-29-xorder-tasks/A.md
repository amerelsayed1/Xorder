# A · Cloud shared UI and theme

Date 2026-12-29. Working tree on `e8df7abc`, nothing committed. Rules for page owners: `CONTRACTS.md` (v2).
"Verified" = seen or measured in the browser on the QA server (`*.localhost:5280`).

## Changed files (under `apps/xorder-cloud/`)
| File | Change | State |
|---|---|---|
| `packages/ui/src/theme.css` | Size variables; controls 44px; no automatic input top margin (6px only after a label); text and placeholder stay at the page's start edge; own select arrow, 12px from the end; row icons 36px (44 up to 1023px); `.page-head`, `.filter-row`, `.data-table`; grid children may shrink; save bar in sheets follows the gutter | verified, except `.page-head`, `.filter-row`, `.data-table` (new, not seen on a page by A) and `.set-form-actions` |
| `packages/ui/src/SakaiLayout.vue` | Gutters 24 / 20 / 16; even profile padding; menu and logout buttons 44; logout icon flips in Arabic | verified |
| `packages/ui/src/{Modal,Dialog}.vue` | Dialog role and title for screen readers; named close button; gutter padding | verified on screen; no screen reader used |
| `packages/ui/src/ConfirmDialog.vue` | Buttons 8px apart; typed field 44px, follows its text | verified; the "type to confirm" version not seen |
| `packages/ui/src/Skeleton.vue` | Shimmer runs right to left in Arabic | changed but not verified |
| `apps/web/src/pages/LoginView.vue` | Room for the password eye on the correct side; the old-language error clears when the language changes | verified |
| `apps/web/src/pages/dashboard/DashboardLayout.vue` | Plan banner padding, close button 44 | changed but not verified |
| `packages/ui/src/i18n/index.js` | Wording only: طلب الحساب, الكاشير, خطة for plan, no "قم ب", clearer login error (Arabic and English) | tests pass; not every text seen on screen |
| `packages/ui/src/i18n/setLocale.test.js` | New, 3 tests | verified |

Read, no change needed: Toast, FormError, ErrorState, TableSkeleton, ListSkeleton, StatusBadge, AdminLayout.

## Tests
From `apps/xorder-cloud`:
- `npx -y pnpm@9.12.0 exec vitest run packages/ui apps/web` (03:20): **21 files, 220 tests passed** (includes other agents' tests).
- `git diff --check` on A's files: clean.
- First run of `setLocale.test.js` had 3 failures from a mistake in its own setup; fixed, then passed.
- **Not run:** production build (coordinator), Safari or Firefox, API tests (no API change).

## Keyboard focus (H-16), second round
New `packages/ui/src/composables/useDialogFocus.js`, used by `Modal`, `Dialog`, `ConfirmDialog` and `AlertDialog`. The dashboard's side sheet is `Modal`.
- **Opens:** the window itself takes focus, not its first field. Confirm keeps focus on Cancel or Confirm; its text field gets focus only when the main pointer is not touch.
- **Tab** stays inside. **Escape** closes only the top window. Focus returns to the control that opened it, or to the nearest thing left if a list reload removed it.
- **Also fixed:** in the confirm window, Enter while on Cancel used to confirm.
- **Tests:** `useDialogFocus.test.js`, new (open, Tab, Escape, nested, return, alert, touch, radio buttons). `vitest run packages/ui`: see the final numbers below.
- **Browser, Arabic, 390, real key presses:** category sheet, extras sheet and delete-table confirmation passed for open, Tab, Escape and return. The image editor inside the category sheet kept its own Tab; the first Escape closed only the editor, the second the sheet. Nothing was saved or deleted.
- **Not checked:** a real phone, Safari, a screen reader, a confirm opened from a sheet in the browser (tests only).
- **Not covered:** the "new payment method" window is written inside `PaymentMethodsView.vue` (B), the only one in the dashboard. Smallest fix there:

```js
import { useDialogFocus } from '@xorder/ui/composables/useDialogFocus.js'
const modalCard = ref(null)            // and ref="modalCard" on <div class="pm-modal">
useDialogFocus(modalCard, { active: () => showModal.value, onEscape: () => { showModal.value = false } })
```
The phone menu drawer and the notification panel are not windows of this kind and were not changed.

Final runs (04:26): `vitest run packages/ui` **9 files, 99 tests passed**; `vitest run apps/web` **13 files, 144 tests passed** (both include other agents' tests).

## Checked on screen
Measured on each page: gutters, sideways overflow, control height; label gap where the page has labels.

| Pages | Width | Language | Result |
|---|---|---|---|
| 17 dashboard pages (list 1) | 390, 1440 | Arabic, English | no overflow; gutters 16 / 24 |
| 14 Super Admin pages (list 2) | 390 | Arabic | same |
| the same 14 | 1440 | Arabic, English | same |
| orders, items, receipt, tables, products report | 768 | English | no overflow; gutter 20 |
| Category and extras sheets, dining-area dialog | 390, 1440 | Arabic, English | no sideways scroll; save bar reaches both edges |
| Delete confirmation with a toast; open menu drawer | 390 | Arabic | fine |
| Login: wrong password, show password, change language | 390 | Arabic, English | fine; typed text kept |
| Add user: change language both ways with a half-filled form | 390 | Arabic, English | no reload, text kept |
| Landing home (`:5274`) | 390 | Arabic | no overflow; first screen only |

- List 1: home, orders, pos-orders, customers, items, new item, categories, tables, settings, branches, receipt, payment methods, new user, products report, reviews, suppliers, new purchase order.
- List 2: home, insights, restaurants, new restaurant, users, new user, plans, new plan, licences, offline licence, leads, audit log, SEO, FAQ.
- These are measurements. Screenshots were looked at for about 15 of the views, not for all.
- The select arrow, row-icon size and sheet save bar changed after some of these passes. Each was rechecked on the pages it touched, not on every page.

**Not reached:** dashboard details pages (customer, licence, restaurant), Taxes and Terminals sheets, plan banner, Super Admin at 390 in English, 768 in Arabic, dark theme, the rest of the landing page.

## Defects
| Priority | Where | Expected / actual | Evidence | Owner |
|---|---|---|---|---|
| P3 | `LicenceDetails.vue` 663, 665, 666; Super Admin; Arabic | Slug, phone, email at the right. `dir="ltr"` on the `<dd>` sends them left | read in code | B |
| P3 | `CategoriesView.vue` 638; restaurant; both languages | Search icon at the start. It is at the end | read in code | B |
| P3 | Super Admin settings (FAQ, highlights) | Buttons 44 on phones. They are 40 | measured, 390 | B |
| P3 | `i18n/index.js` 68 and 545, 2173 and 2643 | One `order_type` block. There are two and the later wins, so takeaway reads "Takeaway / سفري", not "Pickup / استلام" as the first block says | read in code; older than this work | owner decision |

Found and fixed: the products report was 960px wide on a 390 phone (long product names); two sheets scrolled sideways by 8px after A's first padding change.

## Requests
- **B:** fix the three B rows above. Use `.page-head` and `.filter-row`. Delete the pages' own `-24px` save-bar margins (Categories, Extras, `settings.css`) and `margin-top: 0` on inputs; both are now useless. Please look at the Taxes and Terminals sheets.
- **C:** look through the landing page: `.btn` now has a 44px minimum and centred text.

## Risks
- `theme.css` reaches every dashboard and landing page; pages not listed above could still have a surprise.
- The compact dropdown in the item form (41px) was left: its code marks it as on purpose (XORD-041).
- Escape now closes sheets and dialogs (coordinator's request, H-16). Like a click outside, it drops a half-filled form without asking. Windows that show a licence or pairing key once ignore it.

## Owner decisions
1. The menu in Arabic: المنيو (about 16 uses) or القائمة (about 52)?
2. Plan: the dashboard now says خطة everywhere; the landing page still says الباقات. Keep both?
3. Takeaway: سفري or استلام? (see the double `order_type`)
4. Receipt: الفاتورة or الإيصال?
