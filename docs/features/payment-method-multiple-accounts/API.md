# API — payment-method-multiple-accounts
2026-12-31. Routes in `apps/xorder-cloud/apps/api/routes/api.php:831,838`; additive only. Read from the source at `fdf2a9bc`.

| Endpoint | Gate | Behavior |
|---|---|---|
| `GET /api/dashboard/tender-account-links` | `settings.view` | `{ data: [{ tender_type_id, financial_account_id }] }` |
| `PUT /api/dashboard/tender-account-links` | `finance.accounts` | Body `{ tender_type_id, financial_account_ids: [] }` (at most 50) replaces that method's whole set; returns the saved set and `message`. 422 when a default would be dropped, or a newly added account is switched off, of the wrong kind, or not this restaurant's. |
| `PUT /api/dashboard/tender-account-defaults` | `finance.accounts` | Shape unchanged. Also links the chosen account. |
| `PUT /api/dashboard/financial-accounts/{id}` | `finance.accounts` | Shape unchanged. Also refuses switching off an account that is still linked. |
| `GET /api/pos/bootstrap` | device token | New key `money.tender_account_links` (POS-BE-041, READY). |

## How the till reads the key
| Bundle | Till |
|---|---|
| Links present | Replaces its links; skips a pair it cannot place |
| Links absent, defaults present (older platform) | Each default becomes its method's only account |
| Both absent | No change |

An offline till calls none of these. It writes its own links and never sends them.
