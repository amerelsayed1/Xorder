# Database — pos-replace-till-on-setup

No migration, on either side.

- Cloud: the claim reads `pos_shifts` (`pos_terminal_id`, `status = 'open'`, existing index `restaurant_id, pos_terminal_id, status`) and writes existing `pos_terminals` columns (`previous_token_hash`, `device_token_rotated_at` set to null on every claim). It runs inside the existing transaction, after the existing `lockForUpdate` on the terminal row. PostgreSQL behaviour of the lock was reviewed by reading; the tests run on SQLite.
- POS: no schema change; `PosTerminalSummary` is an in-memory model only.
