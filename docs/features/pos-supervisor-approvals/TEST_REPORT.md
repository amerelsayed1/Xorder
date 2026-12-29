# Test report — pos-supervisor-approvals
2026-12-28 · working tree on `e8df7abc`, including other sessions' uncommitted work.

## Automated
| Suite | Result |
|---|---|
| Cloud API, full (`vendor/bin/phpunit`, SQLite) | 1,811 passed, 0 failed |
| Till shared module (`flutter test`) | 3,284 passed, 85 skipped |
| Cloud till app (`flutter test`, SQLite engine) | 485 passed, 8 skipped |
| Dashboard and menu (`npx vitest run`) | 198 passed |

## The committed change on its own, 2026-12-30
A clean copy of `9620cb68` plus only this change, without the other uncommitted work.

| Suite | Result |
|---|---|
| Cloud API, full (`php vendor/bin/phpunit`, SQLite) | 1,804 of 1,805 passed. `DynamicQrTest` got a 503 because the copy had no built menu app; with it added, that file passes (22) |
| Cloud till app (`flutter test`, SQLite engine) | 505 passed, 8 skipped |
| Till shared module (`flutter test`) | 3,284 passed, 85 skipped |
| Offline till app (`flutter test`) | 872 passed, 1 skipped |
| `flutter analyze`, the three till members | No errors or warnings |

## Live: real till, local server and PostgreSQL, restaurant elmenzlawy
Cashier with no discount, price, refund or cash permission; a second person approved by PIN on the till.

| Step | Cloud answer | Stored |
|---|---|---|
| Plain sale, 15.00 | 201 | No approver |
| Sale with approved 10% discount and price change, 103.50 | 201 | Supervisor on both |
| Approved refund, 15.00 | 201 | Both people |
| Approved cash out, 20.00 | 201 | Both people, plus `pos_cash_movement.approved` in the audit log |
| Sale with approved 20% discount, server stopped, 12.00 | 201 after the server came back, one order | Supervisor |
| Shift close | closed | Expected 595.50, counted 595.50, difference 0 |

The offline sale did not go up during about two minutes after the server returned, while the till was idle. That is the till's rule (`SyncSchedule` in `cloud_sync.dart`): retry after 30 minutes, or sooner on the next action or a manual sync.

## Not proven
- Cash in on a real till: F11 is taken by macOS. Covered by automated tests only.
- A line discount on a real till.
- AC-6 on a real till: records refused before the update.
- A Windows till, and the till's PostgreSQL version of the changed query.
- Production-size lock time for the migration.
