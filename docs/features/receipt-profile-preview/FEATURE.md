# Receipt preview on the dashboard's Receipt details page — receipt-profile-preview

Status: implemented (uncommitted) · 2026-12-27 · Source: the owner, with a screenshot of the dashboard's بيانات الفاتورة page: "still miss the invoice preview", then "Describe, then build" · Verified against: workspace monorepo `6d1c8246` (uncommitted work on the branch, none in the files this touches)

## 1. Summary
The dashboard page where an owner sets what every receipt prints at the top and bottom (Settings › بيانات الفاتورة) has no picture of the result. Add a live sample receipt beside the form that redraws as they type, laid out the way the till prints it.

## 2. Why
An owner editing the trade name, address, phone, tax number or notes cannot see how the slip will look until a till syncs and prints one. Mistakes (a long name wrapping, a note in the wrong place, an empty address) are found on paper, in front of a customer. Every venue model that has a till prints these slips: café, restaurant, food truck, cloud kitchen.

## 3. Goal and success
The owner sees, while typing, the header and footer a till will print for the selected branch, in the receipt's language, with the logo; what the preview shows matches a real slip block for block.

## 4. Users, roles and permissions
Whoever can open the page today: `settings.view` (route), editing needs `settings.update` (`apps/api/routes/api.php:790`, `:823`). The preview is read-only and shows only what the form already shows. No new permission.

## 5. Today
| Piece | Where |
|---|---|
| Page: TRN card, branch card, address, notes; form fields `trade_name … footer_note` | `apps/web/src/pages/dashboard/PosReceiptView.vue:47-54`, template `:149-330` |
| API: `GET api/dashboard/receipt-profiles` → `registration_number`, `profiles[]` (trade name falls back to the restaurant's name, phone to the branch's) | `ReceiptProfileController.php:41-42`, `ReceiptProfileService.php:53-79` |
| The till's slip, top to bottom: REPRINT/REFUNDED stamps, logo, TRADE NAME (upper-case), phone, address (`building, street, city, governate`), `TAX REG <n>`, header note; date, time, invoice no., order no., cashier, till, order type; items; subtotal, discount, service, VAT, total; payments; ETA QR; footer note; thank-you; `xorder.io` | `packages/shared_module/lib/features/receipt/receipt_document.dart:231-580`, address `domain/models/receipt_profile.dart:52-57` |
| Slip labels en/ar (`TAX REG`, «شكراً لزيارتكم», `Order no.`) | `packages/shared_module/lib/core/l10n/app_strings.dart:4286-4316`, `:10166-10196` |
| Slip language: the restaurant's `default_language` | `PosBootstrapService.php:80` |
| Logo: restaurant `logo_url`, already loaded by the dashboard layout | `apps/web/src/pages/dashboard/DashboardLayout.vue` (UNVERIFIED which store field) |
| Offline app's back office already has a live preview (Flutter) | `apps/xorder_pos_offline/lib/features/admin/panes/management_receipt_pane.dart:368` |
| Vue unit tests: Vitest, beside the code | `apps/xorder-cloud/package.json:11`, `apps/web/src/lib/*.test.js` |

Missing: any preview on the dashboard. UNVERIFIED: whether the till prints the logo for this restaurant (per-till "print logo" switch, `receipt-logo-and-layout` BR-5).

## 6. Scope
**In:** a sample receipt panel on the page, beside the form (below it on narrow screens), 80 mm proportions; header and footer from the form's current (unsaved) values; sample body (date/time now, `MAIN-…` sample number, two sample items, subtotal/VAT/total in the restaurant currency) clearly marked as a sample; Arabic and English by the restaurant's slip language, RTL for Arabic; empty fields left off exactly as the till does.
**Out:** printing from the dashboard; a 58 mm toggle (suggestion); real orders; the ETA QR; changing the till's slip; any API change.

## 7. Behavior and business rules
- **BR-1** Same block order and same "print only when entered" rules as `ReceiptDocument.of` header and footer.
- **BR-2** Shows the form's current values as typed, before save; switching branch shows that branch.
- **BR-3** The registration number shows `TAX REG <n>` from the TRN field, also before save.
- **BR-4** The body is a fixed sample labelled «مثال» / "Sample"; no money is computed from the restaurant's real tax rules (the till owns that).
- **BR-5** Trade name empty → the restaurant's name, as the API falls back.

## 8. Acceptance criteria
- **AC-1** Given the page, when it loads, then a sample receipt shows the selected branch's header and footer.
- **AC-2** When the user types in any header/footer field, then the preview changes without saving.
- **AC-3** Given an empty phone, address, TRN or note, then that line is absent, as on the till.
- **AC-4** Given an Arabic slip language, then the preview is right-to-left with the till's Arabic labels; English likewise left-to-right.
- **AC-5** Given a logo, then it shows above the name; none → no space reserved.
- **AC-6** The order of blocks equals the till's (`receipt_document.dart`), checked by a test.

## 9. Edge cases
Long trade name and long notes wrap inside 80 mm; Arabic address with Western digits; mixed Arabic/Latin name; no branches (page already shows its empty state, preview hidden); logo that fails to load → left off; very narrow window → preview below the form.

## 10. Impact
Vue only: `PosReceiptView.vue`, a new component and a pure builder in `apps/web/src/lib/`, i18n strings (en, ar) in `packages/ui/src/i18n`. No API, schema, contract or POS change. Deploys with the cloud web app.

## 11. Dependencies, gaps, risks
Risk: two renderers (Flutter on the till, Vue here) can drift. Mitigation: the Vue builder returns the same block list, and a test pins its order and labels against the till's; a change to the slip must update both (noted in both files). The preview is a picture of layout, not of exact thermal output (fonts and widths differ).

## 12. How it will be tested
Vitest for the builder (AC-1, 3, 4, 5, 6 and BR-5); a person checks the page in Arabic and English, light and dark, and compares with a printed slip (AC-2 look and feel).

## 13. Decisions and open questions
Decided 2026-12-27 (owner): describe first, then build after approval.
Open (suggestions, not requested): a 58 mm width toggle; a "print test slip" button on a till.

Next: `/implement receipt-profile-preview`. Approvals: none of the special kinds (no migration, contract, money or permission change); it reaches `xorder-cloud` `main` only when you push.
