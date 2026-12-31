# E · Flutter shared POS, offline and cloud shells

Date 2026-12-29. Working tree on `e8df7abc`, nothing committed.
Paths: `SM` = `apps/xorder-pos/packages/shared_module`, `OFF` = `apps/xorder-pos/apps/xorder_pos_offline`, `CLD` = `apps/xorder-pos/apps/xorder_pos_cloud`.
"Verified" = checked by a widget test that ran, and by looking at a picture drawn from it where the text says so. The app itself was **not** opened: another person's XOrder window was running and was left alone.

## Part 1 · Start screen
State: **verified** (tests, pictures).
- Removed: XOrder mark, "Point of sale", orange divider, identity grid, help line, and their gaps.
- Now: business logo (at most 200 x 110, whole, no gap when missing or undecodable), name (wraps), sign-in button. Gaps 20 and 32.
- Kept: `start-sign-in` key, `_signIn()`, width, 72 height, ENTER, focus, loading and disabled states, every warning.
- Warnings now sit **below** the button, and the screen scrolls when they do not fit. The old screen overflowed with all warnings at 1024x768: 105 px in English, 69 px in Arabic.
- Footer on this screen only: same connection state and colour, no queued or held figures. They are back after sign-in.
- Footer below 1120 px wide: the XOrder mark shows without the words "Powered by". That is an existing rule, left as it was, so at 1024 the words are missing (decision 4).
- The name is still shown in capitals, as before.
- No string was deleted: the three I stopped using here are used by other screens. Four count-free labels were added (`syncOffline`, `syncSynced`, `syncSettingsNotAppliedPlain`, `syncHeld`), Arabic and English.

Tested: offline and cloud, Arabic and English, light and dark, long mixed name, no logo, broken logo, all warnings at 1024x768, footer before and after sign-in.
Pictures: `evidence/pos/before/` and `evidence/pos/after/`, 7 each with the same names.

## Part 2 · Desktop layout and direction
14 screens x 1024x768, 1366x768, 1920x1080 x Arabic, English = 84 cases, offline mode, light theme, role cashier. No overflow in any.
Screens: lock, home, floor, sale, payment, split payment, discount, orders, refund, receipt preview, open shift, close shift, cash out, day close.
I looked at about 20 of the 84 pictures, mostly Arabic at 1024.

### Fixed (all verified by the tests named; pictures `review-*.png` in both evidence folders)
| Was | Where | Now | Held by |
|---|---|---|---|
| Payment keypad mirrored in Arabic: 9-8-7, while the PIN pad reads 1-2-3 | `SM/lib/features/payment/payment_screen.dart` | 7-8-9 in both languages | audit test |
| "Paid X of Y" jumbled in Arabic: the currency and the payment count swapped places | `SM/lib/core/l10n/app_strings.dart` | amounts isolated | audit test |
| "SHIFT #0003" in English on the Arabic close-shift, closed-shift and shift-report titles | `SM/lib/features/shift/presentation/shift_dialogs.dart` | "الوردية #0003"; the audit record keeps its English text | audit test (close-shift title only) |
| Product price lost its currency ("385.00 …") at 1024 | `SM/lib/features/sale/widgets/product_grid.dart` | text shrinks instead of being cut | audit test |
| Table name cut to two letters by the "Check" badge and the timer | `SM/lib/features/floor/floor_screen.dart` | badge moved to the bottom line of the tile | audit test |
| Order totals from 10,000 wrapped, "EGP" on a second line | `order_history_screen.dart`, `refunds_screen.dart` | column 104 to 112 | audit test (orders); refunds: its existing tests pass, no picture |
| Order number, invoice and time sat higher than the rest of the row | `SM/lib/core/ui/widgets/mono_amount.dart` (`MonoCode`) | same line | audit test |
| Table name ran into the staff name; mixed names cut at the wrong end | the two history screens | gap added, name cut at its own end | pictures |
| Long Arabic branch or till name lost its middle in the English footer | `SM/lib/app/till_status_bar.dart` | cut at its own end | audit test (branch) |
| ".Rana A" on the Arabic lock screen | `SM/lib/features/lock/lock_screen.dart` | "Rana A." | picture |

`MonoCode` is used in about 65 places, back office included. The offline app's screen tests pass; those screens were not looked at.

### Found, not fixed
| Priority | Screen, locale, size | Expected | Actual | Owner |
|---|---|---|---|---|
| P2 | Day close · Arabic · all | A sentence in Arabic | Raw English "Bad state: This terminal has no business day to close." Seen in the test setup, which has no business day; not reproduced on a real till | E |
| P3 | Cash in/out · Arabic · all | Amount under its label, like the other three money fields | The label is at the right; the typed amount is at the left, beside ج.م. Picture: `evidence/pos/open-cash-out-ar-1024.png`. The code comment says this is intended (`PosTextField.alignToStart`), so not changed | owner, decision 2 |
| P3 | Orders detail · both · all | Two different labels | "PAID PAID" (order state and payment state, no headings) | E |
| P3 | Orders summary · both · all | Equal cards | Cards differ by a few pixels in height | E |
| P3 | Floor · both · 1024 | Whole table name | A very long name is still cut ("VIP 2 - …") next to a long timer | accepted |

The Arabic currency order listed here before is fixed: see Part 3.

Known items: **XORD-018** is in `LicenceDetails.vue`, so it belongs to B. **XORD-022-E**: nothing started here. **XORD-025** needs a look at real paper.

## Part 3 · ج.م on Arabic screens (owner's answer, added later the same day)
State: **verified** by tests and pictures (`evidence/pos/currency/`), in the till, both desktop shells and the waiter app.
- Arabic: the figure on the right, ج.م on its left, a minus or plus in front of the figure, never split over two lines. English text is the same as before, with one exception below.
- One place decides it: `Money.shownIn(strings)` (first called `onScreen`; renamed in Part 4) in `SM/lib/core/l10n/app_strings.dart`. `MonoAmount` uses it, and 71 display calls were switched to it by name only. A test fails if a screen goes back to the old call.
- The waiter app may not import the shared module, so `MoneyText` in `xorder_pos_waiter/lib/screens/widgets.dart` holds the same rule. It already said ج.م, but on the right of the figure.
- Fixed "EGP" texts replaced: custom amount, cash in/out, price change, refund amount, change due, cart totals, and the currency row in setup.
- English exception: the cash in/out field showed "EGP" before the amount; it now shows it after, like the other money fields.

**Not changed:** `Money`, its code EGP, the database, sync, exports, the waiter link. No arithmetic was touched. Tests: the saved ticket (`amount_on_screen_test.dart`) and the order request sent to the cloud (`currency_on_the_wire_test.dart`) still say EGP on an Arabic till. The Excel test still finds "(EGP)" headings in the Arabic file.

**Receipts** still printed EGP at this point; the owner then asked for ج.م on them too. See Part 4.

**Other currencies** keep their code in Arabic, in the same order. The platform also offers SAR, AED, USD, KWD, QAR, BHD, OMR, JOD, EUR and GBP; each would need an Arabic name if the owner wants one.

**Two supplier-invoice refusals** still said EGP at this point; translated in Part 4.

Narrow places looked at in Arabic: at 1024x768 order totals, cart, product cards, split payment, table tiles, refund; waiter app at 320x568 with 130% text: tables, menu, item sheet, check. English looked at: sale at 1024, waiter check at 320. The rest is covered by the overflow tests in both languages. Back-office panes were tested, not looked at.

Tests changed because the requirement changed (Arabic cases only):
- `SM/test/core/`: `mono_amount_test`, `destructive_confirm_dialog_test`
- `SM/test/features/`: `cart_discount_test`, `cart_totals_alignment_test`, `refund_sheet_test`, `desktop_layout_audit_test` (also checks that no Arabic screen says EGP)
- `OFF/test/features/`: `menu_import_ui_test`, `purchasing_ui_test`, `back_office_reports_test`, `excel_export_test` (compares the file's EGP with the screen's ج.م)
- waiter: `waiter_design_test`, `waiter_flow_test`; `waiter_layout_test` gained the order check

New: `SM/test/core/amount_on_screen_test.dart`, `CLD/test/features/currency_on_the_wire_test.dart`.

| Folder | Target | Result |
|---|---|---|
| SM | `test/features test/core test/app test/package_boundaries_test.dart` | 1936 passed, 8 skipped |
| OFF | `test/features` | 862 passed |
| CLD | `test/features test/app` | 65 passed |
| CLD | `test/features/currency_on_the_wire_test.dart` (added after) | 1 passed |
| waiter | `test` | 58 passed |

These runs include Parts 1 and 2 as they stand now. Analyzer: no errors or warnings in the four packages.

## Part 4 · ج.م on Arabic receipts (owner: "yes, print ج.م on Arabic receipts too")
State: **verified** in the printer's own bitmap by tests and by eye. **Not seen on paper.**

**Print paths.** Every receipt goes to the printer as a picture (`receipt_printing.dart` `buildJob`). The one text-mode job is the installer's test print (`EscPos.testReceipt`), which is English and has no amount, so nothing sends ج.م as characters.

| Paper | Result |
|---|---|
| Sale receipt (`receipt_dialog.dart`) | ج.م |
| Reprint from orders (`reprint_dialog.dart`), with its refund stamp "مسترجع 15,698.89 ج.م" | ج.م |
| Free bill (value given) | ج.م |
| Previews: after sale, from orders, reprint, receipt settings | ج.م, same document as the paper |
| Separate refund slip, shift, cash or bill slip | The till prints none. The shift report is a screen |

- Paper follows the receipt's language, not the screen's: an English receipt from an Arabic till still says EGP.
- Receipts already waiting in the print queue are stored pictures and will come out as they were made, with EGP.
- Only `receipt_document.dart` changed; neither the raster nor the preview needed a layout change. Order, one width, decimals in one line and the small currency under the total are as before.
- `onScreen`, `amountOnScreen` and `MoneyOnScreen` are now `shownIn`, `amountShown` and `MoneyShown`, since paper uses them too.
- Pictures of the bitmap: `evidence/pos/currency/receipt-print-{ar-58,ar-80,en-58}.png`, with 15,698.89, discount, service, VAT, split payment, change and both stamps. The preview is `receipt-ar-1024.png`.
- Seen, left alone: in the items table an Arabic price sits about one dot (0.1 mm) lower than its quantity.

**Supplier-invoice refusals** are now worded per language: `SupplierInvoiceHasPayments` and `SupplierPaymentOverInvoice` in `admin_repositories.dart`, worded in `admin_messages.dart`. When a bill is refused is unchanged. "Already paid in full" shares the second one and is translated too. English now ends "Put the rest on account.", the sentence the payment dialog already used. The repository's other refusals (duplicate number, cancelled invoice, closed shift and so on) are still English only.
The tests for these two in `SM/test/data/supplier_invoices_schema_test.dart` were updated but **not run**: they need PostgreSQL.

Tests that expected EGP on an Arabic receipt, changed: `receipt_document_test` (2 tests), `receipt_amounts_test` (its Arabic cases; the "price wider than the column" limit is 190 dots in Arabic, 196 in English), `free_bill_display_test` (1). `desktop_layout_audit_test` and `amount_on_screen_test` no longer exempt the receipt.
New: `receipt_design_test` (long amounts whole, on one line, ending together at 58 and 80 mm with the real fonts; the letters are drawn, not empty boxes), one in `receipt_document_test`, one in `catalog_refusals_test`, and an Arabic case in the picture tool `test/tool/receipt_previews_test.dart`.
With the old document put back, four of these tests failed, as they should.

| Folder | Target | Result |
|---|---|---|
| SM | `test/features test/core test/app test/package_boundaries_test.dart` | 1947 passed, 8 skipped |
| SM | `test/tool/receipt_previews_test.dart` with `RECEIPT_PREVIEW_DIR` | 1 passed (writes pictures) |
| OFF | `test/features` | 862 passed |
| CLD | `test/features test/app` | 66 passed |

Analyzer: no errors or warnings in the three. The waiter app was not touched in this part.

## Commands and results (Parts 1 and 2)
Run from the folder named, with `flutter test --no-pub`.
| Folder | Target | Result |
|---|---|---|
| SM | `test/features test/core` | 1913 passed, 8 skipped. Ran before the total column was widened and before the new audit checks |
| SM | `test/features/order_history_test.dart test/core` (after) | 321 passed |
| SM | `test/features/*refund* test/features/start test/features/theme_screens_test.dart` (after) | 54 passed, 7 skipped |
| SM | `test/features/{sales_views,cash_dialogs,desktop_layout_audit}_test.dart` (final) | 117 passed, 84 of them the audit |
| SM | `test/app test/package_boundaries_test.dart` (final) | 12 passed |
| OFF | `test/features` (after) | 862 passed |
| CLD | `test/features` (after) | 56 passed |
| CLD | `test/app` (final) | 9 passed |

The start-picture tests are skipped unless given a folder (`--dart-define=START_PICTURES=<folder>`).
`flutter analyze --no-pub --no-fatal-infos`: no errors or warnings. Infos: SM 270 (269 deprecations, 1 style), OFF 221, CLD 21, waiter 15.

**Not run:** the `data` and `domain` tests in all three packages, `SM/test/tool`, the cloud app's `test/cloud`, any Windows or macOS build.

## Changed files
`SM/lib`: `features/start/start_screen.dart`, `app/{app,till_status_bar}.dart`, `core/l10n/app_strings.dart`, `core/ui/tokens.dart` (`s32`), `core/ui/widgets/{pos_widgets,mono_amount}.dart`, and the files in the "Fixed" table.
Other modified files in `SM`, `OFF` and `CLD` were already changed by others and I did not touch them.

Existing tests changed:
- `SM/test/features/arabic_screens_test.dart`: expected the identity grid and help line, now removed.
- `SM/test/features/theme_screens_test.dart`: looked for the accent on the divider, now removed.
- `SM/test/core/localisation_test.dart`: four new strings.
- `SM/test/features/order_history_test.dart`: reads the customer cell as `ItemName`; same expected text.
- `OFF/test/features/business_logo_card_test.dart`: start-screen logo group.
- `CLD/test/features/till_status_bar_test.dart`: two tests added.

New: `SM/test/features/start/` (3 files), `SM/test/features/desktop_layout_audit_test.dart`, `OFF/test/features/start_shell_test.dart`.

## Requests received, not done
From F: F-5, F-8, F-9, F-11. From G: G-04 and the till half of G-03. All change order, table or payment behaviour, so under the brief they need the owner's approval first. I did not check these findings myself.

## Requests
- **B:** XORD-018.
- **Coordinator:** full suites for the three packages; `XORD` numbers for the "Fixed" and "Found, not fixed" rows.

## Owner decisions
1. Start screen: warnings are below the sign-in button, so the button stays in one place. Move them above it?
2. Cash in/out in Arabic: move the amount to the right, under its label (recommended), or keep it on the left as the code intends?
3. "Pending and reserved counters": I read this as the queued and held sync counts, as nothing in the code is called reserved. The queued figure inside the "terminal rejected" warning stays, as part of the warning. Correct?
4. Show the words "Powered by" at 1024 too? Room there is tight.

## Not reached
The real app window, printing on paper, back-office panes, cloud mode and dark theme in Part 2, manager roles, Windows itself.
