# Test report: a payment method can pay into several accounts (till half)

Run 2026-12-31 on macOS with local PostgreSQL 16, branch `feat/till-payment-method-accounts` (base `fdf2a9bc`), before commit. Throwaway test databases only, dropped afterwards. The steps of `scripts/check.sh` were run in separate lanes, not through the script in one go.

| Lane | Result |
|---|---|
| `flutter analyze` (whole workspace) | exit 0, no errors or warnings |
| Shared, no database | `+3501 ~9` passed |
| Offline app, no database | `+883` passed |
| Cloud app, no database | `+352` passed |
| Waiter app / waiter link | `+74` / `+37` passed |
| Shared, PostgreSQL | `+1209 ~1 -1`; the failure is explained below, and its file passed after the fix |
| Offline app, PostgreSQL | `+6` passed |
| Cloud app, PostgreSQL | `+238` passed |
| Shared, SQLite (27 suites) | `+422 ~16` passed |
| Cloud app, SQLite | `+495 ~8` passed |

## Commands
From `apps/xorder-pos`, with `POS_PG_HOST=127.0.0.1 POS_PG_PORT=5432 POS_PG_USER=$USER POS_PG_PASSWORD=postgres`; `flutter test` lines run inside each module:

- `flutter analyze --no-pub --no-fatal-infos`
- no database: `flutter test --no-pub --exclude-tags integration`
- PostgreSQL: `flutter test --no-pub --tags integration --concurrency=1`
- SQLite: `POS_TEST_ENGINE=sqlite flutter test --no-pub --concurrency=1`, with the 27 files listed in `scripts/check.sh` for the shared module and `test/data` for the cloud app

## Failures on the way
1. `capability_labels_test`: the new audit action was missing from its list. Fixed; the whole lane was rerun.
2. Shared PostgreSQL did not start, and two tests timed out at 30 s (`home_sales_test`, `postgres_directory_test`), in the first run, where lanes built the same package at once on a loaded machine. All three lanes were rerun whole without that overlap; none of the three problems came back.
3. `postgres_wiring_test`, "a wrong port is reported as nothing listening": already failing on `main`. The message had been reworded ("No answer on port") and the test had not. Test corrected.

## Not run
- The app itself, on Windows or macOS. The Accounts screen was rendered by a widget test in English and Arabic and looked at.
- The Windows installer build of this branch.
