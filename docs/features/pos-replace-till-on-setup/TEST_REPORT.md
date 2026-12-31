# Test report — pos-replace-till-on-setup

Date: 2026-12-28 · Machine: owner's Mac (darwin) · Base: monorepo `2ca772c0` + uncommitted change · Cloud tests on SQLite `:memory:`; no PostgreSQL run.

## Commands and results (real output, summarised)
| Command | Result |
|---|---|
| `cd apps/xorder-cloud/apps/api && APP_KEY=base64:<throwaway> php artisan test --filter PosProvisioningTest` | `passed`, 42 tests, 288 assertions (7 new). Without `APP_KEY` the run fails on `MissingAppKeyException` (shell environment, not code; CI runs `key:generate`). |
| `… php artisan test` (full API suite, before the review fixes) | `passed`, 1758/1758. After the fixes only `lang/ar/xorder.php` and the test file changed; the provisioning filter was re-run (above). |
| `cd apps/xorder-pos/packages/shared_module && flutter test test/features/replace_till_step_test.dart test/features/auto_placement_test.dart test/features/terminal_adoption_test.dart test/features/setup_wizard_test.dart test/features/cloud_setup_collapsed_test.dart` | `All tests passed!` (+104) |
| `… shared_module && flutter test` (full, after the fixes) | `All tests passed!` +3281, ~85 skipped (PostgreSQL-tagged suites; `POS_PG_HOST` unset) |
| `cd apps/xorder-pos/apps/xorder_pos_cloud && flutter test` (after the fixes) | `All tests passed!` +326, ~14 skipped |
| `flutter analyze` in both members | 0 errors, 0 warnings; only the existing `material.dart`/`Global*Localizations` deprecation infos (the new test uses the same delegates as existing tests) |
| `bash scripts/harness/verify.sh` | 445 `PROBLEM` lines, all old pre-split POS paths in existing docs; none on this feature's inventory row |

`scripts/check.sh` (PostgreSQL suites) was **not run**; this change touches no PostgreSQL code.

## Independent review (code-reviewer, 2026-12-28) and what was done
| Finding | Action |
|---|---|
| Confirmation could be skipped: pick a till in service, go back, change branch, press "Use this till" | **Fixed**: `setBranch` drops an active-till pick from another branch; the pane looks the pick up among all tills in service. Test: `auto_placement_test.dart` "changing branch after picking a till in service drops the pick…" |
| List not refreshed after a `TERMINAL_SHIFT_OPEN` refusal; retries spend new pairing codes | **Fixed**: the refused till is marked blocked and the pick cleared. Test: `replace_till_step_test.dart` "replacing asks first…" (asserts the blocked row) |
| A row with no stored fingerprint cannot re-claim itself while a shift is open | **Kept on purpose** (same machine must be proven); test `test_a_till_with_no_recorded_fingerprint_is_treated_as_another_computer`; way out is close / force-close |
| Some cloud tests pass on the old code too | Accepted: they pin behaviour (same row, same computer, closed shift, tenant 404). The two that prove the change are the open-shift refusal and the rotated-token test. |
| `replaced_device` audit flag not asserted | **Not tested**: audit entries go to the daily activity file, not a table |
| Arabic: server said "هذا الجهاز"; unsent count not pluralised | **Fixed** ("هذا الكاشير"; 1 / 2 / 3–10 / 11+ forms, tested) |

## Gaps (need a person or later work)
- The alert on a real till, in Arabic and English (AC-8 visual) — **not seen**.
- End to end on the local stack: reset the till, replace "كاشير ١", check the dashboard count and that the old computer is signed out — **not done**.
- Unsent sales: the POS check relies on the last heartbeat; a computer that died with unsent sales may report 0. Those sales stay on that computer (risk accepted in FEATURE §11).
- Two computers replacing the same till at once: serialised by `lockForUpdate` on PostgreSQL (read, not tested).
- A same-computer re-claim now also loses the 24 h rotation overlap (harmless; documented in the contract note).
