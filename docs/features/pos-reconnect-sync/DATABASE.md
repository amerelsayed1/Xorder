# Database: pos-reconnect-sync

No migration, table or column. The till reads two existing columns of `pos_outbox` and `pos_sync_outbox` in a new way:

- `attempts` and `last_attempt_at`: a timed pass leaves out rows with `attempts > 0` and a `last_attempt_at` within the last 29 minutes.
- `last_attempt_at` is left empty when something other than the platform answered while the platform was away. `attempts` still goes up.

Same SQL on PostgreSQL and on the cloud till's SQLite.
