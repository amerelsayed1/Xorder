# Operator steps (do not start before the client has answered questions 1 to 5)

1. The untouched export is `original-export.csv` in this folder (rollback). Do not edit it.
2. If answers change any price, send them to support so `import.csv` is rebuilt. Do not edit `import.csv` by hand.
3. In `cocoffe.xorder.io/admin`, open the menu and import `import.csv`. Stop at the summary and check:
   - items created = 0
   - categories created = 0
   - errors = none
   - items updated = 253 (the importer counts every row it matches; only 16 prices change)
   If any is different, stop and send the summary back to support. Do not import again.
4. Spot-check five items against `before-after.md`: CAPPUCINO 120, ICE LATTE 110, FLAT WHITE 100, MOCHA 130, ICE SALTED CARAMEL 130. Also confirm 1083 and 1084 still show 160 as the discounted price, and that a few item descriptions are still present.
5. Create the missing items and set the add-on and size prices by hand, from `addons-checklist.md`, once the client answers questions 2 to 4.
6. Place a test order on a till with a few changed items and compare it to the expected total. Void it afterwards.
7. Confirm the tills show the new prices. Whether a refresh is needed is UNVERIFIED, so report what you had to do.
8. Tell the client it is live and send them `before-after.md` section 1.

Rollback: import `original-export.csv`. Restore add-on values from the old-values table in `addons-checklist.md`.
