# Agent C: guest menu and landing page (29 Dec 2026)

## Changed files (all under `apps/xorder-cloud/apps/`)
**Menu.** `menu/src/app.css`, `App.vue` (table banner and currency symbol only; order sending untouched), `components/`: `BillRequestButton`, `BranchesPage`, `CartDrawer`, `Hero`, `ItemModal`, `MenuGrid`, `RestaurantInfoModal`, `ReviewPromptModal`; `composables/useLocale.js` (two `menu_empty_*` keys per language; the popup keys there are not mine). New: `lib/bidi.js`, `lib/currency.js`, `lib/emptyMenu.js`, their tests, `imageFrames.test.js`.
**Landing.** `landing/src/LandingView.vue`, `components/WhatsappStory.vue`, `i18n/messages.js`. New: `lib/planPrice.js` and its test (the coordinator later changed both to Latin digits).
**Report.** `IMAGE_PLACEMENTS.md` (corrected: the details window goes from 0.39:1 to 3.1:1).
Not changed by me, though they show as modified in `menu/`: `MenuPopup.vue`, `lib/popupCard*`.

## Commands
- `./node_modules/.bin/vitest run apps/menu apps/landing` (from `apps/xorder-cloud`): 12 files, 54 tests, all passed (after round two).
- `git diff --check -- apps/menu apps/landing`: clean.
- **Not run:** production builds, full test suite, any real phone, Safari or Firefox. All viewing was in the built-in browser (Chromium), on the QA servers.

## Round two (H and D findings)
| Item | Now | How checked |
|---|---|---|
| H-07 last quantity button cut | The stepper has 120px (three columns plus its border). A long price goes under "Add to cart" when the button is narrow | measured with 12345.50 at 320, 360, 390, 560, 561, 1440, AR and EN: nothing cut, price inside the button, no sideways scroll; seen at 320 AR/EN and 390 AR |
| H-21 × without a name | "إغلاق" / "Close" on the call-staff and review windows | read in the page, AR and EN. No nameless button on the menu page, the table page or in these two windows; the × in the other windows already had names in code |
| H-22 empty menu | "القائمة ليست جاهزة بعد" / "The menu is not ready yet" when nothing is typed; the old words stay for a search | seen at 330: empty AR and EN, search AR (data set in page memory) |
| D: line at the landing photo tile's edge | Gone; tile size unchanged (171 × 170 at 390, 233 × 170 at 1440) | seen at 390 beside the old style, which showed the line |
| `imageFrames.test.js` | Also covers the popup and the landing tile | in the test run above |
| `IMAGE_PLACEMENTS.md` section 3 | Rewritten for D12 | popup measured at 5 widths |

**Plan prices, Arabic (owner: "749 ج.م"):** 749 ج.م and 1,999 ج.م at 320, 390 and 1440: Latin digits, number to the right of ج.م, one line, inside the card. The other two QA plans say "تسعير مخصص". Picture: `evidence/final/landing-plan-prices-ar-320-390.jpg`. No other price or amount on the page has Arabic digits. What still has them: the sample phone pictures and the hero sample order card (quantities, "٣ أصناف", "٧:٣٠ م"), and **the times in the day example (٩:٠٠ ص, ١:٣٠ م, ٦:٠٠ م, ١١:٠٠ م)**, which are normal page text, not a picture. Left alone.

## What changed for the guest
| Before | Now | How checked |
|---|---|---|
| Header buttons in the same order in both languages | Mirrored in Arabic | seen at 360, 390, 761, 901 AR and EN |
| Restaurant name cut at 360 (XORD-096) | Two lines; at 380 and below only the language you can switch *to* is shown | seen at 360 AR and EN. A long name is still cut after two lines |
| "Add to cart" bar partly under the screen edge on long items (H-03) | Whole bar visible | measured in Arabic at 360, 390, 560, 561, 900, 901, 1440: gap 0 |
| × scrolled away in cart, item (900 and below) and info windows | Stays in the corner | item window measured after scrolling at all 11 widths, both languages. Cart and info: position at rest only, the test content did not scroll |
| Full stop on the wrong side of English text in the Arabic menu (and the reverse) | Correct: names, descriptions, options, notes, address | seen at 360 |
| Old and new price swapped in Arabic; long name broken mid-word beside two prices | Same order in both; stacked on phones | seen at 360 and 390 |
| English phone card: "+ 1 −", so a quick second tap on + removed the item | "− 1 +", as in the cart | seen at 360 and 390 |
| Info window, Arabic: "45-30", "EGP" with Arabic digits | "30–45", ج.م, Latin digits like the prices | range and hours seen; **minimum order changed but not seen** (QA has none) |
| Cart note icon blank | Pencil shows | seen |
| Hero text touched the photo edge at 901 | 46px margin both sides | measured at 901 to 1440 |
| Landing: price and currency could split | Never split; the size follows the card | seen with 5 plans at 1024 AR |
| Landing: failed content showed one line, no retry | Clear message and "Try again" | failure simulated in both languages; retry worked in Arabic |
| Landing: story arrow pointed sideways between stacked cards | Points down on phones | seen at 390 AR and EN |
| Landing: Arabic typed on the English page misordered; list arrow on the border | Fixed | seen at 360 |

**XORD-052:** the original "؟T1" reading was already correct for Arabic. Labels are now isolated too; checked with `3 VIP Terrace` and `تراس (B-2)`.
**XORD-089:** already right: "رقم الطلب: ORD-13", seen in the success window (state set in page memory, no order sent).
I ticked nothing in the QA findings file.

## Widths
Both languages at 360, 390, 560, 561, 760, 761, 900, 901, 1023, 1024, 1440: no sideways scroll on the menu or the landing page. This was **measured** at all eleven; I **looked** only at the widths named above. The menu's frames were measured again after the changes and equal the tables in `IMAGE_PLACEMENTS.md` (product card with several products, details window, logo; cover height at 901 and up). The lone-product card and cart photo were not measured again.

**After A's theme v2:** whole landing page looked through at 390 and 1440, both languages. Nothing was broken. I moved the page to the shared gutter (24/20/16; it was 24/16) and drew the list arrow like the shared one.

## Landing page content (section P2)
| Topic | On the page? |
|---|---|
| Price | Partly. Monthly prices from the plan list; plans without a price say "custom pricing". No word on tax, yearly price or setup cost |
| Benefits | Yes: features, a day example, WhatsApp story, "why digital", no commission |
| Hardware | **No.** Nothing on printers, tablets or computers |
| Offline use | **No** |
| POS | Only a line in the plan table, not explained |
| Demo | Yes: live menu, QR, "request a demo" |
| Free trial | **No** mention |
| Contact | Lead form. WhatsApp button only if a number is set (empty in QA). The API sends an email address but the page never shows it |

**If content fails to load:** the whole page depends on one request, although most text is already inside the app. The visitor now gets a message and a retry, but still no contact, and the header links lead nowhere.

## Defects left
| P | Where | Expected / actual | Owner |
|---|---|---|---|
| P2 | Landing, content request fails | a way to contact us / none | owner, then C |
| P3 | Menu header at phone size, both languages | 44px controls / info, share, WhatsApp 36; language 30 × 29; footer social links 31 | C, needs a choice: five 44px buttons do not fit at 360 with the name |
| P3 | Review window | main button filled / "Send feedback" looks the same as "Skip" (`.bill-primary` is private to `BillRequestButton.vue`) | C, after approval |
| P3 | Counter QR page, long restaurant name, 360 | till name visible / cut off with the name | C |

## Requests
- **D:** the details ranges in `placements.js` are corrected (done by D). `imageFrames.test.js` reads D's table: if D renames a frame, that test must change too.

## Owner decisions
1. Which contact to show when the page fails: a fixed WhatsApp number or email? Or show the built-in text without the prices?
2. Add hardware, offline use and trial to the landing page? I need the true facts; I invented none.

## Risks
- Sticky × and card-sized prices use newer CSS; not tried on old phones.
- At 380px and below the current language is no longer shown in the header.

## Not reached
Real tracking orders (pages checked with data set in memory, 360 only), user details window (nothing opens it), branches page (its menu button is hidden; arrow changed but not seen), combos in the QA menu, the popup with real cards (measured with cards set in page memory), text-only layouts after the changes, dark theme (the menu has none).

## Left behind in QA
Opening table links created table sessions on T1 and T2. No order, lead, review or bill request was sent. The guest cart in the shared browser still holds one item (id 21) that I did not add.
