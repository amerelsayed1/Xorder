# Database: dine-in-order-review-flag

## Cloud (PostgreSQL in production, SQLite in tests)

Migration `apps/xorder-cloud/apps/api/database/migrations/2026_12_28_000100_add_review_flag_to_order_rounds_table.php`, written, **not run on any real database**.

| Column on `order_rounds` | Type | Meaning |
|---|---|---|
| `review_reasons` | json, nullable | Reason codes, strongest first. Null or empty means nothing to check. Set once, when the diner's round is recorded. |
| `checked_at` | timestamp, nullable | When a staff member cleared it. Null means it is still waiting. |
| `checked_by_user_id` | FK `users`, nullable, `nullOnDelete` | Who cleared it. |
| `checked_by_terminal_id` | FK `pos_terminals`, nullable, `nullOnDelete` | The till it was cleared from. Null from a waiter handheld. |

- **Additive.** Four nullable columns, no default and no backfill, so existing rows read as "nothing to check". On PostgreSQL, adding nullable columns without a default is a metadata-only change, and the two foreign keys take a short lock on `order_rounds`, `users` and `pos_terminals` while being validated. That was reviewed by reading only, because the suite runs on SQLite.
- **Rollback.** `down()` drops both foreign keys with `dropConstrainedForeignId`, then the two plain columns. It is not run anywhere.
- **No index.** Reads go through the open order's rounds, which are already loaded per table. A dashboard query over flagged rounds would need one (not built).
- **Concurrency.** A clear locks the round row (`lockForUpdate`) inside a transaction and is idempotent.

## POS

No schema change. The flag lives only in memory, on `Ticket.roundsToCheck`, read from the platform's check. The cloud till keeps no copy in its SQLite file, and the offline till has no such rounds.
