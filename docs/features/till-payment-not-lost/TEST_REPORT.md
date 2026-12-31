# Test report, 2026-12-29
| Command | Result |
|---|---|
| `flutter test test/features/payment_*_test.dart` (shared till) | 47 passed |
| `flutter test test/data/platform_settling_orders_test.dart` (cloud till) | 29 passed |
| `vendor/bin/phpunit --filter PosTableChecksTest` (SQLite) | 49 passed |
| `scripts/check.sh` | exit 0, "All checks passed": 6,988 passed (shared till 3,432 + 1,191 on PostgreSQL, offline app 874 + 6, cloud app 312 + 218, waiter link 37, waiter app 61, SQLite 422 + 435), 34 skipped |

Pictures: `docs/testing/reports/2026-12-29-xorder-tasks/evidence/pos/payment/`. Not tested: a real till with the network cut, a real card terminal, the local SELECT behind `localTender` against a real till database.
