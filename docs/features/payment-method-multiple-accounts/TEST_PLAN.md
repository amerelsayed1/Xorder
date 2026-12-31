# Test plan: a payment method can pay into several accounts (till half)

The cloud half is covered by the API suite (`FinancialAccountsTest`).

| Criterion | Test |
|---|---|
| AC-1 to AC-6, AC-8, AC-9, tenant boundary, permissions, audit | `apps/xorder-pos/apps/xorder_pos_cloud/test/data/financial_accounts_test.dart`, group "a payment method can pay into several accounts" (PostgreSQL and SQLite) |
| Two administrators at once; a save built on an old list; linking while switching off | same file |
| AC-7 upgrade from 71 with defaults saved | same file, group "migration 72" (both engines) |
| Bundle key present, empty, absent, nonsense | same file and `financial_accounts_bundle_test.dart` |
| Kind and active rules | `apps/xorder-pos/packages/shared_module/test/domain/financial_accounts_test.dart` |
| Database rights of the till, seeder and administrator | `apps/xorder-pos/packages/shared_module/test/data/{till_grants,till_grants_enforced,admin_grants_enforced,grants_cover_usage}_test.dart` |
| AC-13, the screen, and its read-only state (AC-11 as built, `TECHNICAL.md` 11.5) | `apps/xorder-pos/apps/xorder_pos_offline/test/features/management_accounts_pane_test.dart` |
| Audit label in both languages | `apps/xorder-pos/apps/xorder_pos_offline/test/features/capability_labels_test.dart` |

## No automated test
- AC-10, a newer bundle on an older till: needs an older build.
- BR-9 and BR-11 (nothing is sent to the cloud, nothing at payment reads the links): no code does either; checked by reading.
- The two-administrator tests overlap the calls but cannot force an exact order.
- The real app on Windows with a real branch database: for a person.
