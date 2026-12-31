# Plan: a payment method can pay into several accounts

Status: **cloud half (stages 1–5) built and deployed 2026-12-31 (`6012227c`); till half (stages 6–8) built 2026-12-31 on `feat/till-payment-method-accounts`, not released. As built: sections 10 and 11** · Specification: `FEATURE.md` in this folder · Sections 1–9 verified against `d623f585`; section 10 against `fdf2a9bc`.

Sections 1–9 are the plan of 2026-12-30, kept as written.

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

## 10. Till plan (approved by the owner 2026-12-31)
Replaces stages 6–8 of section 4. Where it differs from sections 1–9, this section wins.

### 10.1 State of the source at `fdf2a9bc`, before the build
- **On the till already:** `TenderAccountLink`, `AccountRules.linkProblem` / `linkedAccountIds`, two `AccountProblem` values, the audit constants, and the interface methods `links()` and `setLinks()`.
- **Missing:** both repository implementations, three `AppStrings` getters, the table, grants, bundle parsing and seeding, a provider, the screen, every test. `flutter analyze` reports seven errors, all from this (one is the test fake `_Ledger`).
- **Cloud:** table, routes, guards, dashboard and `money.tender_account_links` are in the deployed commit. POS-BE-041 is still marked PROPOSED in both ledgers.

### 10.2 Corrections to the earlier plan
1. **A cloud till has no accounts screen** (owner decision CB-07, 27 Sep 2026: `cloud_back_office_screen.dart` is a signpost). `ManagementAccountsPane` is in the offline app only. So AC-11 is proved on the pane's read-only state (no administrator credential); the cloud till only stores the links. No screen is added.
2. **SQLite:** `sqlite_schema.dart` is a generated baseline at migration 64 and is not edited. The change is a `sqliteUpgrades[72]` entry.
3. **Absent bundle key:** section 3 says both "leave the links alone" and "each default is the only account". The contract text wins: when defaults are sent without links, the links are rebuilt from the defaults.
4. **PostgreSQL can be tested here:** a local PostgreSQL 16 answers on 5432. The suites use throwaway databases that `scripts/check.sh` drops afterwards.

### 10.3 Database change: migration 72, `pos_tender_account_links`
```sql
CREATE TABLE IF NOT EXISTS pos_tender_account_links (
  id                   bigserial   PRIMARY KEY,
  business_id          bigint      NOT NULL REFERENCES pos_businesses(id) ON DELETE CASCADE,
  tender_type_id       bigint      NOT NULL REFERENCES pos_tender_types(id) ON DELETE CASCADE,
  financial_account_id bigint      NOT NULL REFERENCES pos_financial_accounts(id),
  created_at           timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT pos_tender_account_links_unique UNIQUE (tender_type_id, financial_account_id)
);
CREATE INDEX IF NOT EXISTS pos_tender_account_links_account_idx
  ON pos_tender_account_links (financial_account_id);
INSERT INTO pos_tender_account_links (business_id, tender_type_id, financial_account_id)
SELECT DISTINCT business_id, tender_type_id, financial_account_id
  FROM pos_tender_account_defaults
ON CONFLICT (tender_type_id, financial_account_id) DO NOTHING;
```
- `sqliteUpgrades[72]` does the same in SQLite types.
- Additive: no existing table, column or row is changed. Orders, payments and shifts are not touched.
- **Locks:** the foreign keys briefly block writes to `pos_businesses`, `pos_tender_types` and `pos_financial_accounts`. The migrator's `lock_timeout` is 5 s and it rolls back whole. The backfill reads at most methods × branches rows.
- **Grants** (`local_bootstrap.dart`, same pattern as the defaults table): till SELECT; cloud seeder INSERT, UPDATE, DELETE and the sequence; offline REVOKE of those writes; administrator SELECT, INSERT, UPDATE, DELETE and the sequence.
- **Rollback:** before release, revert the code. After a branch has taken migration 72, going back to an older till build is **not** possible by reinstalling: `SchemaAgreement.tillBehind` (`schema_check.dart`, `schema_gate.dart`) stops a till older than its database. Fix forward, or restore that branch's pre-upgrade backup. This is true of every migration.

### 10.4 Behavior
- `links()`: this business's rows, ordered by method then id.
- `setLinks()`, one transaction: capability and credential check → lock the method row → refuse an unknown method or account → refuse if a default of the method would be dropped (`accountLinkIsDefault`) → apply `linkProblem` to newly added accounts only → write the difference → one audit row if anything changed. Duplicate ids count once.
- `setDefault()`: takes the same method lock, and links the account in the same transaction when it is not linked (BR-4). The lock stops a second administrator unlinking an account while it is becoming the default.
- `saveAccount()`: switching off is also refused while linked (`accountIsLinked`, BR-6). The default check runs first, as on the cloud.
- Seeder: runs after the defaults, inside the same transaction. Key present → replace all links, skipping pairs it cannot place. Key absent and defaults present → rebuild from the defaults. Both absent → no change.
- Screen: under each method, the linked accounts with a remove control, then the accounts that can be added. The default is chosen among linked accounts only, as on the dashboard. A default cannot be removed. English and Arabic.
- **Visible change for owners:** a new account must be linked to a method before it can be picked as that method's default.

### 10.5 Stages
| # | Change | Proof | Rollback |
|---|---|---|---|
| A | Migration 72, `sqliteUpgrades[72]`, grants | `sqlite_schema_test`; `till_grants_test`, `till_grants_enforced_test`, `admin_grants_enforced_test`, `grants_cover_usage_test`; a new upgrade test 71→72 with existing defaults, on both engines (AC-7) | revert; table may stay |
| B | Both repositories, `AppStrings` (en, ar), provider. **The till compiles from here** | `shared_module/test/domain/financial_accounts_test`; cloud app `test/data/financial_accounts_test` on PostgreSQL: AC-1…AC-6, AC-8, AC-9, no capability, another business's ids | revert |
| C | Bundle parser and seeder | `financial_accounts_bundle_test`; seeder cases on PostgreSQL and SQLite (AC-10) | revert |
| D | Offline accounts screen | `management_accounts_pane_test`: link, unlink, default, refusals, read-only, Arabic (AC-1, 2, 5, 11, 13) | revert |
| E | Docs: this folder, `financial-accounts`, inventory row, the payment-method part of XORD-208; POS-BE-041 → READY in both ledgers | `bash scripts/harness/verify.sh` | revert |

Then: `scripts/check.sh` in full, a separate review pass, and, after the owner pushes, the Windows installer test build on the branch.

### 10.6 Rollout
**Offline branches: update every till in the branch together, while closed.** Once one till upgrades the shared database, a till on the older build shows "Update this till" and cannot sell until it is updated.

Cloud is already live, so the order is right. An older till ignores the new key. **A cloud till that updates while its `config_version` is unchanged skips the bundle**, so it holds only the backfilled defaults until the next dashboard change. Nothing on a cloud till reads links today, so this has no effect now; XORD-015 stage 2 must handle it.

### 10.7 Approvals needed
1. Migration 72 and its SQLite twin.
2. POS-BE-041 marked READY in both ledgers.
3. Running the PostgreSQL suites against the local server (throwaway databases, dropped afterwards).

### 10.8 Not in this plan
The cashier choosing an account, any account on a payment or refund, balances, transfers, and an accounts screen on the cloud till.

## 11. As built: what differs from section 10
1. **`setLinks` also takes `expected`**, the set the person was looking at, and refuses (`EditedElsewhere`) when the stored one has changed. Found in review: the screen sends a whole set, so a till with an old list would have silently undone another till's change. The screen reloads after every answer. The cloud dashboard has no such check (last save wins).
2. A failed read of the links shows the error, never "No account yet".
3. The offline REVOKE also takes the links sequence.
4. No role gets UPDATE on the links table (10.3 planned it): a link is added or removed, never edited.
5. **AC-11 is met differently from what was approved.** It was written for a cloud till, which has no accounts screen (CB-07). 10.2 then moved it to "no administrator credential", but there the screen still shows its controls and refuses the save with a message, as it already did for accounts and defaults (`wiring.dart` passes `adminAvailable: false`). The read-only list appears, and is tested, only when there is no authoring repository at all.

### Known, left as is
- XORD-215: changing the type of an account that is already linked is allowed; the link is then marked "Does not match this method". Defaults behaved this way before.
- XORD-214: an exception while saving re-enables the buttons without a message, like the existing default choice.
- `tender_account_defaults`' sequence keeps USAGE on a till that was once cloud (harmless; not part of this change).
