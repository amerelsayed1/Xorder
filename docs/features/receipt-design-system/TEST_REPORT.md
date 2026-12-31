# Test report — receipt-design-system
Run 2026-10-26 · macOS (Darwin 25.6.0) · Flutter, no database, no printer · xorder-pos `a6f5fe5` + a large uncommitted working tree (XORD-024/025/026 receipt work and others, not this feature's alone).

| Command | Result |
|---|---|
| Baseline before any edit: `flutter test` on the 8 receipt files (`receipt_document`, `receipt_amounts`, `receipt_raster`, `receipt_print`, `receipt_logo_raster`, `receipt_logo_provider`, `receipt_profile_ui`, `reprint`) | `+138: All tests passed!` |
| After the build, same 8 files | `+138: All tests passed!` (one structure test edited, see below) |
| New: `flutter test test/features/receipt_design_test.dart` | `+16: All tests passed!` |
| Mutation: two-line limit put back in both renderers' item path | 6 of the new tests failed (both widths, Arabic, and the preview at 328 and 220 px); restored, `+16` pass |
| `flutter analyze` (whole project) | `No issues found!` |
| Full `flutter test` | `+3329 ~81: All tests passed!` (before this feature the last full run was `+3269 ~79`) |
| Preview generator: `RECEIPT_PREVIEW_DIR=… flutter test test/tool/receipt_previews_test.dart` | wrote 10 PNGs to `previews/before/` (before any edit) and 10 to `previews/after/` |

The two extra skipped tests are the preview generator (skipped unless the env var is set) and one other skip that is not from this feature; I did not trace it.

## Matrix
| AC | Result |
|---|---|
| AC-1 | pass (`receipt_design_test` "the structure") |
| AC-2 | pass on the paper at 384 and 576 dots (Latin and Arabic) and in the preview at 328 and 220 px; mutation-checked |
| AC-3 | pass |
| AC-4 | pass as a proxy: size and margins blank for a six-figure total and a split bill; **not** a look at it |
| AC-5 | pass |
| AC-6 | covered by existing XORD-024 tests and previews 3, 4, 9; no new assertion |
| AC-7 | existing amount/currency tests pass unmodified; previews 1–5 looked at |
| AC-8 | money, tax, discount and payment tests pass unmodified |
| AC-9 | done: `previews/` and `BEFORE_AFTER.md` |
| AC-10 | **not done: needs a person with a 58 mm and an 80 mm printer** |

## What was edited on purpose
`test/features/receipt_document_test.dart`: the `SlipOrnament` case removed from a switch, and the test "nothing above the ornament names it…" now finds the footer by the thank-you line. Nothing else existing was modified.

## Gaps and caveats
- Validation is on the **document and the bitmap**, not paper. Margins, thermal contrast and heads that drift need a real 58 mm and 80 mm printer.
- The in-app preview dialog was tested as a widget; I did not open it in the running till.
- Preview case 8's sample figures are not arithmetically consistent (see `BEFORE_AFTER.md`); it compares layout only.
- No golden-image tests, by the owner's decision.
- Modifiers, add-ons, variants, per-line discounts, notes and unit price are **not** shown, because the receipt model has none (decision C-3); that is not a defect of this change.

## Run 2026-12-04: line options, and the slip in the business's language
Change: `ReceiptLine.detail`/`detailAr`/`nameAr`, `SlipItem.detail`, both renderers, `receiptLanguageProvider`, till migration 68 (`pos_businesses.default_language`). Supersedes the last caveat above (decision C-3).

| Command (from `apps/xorder-pos`) | Real result |
|---|---|
| `cd packages/shared_module && flutter test test/features/receipt_document_test.dart test/features/receipt_raster_test.dart` | `+39: All tests passed!` |
| `cd packages/shared_module && flutter test test/domain/receipt_language_test.dart` | `+3: All tests passed!` |
| Receipt suites + sqlite/migration tests (shared_module) | `+167 ~5: All tests passed!` |
| `cd apps/xorder_pos_cloud && POS_TEST_ENGINE=sqlite flutter test test/data/content_languages_test.dart` | `+13: All tests passed!` |
| `cd apps/xorder_pos_cloud && flutter test` | `00:21 +185 ~10: All tests passed!` |
| `cd packages/shared_module && flutter test` | `02:03 +2717 ~79: All tests passed!` |
| `flutter analyze` (shared_module, cloud app) | no errors or warnings; only deprecation infos that were there before |

**On the running cloud till** (local stack, client المنزلاوي, 2026-12-04): Table 1, one Lamb kofta with ½ kg + Tahini, cash, invoice `MAIN-2026-000002`. The receipt preview showed **كفتة ضاني** with **نص كيلو · طحينة** under it, `550.00 EGP`; the totals matched the sale screen (702.24). That needed a config-version bump so the till bootstrapped and stored `default_language`.

Not run: `scripts/check.sh` (the PostgreSQL suites, so migration 68 on PostgreSQL is reviewed by reading only); a real 58/80 mm print; switching the screen to English on the till to show the slip staying Arabic (that is covered by the unit tests only).
Known limit: reprints of old sales print the option names stored in English (`OrderRecordLine.modifierSummary` is English-only).

### After review (2026-12-04)
A code review found no blocker. Fixed on the till side:
- The slip language is refreshed after a reseed (`receiptLanguageProvider` added to the reseed invalidations) and after an offline content-language change.
- Print and reprint wait for the language (`receiptStringsForPrint`). The reprint reads it before the ledger record, like the logo.
- The back-office receipt designer previews in the slip language.

New tests:
- `receipt_design_test` "line options in the preview" at 328 and 220 px: on an English screen, an Arabic slip shows the Arabic name with the options under it, overlapping neither the quantity nor the price.
- `receipt_language_test` `receiptStringsForPrint` (×2).

| Command (from `apps/xorder-pos`) | Real result |
|---|---|
| shared_module: `flutter test test/domain/receipt_language_test.dart test/features/receipt_{design,document,raster,platform_number,print}_test.dart` | `+85: All tests passed!` |
| shared_module: `flutter test` | `01:48 +2721 ~79: All tests passed!` |
| apps/xorder_pos_offline: `flutter test` | `00:59 +865 ~1: All tests passed!` |
| apps/xorder_pos_cloud: `flutter test` | `00:10 +185 ~10: All tests passed!` |
| `flutter analyze` in each of the three | 0 errors, 0 warnings (226 / 218 / 15 infos, deprecations from before) |

Still open:
- The platform does not raise the POS config version when a restaurant's `default_language` or `bilingual` changes (`Admin\RestaurantController::update`, `PosConfigVersion` watches only brand colour and logo). An existing till therefore learns the language only on its next bootstrap. This is a cloud change, not made.
- Reprints keep English names (stored snapshot).
- Combo components are not printed.
- Line notes now print on the customer copy.
