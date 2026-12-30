# Plan: a payment method can pay into several accounts

Status: **plan, not approved, nothing built** · 2026-12-30 · Specification: `FEATURE.md` in this folder · Verified against: monorepo `d623f585`.

Names of new tables, routes and keys below are **proposed**; none exists yet.

## 1. Design
- `tender_account_defaults` (cloud) and `pos_tender_account_defaults` (till) are **left exactly as they are**. They are in `main` and their unique key `(tender_type_id, branch_key)` stays. They keep meaning "the default".
- A new table holds the links. One flag on the existing table (`is_default`) was rejected: it needs dropping the live unique key and a partial unique index, which this repo avoids (see the comment in the existing migration).
- A link has no branch column (FEATURE BR-2). The account's own `branch_id` decides where it is offered.

### Cloud table `tender_account_links` (proposed)
| Column | Type | Notes |
|---|---|---|
| `id` | bigint PK | |
| `restaurant_id` | FK `restaurants`, cascade | tenant scope (`BelongsToRestaurant`) |
| `tender_type_id` | FK `tender_types`, cascade | |
| `financial_account_id` | FK `financial_accounts`, no on-delete action | an account is never deleted |
| timestamps | | |
| unique | `(tender_type_id, financial_account_id)` | no nullable column, so a plain unique key works on SQLite and PostgreSQL |
| index | `financial_account_id` | for the "is this account linked" guard |

Backfill in the same migration: `INSERT … SELECT DISTINCT restaurant_id, tender_type_id, financial_account_id FROM tender_account_defaults`, written with the query builder (no engine-specific SQL), guarded by `Schema::hasTable`. The source table has at most (methods × branches) rows per restaurant, so the cost is negligible. `down()` drops the new table only.

PostgreSQL review (by reading; cloud tests run on SQLite): `CREATE TABLE` takes no lock on existing tables beyond the brief FK reference locks on `tender_types`, `financial_accounts`, `restaurants`; the backfill reads `tender_account_defaults` once.

### Till table `pos_tender_account_links` (proposed, migration 72)
Same shape as the cloud table with the till's column names (`business_id` / `restaurant_id` as the neighbouring migration 60 uses them), `UNIQUE (tender_type_id, financial_account_id)`, the same backfill from `pos_tender_account_defaults`, `IF NOT EXISTS`, idempotent. Grants follow migration 60: till reads; cloud seeder writes; administrator authors. `sqlite_schema.dart` gets the matching table.

## 2. API (proposed, additive)
Inside the existing `feature:pos` group next to `tender-account-defaults` (`routes/api.php:825-833`):

| Route | Gate | Body / result |
|---|---|---|
| `GET api/dashboard/tender-account-links` | `settings.view` | `{ data: [{ tender_type_id, financial_account_id }] }` |
| `PUT api/dashboard/tender-account-links` | `can:finance.accounts`, `subscription.writable` | `{ tender_type_id, financial_account_ids: [] }` replaces that method's whole set; returns the saved set |

`PUT` validation (a new request class, modelled on `SetTenderAccountDefaultRequest`): every id exists inside the caller's restaurant; each account is active or already linked (an account switched off before this rule cannot newly be linked); each fits the method's kind (`FinancialAccount::fitsTender`); the set still contains every account that is a default of that method (else 422, reusing the `account_is_default` wording or a new message). Replace runs in one transaction; a duplicate from a concurrent save is caught as in `TenderAccountDefaultController`.

Changes to existing behaviour, all narrowing nothing that is valid today:
- `PUT tender-account-defaults`: when the chosen account is not linked, link it in the same transaction (BR-4). The response shape is unchanged.
- `FinancialAccountController::guardDeactivation`: also refuse when the account is linked (BR-6). Because every default is a link after the backfill, this refuses nothing that is allowed today **except** an account that is linked but not a default, which cannot exist before this feature.
- `PosConfigVersion`: add the new model to the list at line 65 so a link change reaches the till.

## 3. Bundle and contract
New item **POS-BE-041** (PROPOSED) written first in both copies of `BACKEND_TO_POS.md`:

```
"money": {
  …,
  "tender_account_links": [ { "tender_type_id": 501, "financial_account_id": 71 } ]
}
```
- Platform ids, like POS-BE-032. Additive; an older till ignores the key.
- **Absent key = an older platform:** the till leaves its links alone and treats each default as the method's only account. A present, empty list clears them.
- A link the till cannot place (a method or account it did not store) is skipped.
- `tender_account_defaults` is sent unchanged.

## 4. Stages
Order: contract text, cloud schema and API, dashboard, till rules and schema, till screens. Each stage ends with its tests run.

| # | Where | Change | Tests | Rollback |
|---|---|---|---|---|
| 1 | `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md`, `apps/xorder-pos/docs/coordination/BACKEND_TO_POS.md` | Add POS-BE-041 as PROPOSED | — | remove the section |
| 2 | Cloud `database/migrations`, `app/Models/TenderAccountLink.php`, `PosConfigVersion.php` | Table, backfill, model (tenant scope, audit label like `TenderAccountDefault`) | `FinancialAccountsTest`: backfill (AC-7) | drop the table |
| 3 | Cloud controller, request, `routes/api.php`, `FinancialAccountController`, `SetTenderAccountDefaultRequest`/controller, `lang/en`, `lang/ar` | Endpoints and guards of section 2 | `FinancialAccountsTest`: AC-1…AC-6, AC-8, AC-9, AC-12, two-restaurant isolation | revert the files |
| 4 | Cloud `PosBootstrapService.php` | `money.tender_account_links` | bundle test (AC-10); existing `PosBootstrap*` tests stay green | remove the key |
| 5 | `apps/web/.../settings/FinancialAccountsPanel.vue`, i18n | Per method: the linked accounts as a list with remove, an "add account" picker filtered by kind and branch, and the default select offering linked accounts only | `pnpm build`; a person looks (AC-13) | revert the file |
| 6 | POS `financial_account.dart` (`AccountRules`), `migrations.dart` (72), `sqlite_schema.dart`, grants, both account repositories | Link model, rules (`linkProblem`, default-must-be-linked), read and offline authoring, audited | `test/domain/financial_accounts_test`; PostgreSQL `test/data/financial_accounts_test`; grant tests | migration is additive; revert the code |
| 7 | POS `bootstrap_bundle.dart`, `bootstrap_seeder.dart` | Parse and seed links; absent-key rule | `financial_accounts_bundle_test` (AC-10) | revert |
| 8 | POS `management_accounts_pane.dart`, `AppStrings` | The same editor as the dashboard; read-only on a cloud till (AC-11) | `management_accounts_pane_test` | revert |
| 9 | Docs | `/project-documentation update` for this slug and `financial-accounts`; XORD-015 entry in `docs/qa/XORDER_QA_FINDINGS.md` | `bash scripts/harness/verify.sh` | — |

## 5. Verification commands
- Cloud: `cd apps/xorder-cloud/apps/api && php artisan test --filter FinancialAccounts`, then the full suite.
- Dashboard: `cd apps/xorder-cloud && pnpm build`.
- POS: `cd apps/xorder-pos && flutter analyze && flutter test`; PostgreSQL suites through `scripts/check.sh` (need `POS_PG_*`; reported as not run otherwise).

## 6. Compatibility and rollout
1. Cloud first. Old tills ignore the new key and keep using defaults.
2. POS release after. A new till against an old cloud sees no key and behaves as today.
3. Offline tills: migration 72 backfills from their own defaults on first start.
No response shape of an existing endpoint changes.

## 7. Approvals needed before building
1. The additive cloud migration (reaches production on a push to `main`; the push is the owner's, after `/release-check`).
2. The additive POS migration 72.
3. Contract item POS-BE-041.
4. The answers to the open questions in `FEATURE.md` section 13 (the plan assumes the recommended answers to 1, 2 and 4).

## 8. Not in this plan
The cashier's choice at payment, the account on a payment or refund, balances and transfers (XORD-015 stage 2).

## 9. UNVERIFIED
- Whether production already holds rows in `tender_account_defaults` (production is not accessed). The backfill is correct either way.
- The exact grant statements and column names of migration 60 were read only in part; stage 6 re-reads them before copying the pattern.
- Which copy of `BACKEND_TO_POS.md` is current.
