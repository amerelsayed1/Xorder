# Database — pos-supervisor-approvals
| Where | What |
|---|---|
| `pos_cash_movements.authorized_by_user_id` | New, nullable, foreign key to `users`, set to null when the user is deleted. Migration `2026_12_28_000500` |
| `orders.pos_meta.approvals` | JSON list: `act`, `client_line_id`, `user_id`, `name`. No migration |
| `pos_refunds.authorized_by_user_id` | Existed; unchanged |

The migration ran on the local PostgreSQL 16 database on 2026-12-28 (6.53 ms) and the foreign key was confirmed there. It has **not** run in production. It takes a short lock on `pos_cash_movements` and `users`; lock time on production-size tables is not measured. No till migration.
