# Technical plan — receipt-design-system
Status: **built 2026-10-26 (owner: "go on")** · 2026-10-26 · Spec: `FEATURE.md` · Repo: `apps/xorder-pos` only · Source: `a6f5fe5` + uncommitted tree (XORD-024/025/026 receipt work is part of it)

## Deliverable 1 — current implementation (verified)
- **Technology:** Flutter `dart:ui` only. `ReceiptDocument.of(...)` → `List<SlipBlock>`; `ReceiptRaster` paints those blocks to a bitmap in dots and a 1-bit raster goes to the printer (`receipt_raster.dart`); `ReceiptPaper` draws the same blocks as widgets for the preview/dialog (`receipt_paper.dart`). A re-queued job is re-rendered from the document, headless.
- **Widths:** `PrinterConfig.width80mm = 576`, `width58mm = 384` printable dots; `SlipMetrics` is written for 80 mm and everything scales for 58 mm; margin 12 dots each side.
- **Tokens that exist:** `SlipMetrics` (type sizes, columns `qty 64` / `price 190` widened to fit and capped at 45 %, gaps, rule thicknesses, logo 120 dots). **Not tokens yet:** a named spacing scale, named type roles, and which blocks get which rule.
- **Styling limitations found:** item names `maxLines: 2` with ellipsis (`receipt_raster.dart:562,571`); six rules in a normal slip (after header, before items, dashed before money, heavy above total, after total, after payments); grand total 56 dots against 22 body; labels and values in metadata rows are the same size; footer = tenant note + thanks + look-forward + heart + `xorder.io`.
- **Reusable already:** the block types (`SlipCentre`, `SlipLogo`, `SlipRow`, `SlipItemsHeader`, `SlipItem`, `SlipGrandTotal`, `SlipRule`, `SlipGap`), `SlipMetrics`, `paintSlipGlyph`, the 22+13+9+20 block/raster tests.
- **Printer risks:** monochrome 1-bit threshold (text 50 %, logo has its own), drift at the head's outer columns (hence the margin), queued jobs change appearance after the update, no real-printer access here.

## Deliverable 2 — plan
**Principle:** change `SlipMetrics`, the block list and the two renderers; add no field to `ReceiptData`/`ReceiptLine`; leave every `data.*` value and its formatting as it is.

| Stage | Change | Proof | Rollback |
|---|---|---|---|
| 0 | Baseline `flutter test` on the receipt tests; add a preview generator (a test that only writes files when `RECEIPT_PREVIEW_DIR` is set) and render the **before** PNGs of the nine cases (ar/en × 58/80, mixed, many items, long names, discounts and taxes, no logo) into `docs/features/receipt-design-system/previews/before/` | PNGs and the baseline output | delete the generator |
| 1 | **Tokens** in `slip_style.dart`: a named spacing scale (`spaceXs…spaceSection`) replacing the loose gaps; named type roles mapped onto the existing sizes (`BusinessTitle`, `SectionHeading`, `BodyPrimary`, `BodySecondary`, `ItemName`, `NumericValue`, `GrandTotal`, `FooterText`); grand-total amount 56 → 44; a label size smaller than the value size | existing receipt tests still green (sizes are not asserted by value; checked) | revert the file |
| 2 | **Document** (`receipt_document.dart`): rules cut from six to three plus the shaded items header (after the branding; dashed before the summary; heavy above the total), with gaps replacing the rest; the footer's look-forward line and heart ornament dropped (D-2); nothing else removed | `receipt_document_test` updated where it asserts the old rule or footer structure, with each change listed; a test that every figure and label of the old slip is still present | revert the file |
| 3 | **Items** (both renderers): names wrap fully, no `maxLines`, quantity and price columns untouched; row gap per token; header wraps instead of clipping | new tests with 120-character Arabic, English and mixed names on 58 and 80 mm, measuring that no name, quantity or price rectangles overlap and that no ellipsis is produced | revert the two renderers' item paths |
| 4 | **Rows and total** (both renderers): metadata labels in the secondary size, values in the body size, same alignment rules as today (BR-8); grand total label and amount balanced on the new size, currency under the figure's end as today | `receipt_amounts_test` and `receipt_raster_test` green; a test that a six-figure total fits on 58 mm | revert |
| 5 | **Header and payment spacing**: header spaced from tokens, no gap without a logo; payment rows grouped by spacing, not rules | block tests; the raster measured with and without a logo | revert |
| 6 | **Previews, docs**: **after** PNGs of the nine cases; before/after notes; TEST_PLAN, TEST_REPORT, CHANGELOG; `/project-documentation update` | PNGs; real outputs | — |

Verify with `cd apps/xorder-pos && flutter analyze && flutter test test/features/receipt_*`, then the full suite and the baseline comparison.

## Impact and risks
- POS only; no migration, API, contract, permission or deploy-order change. Money, tax, discount and payment code is not touched; their tests must pass **unmodified** (AC-8).
- Tests that assert the old structure will change on purpose (rule count, footer lines); each is named in the report.
- The slip gets shorter (fewer rules and lines), which helps paper use.
- Preview-based validation is not printer validation: the 58 and 80 mm output on real hardware is for a person.
- The Arabic and mixed cases are checked on the shaped bitmap, not on paper.
- Domain lens: helps cafés (shorter slips, faster); food trucks and kitchens with paper cost; no model depends on tables or addresses.

## Approvals needed
- **Your go on this plan.** Nothing else (no migration, contract, payment or order change). No commit or push.
- Build sits on top of uncommitted receipt work; I will not revert or commit it.

## As built — differences from the plan
- Stage 5 (header and payment spacing) came out as the rule and gap changes of stage 2 plus the token scale; the header itself only changed size (title 38 → 34).
- Row labels and values also wrap fully (not only item names), and share a baseline, so a quieter label does not float; the plan said only "labels in the secondary size".
- `SlipOrnament`, its tokens, its drawing in both renderers and the heart glyph were removed rather than left unused.
- The logo's 120-dot maximum height (XORD-024 BR-2) was left as it is.
- The preview generator is `test/tool/receipt_previews_test.dart`; before images were made from the code before any edit.

## Plan — line options and item names in the slip's language (2026-12-04)

Source: `docs/harness/investigations/receipt-omits-line-options.md` (confirmed). Lifts decision C-3. Owner chose fix option 2 in chat on 2026-12-04.

**What changes (POS only, `packages/shared_module`):**
1. **Model.** `ReceiptLine` (`features/receipt/receipt_data.dart`) gains three optional fields: `nameAr`, `detailEn` and `detailAr`. `name` stays and is the English name. A helper `nameIn(lang)` / `detailIn(lang)` falls back to English.
2. **Builders.**
   - `fromTicket`: name = `line.displayName('en')`, and `nameAr` = `line.displayName('ar')`, so combos keep their own name. Detail = `modifierSummary(lang)`, then the line's note, joined with ` · `; empty → null.
   - `fromOrder` (reprint and preview): detail = the stored `modifierSummary` and `note`. These are stored in English (`postgres_orders_repository.dart` snapshots `nameEn` and `modifierSummary('en')`), so a reprint shows options in English. Known limit; no schema change.
3. **Layout block.** `SlipItem` gains an optional `detail`. `ReceiptDocument.of` picks the name and detail by `strings.languageCode`.
4. **Renderers.**
   - Printer (`receipt_raster.dart` `_item`) and preview (`receipt_paper.dart` `_item`) draw `detail` under the name, in the name column, at `SlipMetrics.smallSize`, wrapping, struck when the line is voided.
   - The quantity and price columns don't move. The row height grows by the detail's height.

**Not changed:** line totals, tax lines and totals (the slip formats only engine figures), the `/pos` order contract, stored order lines, the parked-ticket codec, the currency rule (BR-10) and the no-truncation rule (BR-3).

**Venue models:** helps all four. Grills and cafés (weights and sizes), and food trucks and cloud kitchens ("without" choices on a delivery slip). Nothing becomes worse for any of them. A slip without options prints exactly as before.

**Tests:**
- `test/features/receipt_document_test.dart`:
  - A line with a variant, an add-on and a note prints the detail in English and Arabic.
  - The Arabic slip prints the Arabic item name; a product without one falls back to English.
  - A line without options has a null detail.
  - `fromOrder` carries the stored summary and note.
  - A voided line's detail is struck.
- `test/features/receipt_raster_test.dart`: an item with a detail renders taller than without one, on 58 and 80 mm, and the price column x is unchanged.

**Commands:** `cd apps/xorder-pos/packages/shared_module && flutter analyze && flutter test test/features/receipt_*`, then `flutter test` for the whole package. The PostgreSQL suites aren't touched (no SQL change).

**Approvals:** the owner's go on this plan. No migration, payment, order-state or contract change, and nothing reaches `xorder-cloud` `main`.

**Rollback:** revert the four files. No data is written differently.

### Amendment, 2026-12-04: the slip prints in the restaurant's language

Owner request in chat: "every client should have preferred language". The slip, including its labels, item names and options, follows the business's language instead of the cashier's screen.
- **Source:** the platform already keeps `restaurants.default_language` and sends it in the bundle. The till stores it in a new `pos_businesses.default_language` (migration 68).
- **Rule** (`receiptLanguageFor`):
  - `content_languages` `ar` or `en` → that language.
  - `both` → `default_language`.
  - Otherwise → the screen's language.
- **Offline tills** have no platform language, so a bilingual offline business keeps printing in the screen's language.
- **As built:**
  - `receiptStringsProvider` returns null for "the screen's", so each caller keeps using the language of the screen it is on, as before.
  - An earlier version fell back to `stringsProvider`. `receipt_platform_number_test` caught the difference, and it was changed.
