# Changelog — receipt-profile-preview

## 2026-12-27 — built (uncommitted)
- New `apps/xorder-cloud/apps/web/src/lib/receiptPreview.js`: pure builder returning the slip's blocks in the till's order (`ReceiptDocument.of`), with the till's en/ar labels copied word for word; header/footer from the form, body a fixed sample (2 × 45.00 + 30.00, VAT 14% on top).
- New `apps/web/src/components/ReceiptPreview.vue`: white 80 mm paper whatever the theme; logo left off if it fails to load.
- `pages/dashboard/PosReceiptView.vue`: preview card beside the form when the page is at least 760 px wide (container query, sticky), below it otherwise; values as typed, before save; TRN from the business card; logo, language and currency from the signed-in restaurant.
- `packages/ui/src/i18n/index.js`: `pos_receipt.preview_title|preview_hint|preview_sample` (en, ar).
- No API, schema, contract or POS change.
