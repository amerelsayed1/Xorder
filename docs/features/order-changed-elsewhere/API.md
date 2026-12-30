# API
`PATCH /api/dashboard/orders/{order}/status`
- New, optional: `expected_status`, the status the screen showed. Left out, it is read as `NEW`, so a page opened before this change cannot reverse a finished order.
- New answer: **409** `{ message, code: "ORDER_CHANGED", data: <the order now> }`.
- Already decided the same way: 200, nothing changed.

`POST /api/dashboard/orders/{order}/accept` and `/reject`: still 422 when a colleague decided first, now with the same `code`, `data` and a message naming them.

Only the dashboard calls these. The server and dashboard ship together.
