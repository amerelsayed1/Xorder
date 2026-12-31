# D · Image editor, previews, upload

Date 2026-12-29, working tree on `e8df7abc`, nothing committed. Paths under `apps/xorder-cloud/`.
Other papers: `IMAGE_INVENTORY.md` (every upload point), `IMAGE_ORIGINALS_PROPOSAL.md` (proposal only).

## What changed
Choosing a photo now opens a dialog: move it, zoom, see it in every guest frame, then Save. Only the cut picture is uploaded. The form's own Save still decides. No database, API or package change.

- New, `packages/ui/src/image/`: `placements.js` (the frame table), `geometry.js`, `source.js`, `useImageEditor.js`, `ImageEditor.vue`, `FramePreview.vue`, `testing.js` and four test files.
- Changed: `packages/ui/src/ImageUploader.vue`, `packages/ui/src/composables/useImageUpload.js`, `packages/ui/src/i18n/index.js` (one `image_editor` block in each language), one `placement` prop each in `MenuPopupView.vue` and `settings/QrBuilderView.vue`, and (second round) `apps/web/src/pages/admin/settings/IndustriesSettings.vue` and `FeaturesSettings.vue`, which now open the same dialog. Other edits visible in these page files are not mine.
- Photos over 4 MB now work, because the cut picture is shrunk first (a 42 MB, 9000 x 6000 photo opened in 3.0 s and saved in 0.9 s).
- The upload box said GIF was allowed. The server always refused it. The text is corrected.

## After C's correction
- Item details ranges are now phone 1.28 to 3.12, tablet 1.85 to 2.86, computer 0.39 to 0.7.
- Two worst-case previews were **added**: `details_short` (560 x 180) and `details_many` (390 x 994). No frame was renamed.
- The "always visible" area uses the worst case, because that is what its name says: the middle 29% x 43% of the photo. C suggested the milder one.
- The worst cases do not raise the advised photo size (1627 x 1220).
- The popup change at 03:24 (no title, no white frame, wider photos) is the owner's own request (D12 in `docs/features/menu-offers-dialog/FEATURE.md`, as told by the coordinator). My table follows it: 358 wide on a phone, 480 on a computer, three-photo strip 117 x 180. No test guards these sizes.

## Second round: the two Super Admin pages
Checked as Super Admin on `admin.localhost:5280`, 1440, English, indigo theme. Arabic, 390 and tablet were not checked on these pages.

| Check | Industries | Features |
|---|---|---|
| Choosing a photo opens the dialog, nothing is uploaded yet | verified | verified |
| Preview | landing tile, phone 171 x 170 and computer 233 x 170 | none; it says "Customers do not see this image today." |
| Escape leaves the card as it was, focus returns to the file button | verified | not run (same code) |
| Save in the dialog changes the card only; "Unsaved changes" appears | verified | verified |
| Leaving the page without Save changes drops the image | not run | verified |
| Save changes, then Publish | verified; the landing page shows the same crop | not run |

- The upload failure message is now shown inside the dialog, with Retry. The old line on the page and its unused text (`image_upload_failed`) were removed. A failed upload was not repeated on these two pages.
- Text fixes: "in the menu" was dropped from the not-shown message, and the hint no longer mentions previews when there are none (this last one: unit test only, not looked at again in the browser). Hidden images are still not shown.
- Uploads went through the page to the QA folder and were served with 200, without copying. `apps/api/storage/app/public` holds only `.gitignore`.

## Preview compared with the published guest menu
Method: grid photos with lettered cells, moved off centre, saved, menu reloaded at that width, cells and cut edges compared by eye. Pairs: `evidence/crop/01` to `24`.

**Compared, 22 match (01 to 20, 23, 24):**
- Item, landscape photo: card at 390, 768 (only item) and 1440; details at 390, 768 and 1440; cart 62 px; details at 560 x 180; details at 390 x 994; three-photo offer strip at 390.
- Item, portrait photo: card at 390 and 768 (3:2).
- Popup, portrait photo, whole: 390 and 1440.
- Logo, transparent and wide: top bar at 390, info window at 390, hero at 1440.
- Item, square photo, menu in **English** at 390: card and details (19, 20).
- Landing page tile: 390 and 1440 (23, 24).
- Cover: hero at 1440. At 390 and 900 it is not shown, as the dialog says.

**Two-photo offer strip at 390 (21, 22): not the same as the preview.** The dialog previews the three-photo strip (117 x 180). With two photos each frame is 177.5 x 180, so guests see more at the left and right. Top and bottom are the same, and nothing in the preview is lost.

The tall 390 x 994 window was forced by adding empty space to the text column in the page, not by a real item with 20 options. The small previews in pairs 03, 16 and 19 are too blurred to read the letters: compared by the place of the yellow mark and the cell colours (03, 19) and by the logo's edges (16). The previews in pairs 15 and 16 were taken after reopening the dialog with the same file and position, not in the session that was saved. In the pictures the badge and close button can be on opposite sides: the dashboard was in English and the menu in Arabic.

**Not compared:**
- Two- and three-photo strip at 1440 since the popup changed.
- Logo top bar at 1440 (seen, not paired), receipt, printed QR stands, order tracking pages, browser icon.
- QR centre: dialog and upload seen, the finished code was not.
- Shared link picture (WhatsApp).
- Text-only menu layouts, combos on the menu, and the English menu beyond the square photo at 390.

## Other checks
| Check | State |
|---|---|
| Dialog at 390 (Arabic only): no sideways scroll, buttons 44 px high. At 1440 (Arabic and English): looked right | verified in the browser |
| Super Admin (indigo) theme at 1440 | verified |
| Dialog at tablet width; `RestaurantForm` | **not run** |
| GIF, damaged, half-downloaded, not an image, over 10,000 px: clear message, old picture kept | verified, Arabic text read |
| Sideways phone photo stands upright; small photo warns | verified |
| Connection lost: message, Retry, old picture kept; double click sends once | verified, by faking the failure in the page |
| "Edit" brings back the same crop; Escape closes only the dialog, not the panel behind; Tab stays inside | verified |
| Paste a web address | verified (used to put the logo and cover back) |
| Transparency survives the server | verified (saved logo has clear corners) |
| Real phone, touch pinch, Safari, Firefox, screen reader | **not run** |

The file picker was driven by the browser tool for the first files; later files were set from page script.

**Found and fixed while testing:** the browser calls a half-downloaded photo "loaded", so a partly blank picture could be saved. It is now refused, with a test; a browser that lacks this check still accepts the photo (unit test only). Focus went to the top of the page after Save; it now stays on the upload control. The info-window logo preview had a cream background; the real one is white.

Tests:
- `npx vitest run packages/ui/src apps/menu/src/imageFrames.test.js` → 9 files, **84 passed** (again after the last text fix)
- `npx vitest run apps/web/src/lib/menuPopupForm.test.js` → **11 passed**
- `npx vitest run apps/web/src` → **142 passed** (after the two admin pages; no test covers these two pages themselves)
- Web build and full suites: **not run** (coordinator).

## Defects
None of these was found in `XORDER_QA_FINDINGS.md` (searched for category photo, landing, storage, replaced and unused files).

| Priority | Route, role | Width, language | Expected | Actual | Evidence | Owner |
|---|---|---|---|---|---|---|
| P3 | Super Admin, saving any landing section | all | fields the form does not know are kept | the server drops them: `pricing.billing` and each plan's `cta`, `price_monthly`, `price_yearly`. No front end reads them today, so nothing visible changes. It was so before this work | QA row compared before and after one publish; `UpdateLandingContentRequest.php`, `LandingContentController.php` | cloud API |
| P3 | landing page, industry tile | 390 and 1440 | the photo ends at the edge | a line about 1 px wide from the opposite edge of the photo shows at the border (the background repeats under a transparent border) | pairs 23, 24 | C (`LandingView.vue:890`) |
| P2 | `/admin/categories`, owner; guest menu | all, both | the photo shows, or no upload is offered | guests never see it. The new dialog says so | dialog seen; the menu part read in `MenuGrid.vue`, and C searched too | C, owner decision |
| P2 | Super Admin, landing Features | all, both | the photo shows on the landing page | the page never reads it. The dialog now says so | dialog seen; the landing part read in `LandingView.vue` | owner decision |
| P3 | any upload | – | a replaced photo is removed some day | nothing deletes it | **source only** (`ImageUploadService.php`) | proposal |

## Requests
- **C:** let `imageFrames.test.js` cover the popup and the landing tile, and update section 3 of `IMAGE_PLACEMENTS.md` for D12.
- **E:** see the POS part of `IMAGE_INVENTORY.md`.

## Risks
- The table copies sizes from the menu's CSS. C's test guards the item frames only.
- **Cloud and POS (XORD-021, XORD-024):** a wide logo is now saved inside a transparent square, so circles do not cut it. The same `logo_url` goes to the tills, so a **newly uploaded** wide logo looks smaller on the start screen, the receipt header and the QR stands. Logos already saved do not change. Not seen on a till.
- Everything ran in one Chromium browser. Safari on iPhone, a likely owner device, was not tried.

## Owner decisions
1. (The coordinator is asking; nothing changed.) Wide logos: keep the safe square, or save the logo's own shape and let circles cut it?
2. Category photo: show it on the menu, or remove the upload?
3. Marked "always visible" area: the worst case (29% x 43%, now) or C's usual case (about 48% x 49%)?
4. Keep originals (see the proposal)?

## Clean-up
Round one: test items, categories and popup cards deleted, popup off, logo and cover addresses put back, my nine uploads removed from project storage.
Round two: items 25 and 26, category 9 and the popup card deleted, popup off, my four uploads removed from the QA folder, the old "Crop item" removed from the shared guest cart, menu language back to Arabic, tab closed. The QA landing content was changed by one publish and is back to exactly what it was (I wrote my saved copy into the QA database row and compared it).
Left: soft-deleted rows may stay in the QA database, and copies of my nine round-one pictures (`01MAZN…` and `01MAZP…`) stay in the QA served folder. One more file there, `items/01MAZQ42VCSVSAPPZ9A8XEEAMM.webp`, is not mine and was not touched.
