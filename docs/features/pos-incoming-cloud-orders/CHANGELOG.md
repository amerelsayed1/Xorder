# Changelog — pos-incoming-cloud-orders

- 2026-11-09 — S4 (POS-BE-033) built in the cloud worktree `feat/pos-be-033-incoming-feed`: feed + accept/reject/handled, additive migration, `reject_reason` on the public order status. Not committed, not deployed. `guest-paging` S5 renumbered to POS-BE-034.
- 2026-11-09 — review fixes: visit orders excluded, cursor validated, `reject_reason` not public (`rejected: true` instead), migration guards removed and feed indexes extended with `id`.
- 2026-12-30 — XORD-198: accept, reject and handled require a named staff member with `pos.operate` and an open shift on the till, and are audited. Reject records who cancelled. Contract note added to both `BACKEND_TO_POS.md` copies (still PROPOSED). Uncommitted, not deployed.
- 2026-12-31 — XORD-210: correcting a till-rejected order to completed on the dashboard also clears `rejected_at`, `reject_reason` and `reject_client_request_id`; the diner and the till feed then read it as completed, and the old reject request repeated is `409 ORDER_NOT_PENDING`.
