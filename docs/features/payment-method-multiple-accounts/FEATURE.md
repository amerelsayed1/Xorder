# A payment method can pay into several accounts — payment-method-multiple-accounts

Status: **cloud half live since 2026-12-31 (`6012227c`); till half built 2026-12-31 on `feat/till-payment-method-accounts`, not released** · Specified 2026-12-30 · Source: the owner, 2026-12-30, with a screenshot of Settings › Payment methods › Accounts: "every payment method can have multiple account for example Bank can have CIB, Elahly etc" · Verified against: monorepo `d623f585` (branch `feat/floor-sections-timers`, working tree has unrelated uncommitted changes) · Extends XORD-015 (`docs/features/financial-accounts/`) and keeps the kind rule of `docs/features/finance-account-kind-per-method/`.

## 1. Summary
Today a payment method points to **one** account (per branch). A business that banks with CIB and Elahly cannot say that Card pays into either. This feature lets a payment method be linked to **several** accounts of its own kind, with one of them as the default. It is configuration only: no payment records an account yet.

## 2. Why
A business often has more than one account of the same kind: two bank terminals, two wallets (Vodafone Cash and InstaPay), a drawer per counter. Helps **cafés and restaurants** (two card terminals from two banks), **food trucks** (cash plus more than one wallet), **cloud kitchens** (payouts to more than one bank or wallet). A venue with one account per method sees no change.

## 3. Goal and success
- An authorized person links one or more accounts to each payment method and marks one as the default, on the cloud dashboard and on an offline till; a cloud-connected till shows the same, read-only.
- Everything already saved keeps working: a method with one default today has that account linked and still the default after the upgrade.
- Success is shown by the acceptance criteria in section 8.

## 4. Users, roles and permissions
No new permission. Reading rides on `settings.view`; every write needs `finance.accounts` (cloud `routes/api.php:825-833`; till `PosCapability.financeAccounts`). A cashier gains nothing.

## 5. Today (verified in source)
| Fact | Where |
|---|---|
| One account per (payment method, branch); `branch_id` null is the business-wide fallback. Unique key `(tender_type_id, branch_key)`. | `apps/xorder-cloud/apps/api/database/migrations/2026_10_26_000200_create_tender_account_defaults_table.php`; till `pos_tender_account_defaults`, `apps/xorder-pos/packages/shared_module/lib/data/postgres/migrations.dart:4708` |
| Both tables are in `main` (commit `f33ec233`), so they are treated as live in production and on installed tills. | `git log main -- <migration>` |
| One endpoint sets or clears a single (method, branch) pair. | `TenderAccountDefaultController.php`, `SetTenderAccountDefaultRequest.php` |
| A default must be active, in the caller's restaurant, shared or of that branch, and of the method's kind (cash→cash, card and external→bank, wallet→wallet, other→any). | `SetTenderAccountDefaultRequest.php:52-84`; `FinancialAccount::KINDS_FOR_TENDER` (`app/Models/FinancialAccount.php:38`); till `AccountRules.defaultProblem` (`financial_account.dart:191`) |
| An account that is a default cannot be switched off or retied to another branch. | `FinancialAccountController.php:80-112`; till `postgres_financial_accounts_admin_repository.dart:139-156` |
| The bundle carries `money.financial_accounts` and `money.tender_account_defaults`; contract POS-BE-032 is still **PROPOSED**. | `PosBootstrapService.php:146-162`; `apps/xorder-cloud/docs/coordination/BACKEND_TO_POS.md:224,2831` |
| The dashboard shows one select per method (and one per branch when there are several). | `apps/web/src/pages/dashboard/settings/FinancialAccountsPanel.vue:270-312` |
| **No payment reads an account.** Stage 2 of XORD-015 (account on each payment, cashier choice, transfers, balances) is not built and not approved. | grep of `features/payment`, `app/Services`, `Controllers/Pos`: no match; `docs/qa/XORDER_QA_FINDINGS.md:1791` |
| The two copies of `BACKEND_TO_POS.md` differ (`diff -q`); the last id in both is POS-BE-040. | cloud and POS `docs/coordination/` |

> Section 5 describes the system **before** this feature. As built: `TECHNICAL.md` section 10, `API.md`, `DATABASE.md`.

## 6. Scope
**In**
- Link several accounts to one payment method; unlink one.
- One default per method (per branch when the business has several branches), chosen among the linked accounts.
- Cloud API, cloud dashboard, offline till (authoring), cloud-connected till (read-only), bootstrap bundle (additive).
- Arabic and English wording.

**Out**
- The cashier choosing an account at payment time, and recording the account on a payment or refund (stage 2 of XORD-015; needs its own approval because it changes payment capture and sync).
- Balances, movements, transfers.
- Any change to account kinds, payment-method kinds, or the kind rule.
- Any change to totals, tax, cash-up, or the existing `tender_account_defaults` table and bundle keys.

## 7. Behavior and business rules
- **BR-1** A payment method may be linked to zero, one or many accounts. A link is a (method, account) pair, unique.
- **BR-2** A link has no branch of its own. An account is already shared or tied to one branch, so the accounts a method has at branch B are its linked accounts that are shared or tied to B.
- **BR-3** A linked account must be in the same restaurant, active when it is linked, and of a kind the method pays into (the existing table, unchanged).
- **BR-4** The default of a method (business-wide or for a branch) must be one of its linked accounts. Choosing a default that is not linked links it in the same save.
- **BR-5** A link cannot be removed while that account is a default of that method; choose another default first.
- **BR-6** An account cannot be switched off while it is linked to any method (today: while it is a default). Unlink it first.
- **BR-7** Upgrade: every default that exists becomes a link, so nothing that is configured today changes.
- **BR-8** A method with no linked account behaves exactly as today ("no account").
- **BR-9** Cloud and on-premise behave the same: the same pairs are offered and the same pairs are refused. On a cloud-connected till links are authored on the platform and shown read-only; on an offline till they are authored on the till and never sent to the cloud.
- **BR-10** Tenant isolation on every read and write; another restaurant's method or account id is refused.
- **BR-11** Nothing that already happened changes: no payment, report or cash-up reads a link.

## 8. Acceptance criteria
| ID | Given / When / Then | Proof |
|---|---|---|
| AC-1 | Given bank accounts CIB and Elahly, when the owner links both to Card, then both are listed under Card, on the dashboard and on an offline till. | Cloud feature test; POS repository + widget test |
| AC-2 | Given Card linked to CIB and Elahly, when the owner makes Elahly the default, then Elahly is the default and CIB stays linked. | Cloud + POS tests |
| AC-3 | When a cash account is linked to Card, then it is refused with the kind message and nothing is stored. | Cloud + POS tests |
| AC-4 | When a switched-off account, or an account of another restaurant, is linked, then it is refused and nothing is stored. | Cloud tenant-isolation test; POS test |
| AC-5 | Given Elahly is Card's default, when Elahly is unlinked from Card, then it is refused with a clear message. | Cloud + POS tests |
| AC-6 | Given CIB is linked to Card, when CIB is switched off, then it is refused until it is unlinked. | Cloud + POS tests |
| AC-7 | Given a default saved before this feature, when the migration has run, then that account is linked to that method and is still the default. | Cloud migration test (SQLite); POS PostgreSQL test |
| AC-8 | Given a default is set to an account that is not linked, then the account is linked and made the default in one save. | Cloud + POS tests |
| AC-9 | Given a branch-tied account linked to Card, when branch B2's defaults are chosen, then B1's account is not offered and is refused if sent. | Cloud + POS tests |
| AC-10 | Given a bundle from an older platform with no links key, when the till seeds, then it keeps working and treats each default as the method's only account. Given a newer bundle on an older till, the unknown key is ignored. | POS bundle test; cloud bundle test |
| AC-11 | Given a till that may not author accounts, then the pane lists each method's accounts and default with no add or remove control. (A cloud till has no accounts screen, owner decision CB-07; it only stores the links.) | POS widget test |
| AC-12 | Given a user without `finance.accounts`, when they try to link or unlink, then 403 and nothing changes. | Cloud feature test |
| AC-13 | Given Arabic UI, then the new labels are Arabic and the layout is right-to-left. | Widget test; **a person must look** |

## 9. Edge cases and failure modes
- **Two admins at once** linking the same pair: the second finds the pair already there and succeeds without a duplicate.
- **A link saved before the kind rule would refuse it:** none can exist (links are new), but a migrated default that mismatches its kind (kept by `finance-account-kind-per-method` BR-4) becomes a link marked "not matching" and can only be replaced or removed.
- **Branch deleted:** unchanged; a branch with its own account cannot be deleted (`BranchController.php:141`).
- **Payment method deleted:** its links go with it (cascade), as its defaults do today.
- **Offline till, no network:** authoring is local; nothing waits on the cloud.
- **Food truck / cloud kitchen:** no branch, table or address is assumed; one shared account per method stays enough.

## 10. Impact
- **Cloud API:** one new table, model, controller and request; guards in `FinancialAccountController` and `SetTenderAccountDefaultRequest`; `PosConfigVersion`; `PosBootstrapService`; messages in `lang/en` and `lang/ar`.
- **Dashboard:** `FinancialAccountsPanel.vue` and its i18n keys.
- **POS:** one new migration (next free number is 72), SQLite schema snapshot, grants, `AccountRules`, both account repositories, `management_accounts_pane.dart`, bundle parser and seeder, `AppStrings`.
- **Contract:** one additive key in `money`, written first as a new item (next free id POS-BE-041) in both copies of `BACKEND_TO_POS.md`. POS-BE-032 keys are untouched.
- **Deploy order:** cloud first, then the POS release. A push to `xorder-cloud` `main` migrates production; that is the owner's, after `/release-check`.

## 11. Dependencies, known gaps, risks
- Depends on `financial-accounts` stage 1 and `finance-account-kind-per-method` (both in `main`).
- **Risk: the feature has no visible effect at the till until stage 2.** It prepares the choice; it does not make it.
- Cloud tests run on SQLite: the new unique key and the backfill are reviewed for PostgreSQL by reading, not by a run.
- The two copies of `BACKEND_TO_POS.md` already differ; the new item is added to both without reconciling the rest.
- `apps/xorder-pos/apps/xorder_pos_offline/test/features/management_accounts_pane_test.dart` has uncommitted changes from other work; edits there will be mixed with them.

## 12. How it will be tested
- Cloud (SQLite): new cases in `tests/Feature/Pos/FinancialAccountsTest.php` for AC-1…AC-9 and AC-12, a bundle case for AC-10.
- POS: `test/domain/financial_accounts_test`, `financial_accounts_bundle_test`, `management_accounts_pane_test`; PostgreSQL `test/data/financial_accounts_test` (needs `POS_PG_HOST`; not run unless the report says so).
- Dashboard: `pnpm build` only (no JS test framework); a person checks the screen.

## 13. Decisions and open questions
**Decided (owner, 2026-12-30):** a payment method can have several accounts; write the specification first, build nothing yet.

**Open (Claude's recommendation first)**
1. One default per method stays (recommended), or no default at all once several are linked?
2. Links have no branch of their own; the account's branch decides where it is offered (recommended), or a separate list per branch?
3. Should stage 2 (cashier picks the account at payment; the account is recorded on each payment and refund) follow directly? It is where this feature becomes useful at the till, and it needs approval as a payment change.
4. Is there a limit on accounts per method? None (recommended).

**Next:** approve, then `/implement payment-method-multiple-accounts`. Approvals it needs: the additive cloud migration, the additive POS migration, the new contract item.
