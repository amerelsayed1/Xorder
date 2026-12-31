# Where guests see an uploaded image (agent C, for agent D) — 2026-12-29

**How measured.** Computed styles and `getBoundingClientRect()` in the running guest menu (`:5275`, working tree), each width in its own same-origin iframe, 800px high, Arabic, layout `photo`: 360, 390, 560, 561, 760, 761, 900, 901, 1023, 1024, 1440. A category with one product and one with four. Ordering, the lone product and the popup cards were set in the page's memory only; nothing was written to the database. Rows marked *(source)* were read from code, not measured.

Every `cover` image has `object-position: 50% 50%`. Nothing in the menu reads a focal point. Framing does not change with language; only the badge side does.

> **Corrected 03:15 (details window and safe area):** the first version measured that window at one height, with no options. It gets much taller with a long option list. See section 2.

## 1. The four product rules in TASKS.md: all confirmed

| Rule | Result |
|---|---|
| Desktop default 16:10 cover | **Confirmed** from 901px up, for one product and for several |
| Up to 900px, several products, 3:2 cover | **Confirmed**, 561 to 900 |
| Up to 900px, only product, 16:9 cover | **Confirmed**, 561 to 900 (`:has(> .product-card:only-child)` wins over the 3:2 rule although it is written first) |
| Up to 560px, 88 × 88, radius 12 | **Confirmed**, for one product **and** several; the 16:9 lone-card rule is overridden |

760/761 and 1023/1024 change nothing for images. The column count changes at 1180/1181 (3 to 4): size changes, ratio does not.

## 2. Product photo (`menu_items.image_url`; combo `image_url` uses the same card and window *(source: QA has no combo)*)

### Card on the menu — `MenuGrid.vue`, `.product-image-wrap > img`
| Width | One product in the category | Several |
|---|---|---|
| 360, 390, 560 | 88 × 88 (1:1) | 88 × 88 (1:1) |
| 561 | 531 × 298.7 (16:9) | 259 × 172.7 (3:2) |
| 760 / 761 | 730 × 410.6 / 731 × 411.2 (16:9) | 358.5 × 239 / 359 × 239.3 (3:2) |
| 900 | 870 × 489.4 (16:9) | 428.5 × 285.7 (3:2) |
| 901 | 338 × 211.3 (16:10) | 269 × 168.1 (16:10) |
| 1023 / 1024 | 338 × 211.3 (16:10) | 309.7 × 193.5 / 310 × 193.8 (16:10) |
| 1440 | 338 × 211.3 (16:10) | 332 × 207.5 (16:10) |

- **Fit** cover, centred. **Background** `#f7ecd7` (cream), seen through a transparent picture.
- **Corners.** ≤560: the thumbnail itself, 12px on all four, inset 10px in a 14px-radius card. 561–900: the photo has no radius of its own; the card (radius 16, 1px border) clips the **top two** corners. ≥901: same, card radius 20.
- **Badge "الأكثر طلبًا"** (`is_featured`). ≥561: top 12, start 12 (right in Arabic, left in English), 69 × 29 in Arabic. ≤560: centred pill, 6px from the bottom, 50 × 18, inside the thumbnail.
- **Unavailable:** a centred dark pill, plus a 40% white veil and `grayscale(.35)` on the card.
- **No text over the photo.** Name and price are below it (≥561) or beside it (≤560).
- Layouts `text-grid` and `text-list` (`menu_layout`) hide the card photo at every width *(source)*. The details window still shows it.

### Product details — `ItemModal.vue`, `.modal-image-wrap > img`
| Width | Size at 800px high | Rule |
|---|---|---|
| ≤560 | full width × 208 (360 × 208, 390 × 208, 560 × 208) | height 26vh, at least 180 |
| 561 | 527.3 × 240 | height 30vh, at least 210; width `min(600px, 94vw)` |
| 760–900 | 600 × 240 | same |
| 901 | 389.6 × 610 | **tall**: 46% of `min(920px, 94vw)`, at least `min(610px, 92vh)` high |
| 1023–1440 | 423.2 × 610 | same |

- Cover, centred, same cream background. Sheet corners clip it: ≤560 radius 24 at the top only; 561–900 radius 26 at the top; ≥901 radius 26 on the start side (right in Arabic).
- Overlays: close button 38 × 38, 14px from the top at the **end** (left in Arabic). On ≤900 it lies **on the photo**; on ≥901 it is over the text column. Badge top 12 start 12 (≤560: bottom pill).
- **The height is not fixed.** Measured again at 667, 700, 800 and 1080 high, with no options and with 20:

| Width | 667 | 700 | 800 | 1080 |
|---|---|---|---|---|
| 390 | 390 × 180 | 390 × 182 | 390 × 208 | 390 × 281 |
| 560 | **560 × 180 (3.1:1, the widest)** | 560 × 182 | 560 × 208 | 560 × 281 |
| 900 | 600 × 210 | 600 × 210 | 600 × 240 | 600 × 324 |
| 901, no options / 20 options | 390 × 610 / 614 | 390 × 610 / 644 | 390 × 610 / 736 | 390 × 610 / **994 (0.39:1, the tallest)** |
| 1024 and 1440, no options / 20 options | 423 × 610 / 614 | 423 × 610 / 644 | 423 × 610 / 736 | 423 × 610 / 994 |

- Formulas. ≤560: `100vw × max(180, 26vh)`. 561–900: `min(600, 94vw) × max(210, 30vh)`. ≥901: `0.46 × min(920, 94vw)` wide, and as high as the window, from `min(610, 92vh)` with short text to `92vh` with many options.
- **The hardest frame.** One file is shown from 0.39:1 to 3.1:1 here, and 1:1 to 16:9 on the cards. A preview of the card alone does not tell the owner what this window cuts. Suggested pair for the preview: 390 × 208 (phone) and 423 × 610 (desktop).

### Cart line — `CartDrawer.vue`, `.cart-item > img`
62 × 62 at every width, cover, radius 12, cream background, no overlay.

### Safe area for one product file
For a picture W wide and H high, centred:
- **normal case** (item with few options, 800-high screens): `0.64 × H` wide and `W ÷ 2.7` high;
- **worst case** (many options on a tall monitor; 560-wide window on a short screen): `0.39 × H` wide and `W ÷ 3.1` high.

Example, 1600 × 1000: normal 640 × 593, worst 390 × 516. Use the normal case for the marked area; the worst case is rare.

## 3. Popup photo (`menu_popup_cards.image_url`) — the owner's design (D12), do not change
`MenuPopup.vue`. The window has no panel and no title: it is transparent, `min(480px, 100%)` wide, with 16px of backdrop at each side up to 640. The photo is as wide as the window. Card and list radius 18 clip the photo's top corners. Cream background behind the photo itself. No overlay; the type badge is under the photo. Measured again after D12 at 360, 390, 640, 641 and 1440.

| Case | ≤640 | ≥641 |
|---|---|---|
| **One photo** (the owner's own, or a single item's): **contain, whole photo, own ratio**, max height 60dvh | 360: 328 wide; 390: 358; 640: 480 | 480 wide |
| Two item photos, side by side, 3px gap: cover | 180 high; 162.5 / 177.5 / 238.5 wide | 238.5 × 200 |
| Three item photos: cover | 180 high; 107.3 / 117.3 / 158 wide | 158 × 200 |

A 1:2 poster hits the 60dvh cap (480px on an 800px-high screen) and shows cream bars at its sides. The owner's own photo is always the "one photo" case, so D's preview is: contain, whole photo.

## 4. Logo (`restaurants.logo_url`)
| Place | Width | Size | Fit | Shape / frame | Behind it |
|---|---|---|---|---|---|
| Menu top bar, `.brand img` | ≤900 | 39 × 39 | cover | circle, 2px white border | `#fffdf7` |
| | ≥901 | 46 × 46 | cover | same | same |
| Hero, `.restaurant-profile > img` | ≥901 only | 106 × 106 | cover | circle, 5px white border | the cover photo and its dark overlay |
| Restaurant info window | all | 54 × 54 | cover | radius 14 | white |
| Side menu (its button is hidden now) | all | 42 × 42 | cover | circle | cream |
| Order tracking and pickup pages (`/menu/o`, `/menu/p`) *(source)* | all | 36 × 36 | cover | radius 10 | page background |
| Browser and home-screen icon *(source, `BrandImageService`)* | – | 256 × 256 PNG | cover, centred, on the server | square; phones round it | transparent kept |
| QR code centre *(source, `QrCodeService`)* | – | 20% of the code, 8% padding, from a 160px copy | **contain** | box radius 12% | the QR background colour |
| Printed QR stands *(source, `QrPrintView.vue`)* | – | max 14mm high, 60% wide; A4 38mm × 105mm; A5 27mm × 74mm | **contain** | none | the print design's colour |
| Till receipt *(source, `receipt_paper.dart`)* | – | max 120 printer dots high, content width | **contain** | none | white paper, greyscale |
| Till start screen *(source, `RestaurantLogo`)* | – | about 220 × 140 max; E is changing it to 200 × 110 | **contain** | none | theme colour |

**Note for the brief ("logos using contain").** On the guest menu the logo is **cover in a circle**, not contain. A wide logo loses its sides there. The border is inside the size (`border-box`), so the visible circle is 35, 42 and 96px across. Show both in the preview: the circle (cover) and the receipt/QR (contain, on a light background). Changing the circle to contain would change existing framing, so it was not done; it is an owner decision.

## 5. Cover (`restaurants.cover_image_url`)
| Place | Width | Size | Notes |
|---|---|---|---|
| Hero, `.hero-image` | ≤900 | **not shown** (`display: none`) | the file is not visible to a phone guest at all |
| | ≥901 | full window width × 310: 901 × 310 (2.9:1), 1024 × 310 (3.3:1), 1440 × 310 (4.6:1), 1920 × 310 (6.2:1, calculated) | cover, centred, no radius |
| Link preview (WhatsApp, Facebook) *(source)* | – | whole picture, longest side ≤1200, JPEG | cover first, logo if there is none. Apps crop it their own way |

Overlay: dark brown gradient, 30% to 80% (`#1a130b4d` → `#1a130bcc`). It is darkest where the name is: **right in Arabic, left in English**. Logo and name lie on it: 46px from the start, 38px from the bottom. Because height is fixed, a wider window cuts more from the top and bottom: safe area is the **centre band**, about a fifth of a 4:3 photo's height at 1920.

## 6. Category photo (`categories.image_url`)
**Not shown to guests anywhere.** `MenuGrid.vue` reads it into `section.image` but no template draws it (searched all of `apps/menu/src`, `CategoryTabs.vue` included); `.section-icon img` (36 × 36, cover, radius 11) is left-over CSS. Only the dashboard list shows it. D's dialog must not promise a guest preview for it. Owner decision: show it on the menu, or say so next to the upload.

## 7. Landing page (Super Admin, Industries)
`LandingView.vue`, `.lp-industry--photo`: a CSS **background**, cover, centred, radius 22, no border (a transparent one showed the photo's opposite edge as a thin line; fixed, tile size unchanged). QA has no uploaded photo, so the class was applied to a real tile.

| Width | 360 | 390 | 560 | 561 | 760 | 900 | 1023 | 1440 |
|---|---|---|---|---|---|---|---|---|
| Size | 156 × 170 | 171 × 170 | 256 × 170 | 160 × 170 | 227 × 170 | 273 × 170 | 232 × 170 | 233 × 170 |

Overlay: dark from the bottom (90% → 66% at 40% height → 4% at the top), white label at the bottom start. Height is a minimum and grows with a long label. The hero photo and logo there are fixed files, not uploads.

## 8. Limits that apply to every upload *(source)*
jpg, jpeg, png, webp, avif; 4096 KB; sides ≤10000px. The server re-encodes to WebP at quality 85 and scales down to 2000px on the longest side, never up. It keeps transparency. So a crop larger than 2000px gains nothing.

Largest real need at 2× density: product 1740 × 979 (lone card at 900px) and 846 × 1220 (details window, few options; up to 846 × 1988 on a 1080-high screen with many); popup 960 wide; hero logo 212 × 212; cover 2880 × 620 at 1440, which the 2000px limit cannot reach.

## 9. Sharing the rules with D's preview without rewriting the menu
1. **One small data file, owned by D:** `packages/ui/src/image/placements.js`, holding for each placement the ratio or size, fit, radius, badge position and width range from this page. D's dialog draws its frames from it.
2. **The menu's CSS stays as it is.** `apps/menu/src/imageFrames.test.js` (added by C) reads `app.css` and D's `placements.js` and fails if the product ratios, the 88px thumbnail, the 62px cart photo or the details window heights stop matching.
3. **Do not import the menu's components or `app.css` into the dashboard.** `app.css` sets global rules on `body`, `button` and `img`, and its media queries follow the dashboard window, not the preview box.
4. If an exact picture is wanted later: load the real menu in an iframe of the chosen width. That needs a way to pass a photo that is not saved yet, so it is a proposal, not part of this work.
