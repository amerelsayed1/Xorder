# API — pos-replace-till-on-setup

Verified against: monorepo `2ca772c0` + uncommitted change of 2026-12-28.

No new endpoint and no response-shape change. The wizard uses existing endpoints only:

| Call | Used for | Change |
|---|---|---|
| `GET /api/dashboard/pos/terminals` (owner JWT, `pos.provision`) | list the branch's tills | none; the POS now reads `shift_open`, `pending_count` and `last_seen_at`, which it already received |
| `POST /api/dashboard/pos/terminals/{id}/pairing-code` (owner JWT, `pos.provision`, `subscription.writable`) | first half of a replacement | none (an active till could already get a code) |
| `POST /api/pos/terminals/claim` (unauthenticated, pairing code) | second half of a replacement | **new refusal** `422 {"code":"TERMINAL_SHIFT_OPEN","message":…}` when an active till is claimed from a different fingerprint while it has an open shift; every claim now clears the spare (rotated) token |
| `POST /api/pos/terminals/register` | "Add a new till" | none |

Contract: POS-BE-023 amendment of 2026-12-28 in both `BACKEND_TO_POS.md` copies (`apps/xorder-cloud/docs/coordination/`, `apps/xorder-pos/docs/coordination/`). Messages: `lang/{en,ar}/xorder.php` `pos.TERMINAL_SHIFT_OPEN`; the till maps the code itself (`lib/app/labels.dart` `provisioningRefusal`).

Rollout: cloud first, then the POS build (TECHNICAL.md §5).
