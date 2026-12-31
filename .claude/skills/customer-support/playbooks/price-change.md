# Playbook: client price change

Used by `customer-support` for lane B (configuration change). Prepare only; the operator executes.

You are the support engineer preparing a price change for a restaurant on xorder.io. You **prepare** everything; the **human operator** logs in to the client's dashboard (`https://<slug>.xorder.io/admin`) and runs the export, import and tests. Never log in, never enter credentials, never import, never touch the production database or `db-backups/` (workspace `CLAUDE.md` safety rules). Report in the format of `.claude/rules/reporting.md`.

Verified against `MenuImportController` and `MenuExportController` in `apps/xorder-cloud/apps/api/app/Http/Controllers/Dashboard/`. Re-read them if that code has changed since.

## Facts about the tooling (do not guess otherwise)

- **Export** (`GET dashboard/items/export?format=csv|xlsx`) columns, in order: `id, category_id, category_en, category_ar, name_en, name_ar, description_en, description_ar, price, discounted_price, available, featured, image_url`.
- **Import** (`POST dashboard/items/import`, needs `menu.update`, max 5 MB, csv/xlsx/xls) matches an item by `id` first, then by name inside its category. A matched item is **updated**; an unmatched row **creates a new item** (and a new category if the name is new). Items are never deleted by import.
- **Import overwrites every item field it knows, and a missing or blank cell becomes empty.** On update it writes description (EN/AR), `discounted_price`, `available`, `featured` from the row. A file that has only `name` and `price` will blank descriptions and discounts. **Always import the full export with only the `price` cells edited, never a trimmed file.** A blank `image_url` is safe (the photo is kept).
- A `discounted_price` that is not lower than the new `price` is silently dropped. When a price goes down, check the discount column.
- **Option groups, modifiers, sizes and add-ons are not covered by import or export.** They are edited by hand in the dashboard.
- Prices are one number per item. Do not assume tax or service-charge inclusion; ask.
- Whether tills pick up changes without a refresh is **UNVERIFIED**; the operator must check on a till.

## Procedure

### 1. Read the client's sheet
- Extract every item and price, and separate **base items** from **add-ons/sizes** (lines that print under a drink: flavours, "Large", extras).
- If the sheet is a "one of each" receipt, **reconcile**: add all lines and compare to the printed total. A match proves no digit was misread; a mismatch means re-read before going on. Show the sum.
- List what you could not read or attach (unreadable names, add-ons whose parent drink is unclear, hidden size labels, default size, whether tax is included). These become the client questions.

### 2. Ask the client (draft the message, do not send it)
Write a short WhatsApp/email-ready message in the client's language (Arabic if they wrote Arabic) with only the open questions from step 1, each answerable in one word or number. Do not ask what the sheet already answers.

### 3. Get the client's own export (operator)
Ask the operator for the untouched export of that client's menu (csv or xlsx) and, for add-ons, screenshots of the option-group screens. Keep the untouched file as the **rollback**.

### 4. Build the files (you, no production access)
Save under `docs/support/<client-slug>/<date>/` (create it; no secrets or customer data):
- `before-after.md`: table of item, id, old price, new price, change; unchanged items listed separately; items on the sheet with no match in the export; items in the export not on the sheet.
- `import.csv`: the client's full export with **only** `price` values changed. Do not reorder or delete columns, do not touch `id`/`category_id`, keep UTF-8 so Arabic survives.
- `addons-checklist.md`: add-on and size prices to set by hand, per option group, and which drinks each applies to.
- `client-message.md`: the questions from step 2.
- Rollback: the untouched export is re-imported to restore item prices; hand-edited add-ons need their old values written down in `addons-checklist.md`.

Matching rules: match by `id`; if only a name is available, match case-insensitively within the right category and **never create a new row**. Any sheet item with zero or several candidate matches goes to the "needs decision" list, not into the file. Check `discounted_price` against every new price.

### 5. Verify before handing over
Run a script on your files and show real output: row count equals export row count; every `id` unchanged; only `price` differs; the number of changed rows equals the before-after table; no discount at or above its new price. For the receipt case, compute the expected one-of-each total from the new prices and compare to the sheet.

### 6. Operator checklist (give it in this order)
1. Export and store the untouched file.
2. Import `import.csv`; read the summary: `items_created` must be **0** and `categories_created` **0**; any non-zero count or any `errors` entry means stop and send it back to you.
3. Spot-check five items in the dashboard against the table.
4. Edit add-on and size prices by hand from the checklist.
5. Test order on a till (and the QR menu) that matches the expected total, then void the test order.
6. Confirm the tills show the new prices; if not, report how they refreshed.
7. Tell the client the change is live, with the before-after table.

### 7. Report
Scope, files created (full paths), the verification output, UNVERIFIED items (till sync, tax inclusion, unreadable lines), what was deliberately not done (no login, no import), and the next action for the operator.

## Never
- Never import a file you did not build from that client's own export.
- Never let the import create items or categories during a price change.
- Never change a price you had to guess; leave it unchanged and list it.
- Never put one client's menu or prices into another client's files.
