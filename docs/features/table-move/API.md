# API
`POST /api/pos/tables/{table}/move`: contract POS-BE-040 in `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md`. Server first, then tills.

`POST /api/dashboard/tables/{table}/visit/finish` (XORD-184): body `{ status, visit_id, check_version }`. Missing, null or different values: **409** `{ message, code: "TABLE_CHANGED" }`, nothing changed. No open visit: 409 without a code, as before.
`GET /api/dashboard/tables`: `occupancy` also carries `visit_id` and `check_version` (null when no visit is open).
