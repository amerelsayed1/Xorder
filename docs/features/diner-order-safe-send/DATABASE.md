# Database
`2026_12_29_000100_add_client_key_to_order_rounds_table.php`: `order_rounds.client_key` (uuid, null), `client_payload_hash` (char 64, null), unique (`restaurant_id`, `client_key`).

- Additive, no backfill, nothing removed. On the round because each basket at a table is one round of a running bill.
- PostgreSQL, by reading only (tests run on SQLite): the two columns are instant; building the unique index blocks writes to `order_rounds` while it runs, and reads the whole table. Deploy at a quiet time if the table is large.
- `down()` removes the index and both columns.
