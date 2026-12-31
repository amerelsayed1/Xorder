# Changelog: a payment method can pay into several accounts

## 2026-12-31 — till half built (not released)
- Migration 72 and its SQLite twin: `pos_tender_account_links`, filled from the saved defaults.
- Offline till, Finance › Accounts: add and remove a method's accounts, and choose its default among them. A save built on an old list is refused.
- Cloud till: stores `money.tender_account_links` from the bundle.
- POS-BE-041 marked READY; the cloud half has been live since the same day (`6012227c`).
- Before this, till code on `main` did not compile: half of this feature had been released in #27.

## 2026-12-30 — specification and plan written (nothing built)
- `FEATURE.md` and `TECHNICAL.md` written from the owner's request and the source at `d623f585`.
- No application code, migration, contract file or test was changed.
- Not written yet: `API.md`, `DATABASE.md`, `TEST_PLAN.md`, `TEST_REPORT.md` (they follow the build).
