# Database — dashboard-pos-orders

Migration `2026_12_27_000100_add_waiter_attribution_to_orders_table` (written and run only on SQLite in tests; **not run on any real database**):

| Change | Detail |
|---|---|
| `orders.waiter_user_id` | unsigned bigint, nullable, **no FK** (like `pos_shift_id`). Who sent the first round of a `source = waiter` order. Set once in `WaiterCheckService::sendRound`, never changed. Null on till sales and on waiter orders before the release (no backfill, owner decision D7). |
| `orders.pos_waiter_shift_id` | unsigned bigint, nullable, no FK. That person's open `pos_waiter_shifts` row when the first round was sent; null when none was open (always for tables rung on the till). |
| `orders_restaurant_source_created_idx` | `(restaurant_id, source, created_at)` |
| `orders_restaurant_pos_shift_idx` | `(restaurant_id, pos_shift_id)` |
| `orders_restaurant_waiter_idx` | `(restaurant_id, waiter_user_id)` |
| `orders_restaurant_waiter_shift_idx` | `(restaurant_id, pos_waiter_shift_id)` |

**PostgreSQL (reviewed by reading, not tested):**
- Adding nullable columns without a default is a catalogue-only change.
- The four `CREATE INDEX` statements are not `CONCURRENTLY`. They hold a lock that blocks inserts and updates on `orders` while they build, so **deploy at a quiet hour**, like `2026_12_15_000400`.
- Without FKs there is no validation scan. A deleted user leaves a dangling id, which shows as "waiter unknown".
- `down()` drops the indexes, then the columns.
