# Proposal: keep the original photo and a crop for each place (not built)

**Why.** We save one cut picture and every frame cuts it again. One item photo is shown from 0.39:1 to 3.1:1, so only the middle 29% x 43% is always visible. Also, "Edit" can only start from the original until the page is left.

**Recommended: original plus one focal point per place.** The owner drags once; a place can have its own point if needed.

| Topic | Proposal |
|---|---|
| Storage | New table `image_assets`: `id`, `restaurant_id`, `original_path`, `width`, `height`, `placements` JSON (`{"item":{"zoom":1.2,"cx":0.6,"cy":0.4}}`), timestamps. Nullable `image_asset_id` on `menu_items`, `restaurants` (logo and cover), `menu_popup_cards`, `categories`. Only new, empty columns. |
| Files | Original re-encoded by the server as today (removes GPS data), longest side 4000, **not public**. About 1 to 3 MB each. |
| Old apps | `image_url` stays and still holds the finished cut picture, so the POS and today's menu change nothing. |
| New menu | May read an optional `image_focus: {x, y}` and use it as `object-position`. Missing means centre, as today. |
| Permissions | The asset must belong to the signed-in restaurant, checked on the server, on read and on write. |
| Rollout | 1 add table and columns, 2 server writes both, 3 dashboard uses the original for "Edit", 4 menu reads the focus. Each step is safe alone. |
| Rollback | Turn off steps 4 and 3; `image_url` still works. Leave the table in place. |
| Old photos | No backfill. An old photo has no original; "Edit" offers only "Choose another photo". |
| Cleanup | Today the server never deletes a replaced picture. Add a weekly job: list files no row uses, older than 30 days, report first, delete only after the owner agrees. |

**Cheaper first step:** only `image_focus` with no original kept. It fixes the framing but not the editing.

**Owner decides:** go or no-go, how long to keep originals, and disk space (about 2 GB per 1,000 photos).
