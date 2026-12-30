# Changelog
- 2026-12-29: built on `e8df7abc` plus uncommitted work. An independent review found eight points; seven are fixed, the eighth is filed as XORD-184.
- 2026-12-29: XORD-184 fixed on the server. Its review found one mistake (a visit past the time limit could not be closed), fixed, and one older lock problem, filed as XORD-189.
- 2026-12-30: the refused payment, save, void and move messages no longer say "another till": an order a till moved only on its own screen caused it with one device (`docs/harness/investigations/till-changed-elsewhere-after-own-table-move.md`). Text only.
- 2026-12-30: XORD-197 fixed (uncommitted), cloud till only. An order saved on its table with nothing sent could be moved but then not saved, sent or paid at the new table ("the table does not match this bill"): the till kept the old table's visit for it. `PlatformParkedStore.remove` now forgets it. Root cause: `docs/harness/investigations/till-send-refused-after-moving-unsent-saved-order.md`.
