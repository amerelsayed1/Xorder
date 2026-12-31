# Every place an image is uploaded (agent D), 2026-12-29

Found with `grep -rnE '<ImageUploader|type="file"' apps packages/ui/src --include='*.vue'` and, for the POS, a search for `FilePicker`. Paths are under `apps/xorder-cloud/`.
Server rule for all web uploads: `POST /api/uploads/image`, jpg, jpeg, png, webp, avif, up to 4096 KB and 10,000 px a side. It saves WebP at quality 85, longest side 2000, and keeps transparency.

| # | Page, field | Folder, placement | Shape saved | Where guests see it | New dialog |
|---|---|---|---|---|---|
| 1 | `web/pages/dashboard/ItemForm.vue`, item photo | items, `item` | 4:3 crop | menu card, item details, cart, offers | yes, checked in the browser |
| 2 | `web/pages/dashboard/ProfileView.vue`, logo | logos, `logo` | square, transparent space allowed | top bar, hero, info window, receipt | yes, checked |
| 3 | same page, cover | covers, `cover` | 3:1 crop | hero from 901 px up, shared link. **Never on phone or tablet** | yes, checked |
| 4 | `web/pages/dashboard/MenuPopupView.vue`, offer photo | items, `popup` | whole photo | popup, never cut | yes, checked |
| 5 | `web/pages/dashboard/settings/QrBuilderView.vue`, QR logo | logos, `qr_logo` | square, transparent space allowed | centre of the QR code | yes, opened and uploaded; printed code not compared |
| 6 | `web/pages/dashboard/CategoriesView.vue`, category photo | categories, `category` | 1:1 crop | **nowhere** (the dialog says so) | yes, opened and cancelled |
| 7 | `web/pages/admin/RestaurantForm.vue`, logo and cover, two layouts (lines 583, 584, 765, 766) | logos, covers | as 2 and 3 | as 2 and 3 | yes through the shared component; page **not opened** |
| 8 | `web/pages/admin/settings/IndustriesSettings.vue` | uploads, `industry` | 4:3 crop | landing page tiles | yes, checked and compared at 390 and 1440 |
| 9 | `web/pages/admin/settings/FeaturesSettings.vue` | uploads, `feature` | 1:1 crop | **nowhere**: the landing page draws fixed features and does not read these images | yes, checked (the dialog says customers do not see it) |
| – | `web/pages/dashboard/ItemsView.vue:700` | – | – | CSV/Excel import, not an image | excluded |
| 10 | POS: `xorder-pos/apps/xorder_pos_offline/lib/features/admin/presentation/business_logo_card.dart` | local database | none | start screen, receipt | no, E's file; see below |

- Pasting a web address works as before: no dialog, no copy is made, and the picture cannot be cropped.
- There is no drag-and-drop upload anywhere. The box only looks like one.

## What the POS logo card needs (E)
Today it saves the picked PNG or JPG at once: no preview first, no crop. To match the web:
1. After the pick, show the logo at 200 x 110 (start screen) and in the receipt header, both whole, before `repository.save`.
2. Cancel must keep the old logo. A failed read already does.
3. No crop is needed: both places show the whole logo.
