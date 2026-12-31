# Changelog — receipt-design-system

## 2026-12-04 — line options, and the slip in the restaurant's language (xorder-pos, uncommitted)
Fix for `docs/harness/investigations/receipt-omits-line-options.md`. Lifts decision C-3; owner approved in chat 2026-12-04.
- `receipt_data.dart`:
  - `ReceiptLine` gains `nameAr`, `detail` and `detailAr`, with `nameIn(lang)` and `detailIn(lang)` that fall back to English.
  - `fromTicket` fills them from `TicketLine.displayName` and from `modifierSummary` plus the note.
  - `fromOrder` (reprint and preview) fills `detail` from the stored `modifierSummary` and `note`. These are stored in English, so a reprint shows its options in English.
- `receipt_document.dart`:
  - `SlipItem.detail` added.
  - The item name and detail follow the slip's language (`strings.languageCode`).
- `receipt_raster.dart` and `receipt_paper.dart`: the detail is drawn under the name, in the name column, at `SlipMetrics.smallSize`, wrapping, and struck when the line is voided. The quantity and price columns don't move.
- The slip's language is now the business's (`receiptLanguageProvider` and `receiptStringsProvider` in `app/providers.dart`; the rule is `receiptLanguageFor` in `domain/models/content_languages.dart`):
  - A one-language menu prints in that language.
  - A bilingual one prints in the platform's `default_language`.
  - With neither, the slip follows the screen, as before.
  - Used by the receipt dialog (preview and print), the history preview and the reprint (preview and print).
- **Schema (till):** migration **68** adds `pos_businesses.default_language` (nullable, `ar`/`en` CHECK), with its SQLite upgrade. Additive.
- **Cloud seeder:** the cloud till's `BootstrapSeeder` writes `default_language` from every bundle that names one.
- **Behavior to know about:**
  - An Arabic restaurant's slips are now Arabic even when the cashier's screen is English.
  - Item names on an Arabic slip are Arabic where the item has an Arabic name.
  - Slips with options are longer.

## 2026-10-26 — built (xorder-pos, uncommitted)
- `slip_style.dart`: spacing scale `spaceXs/Sm/Md/Lg/Section`; role names `businessTitle`, `sectionHeading`, `bodyPrimary`, `bodySecondary`, `itemName`, `numericValue`, `grandTotal`, `footerText`; `itemGap`; title 38 → 34, total amount 56 → 44, total label 34 → 30; rule gaps now `spaceSm`. Ornament tokens and the heart glyph removed.
- `receipt_document.dart`: three rules instead of six (space replaces the rest); metadata rows carry `secondary: true`; `SlipGap.medium()` and `SlipGap.section()`; the "we look forward" line and `SlipOrnament` removed from the footer; `SlipRow.secondary` added. No `data.*` value, label or format changed.
- `receipt_raster.dart` and `receipt_paper.dart`: item names, row labels, row values and the total label wrap fully (the two-line limit with an ellipsis is gone); label and value on one baseline; quieter label when `secondary`; items spaced by `itemGap`; ornament drawing removed.
- Tests: new `receipt_design_test.dart` (16); `receipt_document_test.dart` edited where it named the ornament. New `test/tool/receipt_previews_test.dart` (writes pictures only when `RECEIPT_PREVIEW_DIR` is set; skipped otherwise).
- Behavior to know about: a queued or reprinted slip prints in the new layout; the slip is shorter on most sales and longer when an item name is long.
