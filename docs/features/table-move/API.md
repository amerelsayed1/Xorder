# API
`POST /api/pos/tables/{table}/move`: contract POS-BE-040 in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md`. Server first, then tills.

`POST /api/dashboard/tables/{table}/visit/finish` (XORD-184): body `{ status, visit_id, check_version }`. Missing, null or different values: **409** `{ message, code: "TABLE_CHANGED" }`, nothing changed. No open visit: 409 without a code, as before.
`GET /api/dashboard/tables`: `occupancy` also carries `visit_id` and `check_version` (null when no visit is open).

## Repeat of a move naming another table (2026-12-31, XORD-202)

The same `client_op_id` with a `to_table_id` the party is not at answers `422 VALIDATION_FAILED` (`errors.client_op_id`), not `duplicate`. Source: `app/Services/PosTableCheckService.php` (`move`).
