# Database — guest-paging-per-terminal
Stage 1 (2026-12-15), written and tested on SQLite only; not applied to production. PostgreSQL behaviour reviewed by reading.

| Migration | Change | Notes |
|---|---|---|
| `2026_12_15_000300_add_pager_token_to_pos_terminals_table` | `pos_terminals.pager_token` varchar(40) nullable, unique; every existing row backfilled with `Str::random(40)` in chunks of 200 | Additive. New tills get a token in `PosTerminal::booted()` (`creating`). Down drops the unique index and column. |
| `2026_12_15_000400_add_terminal_received_index_to_orders_table` | index `orders_pos_terminal_received_idx` on `orders (pos_terminal_id, received_at)` | `foreignId()->constrained()` gives no index on PostgreSQL. **The build takes a write lock on `orders` while it runs** (no `CONCURRENTLY` inside a Laravel migration transaction): deploy at a quiet hour. |

Stage 2 (not built): nullable `orders.day_order_number`, `orders.shift_order_number`.
