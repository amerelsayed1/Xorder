# Database — payment-method-multiple-accounts

## Cloud: `tender_account_links` (live)
Migration `2026_12_30_000100_create_tender_account_links_table.php`: a new table, filled from `tender_account_defaults`.

## Till: `pos_tender_account_links` (migration 72, not released)
PostgreSQL in `migrations.dart`; the cloud till's SQLite twin is `sqliteUpgrades[72]` in `sqlite_migrator.dart`.

| Column | Notes |
|---|---|
| `id` | key |
| `business_id` | `pos_businesses`, cascade |
| `tender_type_id` | the LOCAL payment method, cascade |
| `financial_account_id` | `pos_financial_accounts`, no delete action: accounts are retired, never deleted |
| `created_at` | |
| unique | `(tender_type_id, financial_account_id)` |
| index | `financial_account_id` |

- Filled from `pos_tender_account_defaults`: one link per method and account. No existing table or row changes.
- `lock_timeout` is 5 s and the whole upgrade rolls back if it is reached.

| Role | Rights on the table |
|---|---|
| Till, offline | SELECT |
| Till, cloud (seeder) | SELECT, INSERT, DELETE |
| Administrator | SELECT, INSERT, DELETE |

There is no UPDATE: a link is added or removed, never edited.

**Upgrade:** a till older than its database cannot sell (`SchemaAgreement.tillBehind`), so all tills of an offline branch are updated together, while closed. Going back means restoring the pre-upgrade backup.
