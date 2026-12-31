# CO Coffee: plan (from the beginning) and status

Client: CO Coffee (`cocoffe.xorder.io`), café. Lane B (configuration change), P3. Request: make menu prices match the client's receipt (60 lines, total 6,855.00).

## Plan as originally set (and what happened)
| # | Step | Planned | Status |
|---|---|---|---|
| 1 | Intake: transcribe receipt, reconcile to 6,855.00 | yes | done |
| 2 | Export menu (`original-export.csv`, rollback copy) | yes | done |
| 3 | Match receipt to menu, write `before-after.md` | yes | done |
| 4 | Ask client 5 questions (`client-message.md`) | yes | NOT sent (owner said not now) |
| 5 | Apply prices | by import (`import.csv`) | CHANGED by owner: item by item in the dashboard; import never run. 16 prices done and read back |
| 6 | Sizes (Medium default, Large full price) | added later | done on 4 drinks, 3 already had them |
| 7 | Flavour add-ons (+25 / +20) | added later | done on 5 drinks |
| 8 | Create missing items | added later | done (5 items, ids 1167-1171) after the plan limit was raised (XORD-061) |
| 9 | Descriptions on new items | added later | done |
| 10 | Test order on a till, check tills show new prices | yes | NOT done |
| 11 | Tell client it is live, send `before-after.md` section 1 | yes | NOT done |

## Still to do
- Identify the unreadable Arabic item priced 150.
- Decide Frappe Vanilla and Hazelnut flavours.
- Check descriptions in the other 14 categories.
- Till test order and till refresh check.
- Client confirmation and message.
- Product follow-ups from `ux-notes.md` (needs `/develop-feature`, owner approval first).

## Related files (same folder)
`case.md`, `ux-notes.md`, `before-after.md`, `addons-checklist.md`, `client-message.md`, `operator-notes.md`, `original-export.csv`, `import.csv` (never imported).
QA log: `docs/qa/XORDER_QA_FINDINGS.md` (XORD-061).
