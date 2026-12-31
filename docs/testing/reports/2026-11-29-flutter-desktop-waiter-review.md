# Flutter POS review — desktop tills + waiter handheld (2026-11-29)

Review only. No code was changed, formatted, stashed or committed. This report is the only file written.

## 1. Scope

| Item | Value |
|---|---|
| Branch / HEAD | `feat/floor-sections-timers` @ `1977033a`, plus a **large uncommitted working tree** (POS-BE-034 cloud shared tables) that another session is still editing |
| Members | `packages/shared_module`, `apps/xorder_pos_cloud`, `apps/xorder_pos_offline`, `apps/xorder_pos_waiter` (+ `packages/xorder_waiter_link` where the waiter path needed it) |
| Read directly (by me) | The whole uncommitted POS diff (`git diff -- apps/xorder-pos`): `platform_parked_store.dart`, `platform_ops_queue.dart` (new), `platform_settling_orders.dart`, `wiring.dart`, `force_reset_dialog.dart`, `setup_controller.dart`, `deployment.dart`, `permissions.dart`, `floor_screen.dart`, `table_sync_status.dart` (new), `cloud_api.dart`, `app_strings.dart`, `management_terminal_pane.dart`, waiter `mode.dart`/`state.dart`/debug manifest. The server side it talks to, read to rate severity: `apps/xorder-cloud/apps/api/app/Http/Controllers/Pos/TableCheckController.php`, `Services/PosTableCheckService.php`, `Services/WaiterCheckService.php`, `Services/PosOrderService.php:523-533` |
| Delegated (read-only agents) | `code-reviewer`: committed shared code (ticket engine, outbox drain, waiter link). `security-reviewer`: permissions, tenancy, logs, force-reset gate. **Every finding below marked "verified" was opened and checked by me**; agent claims I did not open myself are marked **UNVERIFIED (agent)** |
| Rules followed | `.claude/rules/pos-flutter.md`, `testing.md`, `reporting.md` |
| Shared tree caveat | The suites ran on a working tree another session was editing at the same time. A later edit can change these results |

## 2. Findings, by severity

> **Status update 2026-11-29 (later the same day):** H1, H2, H3 and M1–M4 were fixed in the working tree at the owner's request (not committed). What was built is in `plans/22-cloud-shared-tables.md` §9, "Review fixes"; the tests are in `docs/testing/reports/2026-11-29-plan22-prerelease-fixes.md`, "Review fixes". H4–H7, M5–M7 and L1–L9 are unchanged. The proposed XORD numbers in section 4 are still not written to the QA list.

Severity: **High** = can lose or mis-charge money/orders, or bypass a security gate, in a realistic scenario. **Medium** = wrong state or data loss in a narrower scenario. **Low** = latent, defence-in-depth, or hygiene. "New" = in the uncommitted POS-BE-034 diff. "Committed" = already on HEAD.

### High

**H1 — New. An offline round is replayed onto a NEW visit after the table was paid or voided elsewhere.** Verified (client and server).
- `apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart:524-531`: on any `409 CHECK_CHANGED`, `_flush` takes the version from the reply (`p.baseVersion = current['version']`) and sends the same ops again, up to 3 times.
- Server: `WaiterCheckService.php:130-137`. When the table has no open visit and `version > 0`, it answers `CHECK_CHANGED` with `build(…, null)`, whose `version` is `0` (`:487+`, `'version' => (int) ($visit?->check_version ?? 0)`). With `version == 0` it **opens a new visit** (`activeForTable`).
- Scenario: the cloud till goes offline and rings up a round (adds + send) on T4. Meanwhile a waiter or another till settles T4, and later new guests sit there (or nobody does). The till comes back. The replay gets a 409 at version N. It rebases to 0 (or to the new guests' version), and the round is applied **to a new visit**. The kitchen cooks the old guests' food again. It lands on the new guests' bill, or on a phantom open table.
- Not covered by `platform_parked_store_test.dart`. The rebase test at `:267` covers only "someone else added", not "the visit closed".

**H2 — New. One refused op drops the table's whole offline queue, including sent rounds. More than 50 queued ops always trigger it.** Verified.
- `platform_parked_store.dart:543-552`: any reply that `_retryable` (`:564-572`) does not list drops **every** queued op for the table, and only adds to `_conflicts`. The floor then shows "N changes could not be applied" with no table and no items named (`floor_screen.dart`, `_SyncLine`).
- `_flush` sends the entire queue in one request (`:512-516`). The server allows `ops` `max:50` (`TableCheckController.php:53`), so a busy table queued offline with more than 50 ops gets `422 VALIDATION_FAILED`. That is not retryable, so it is dropped.
- Other permanent refusals do the same to the whole batch, e.g. a `qty`/`remove` on a line another device already removed.
- Scenario: a 20-minute outage at a 10-top. The cashier rings 3 rounds (more than 50 adds/qty ops). On reconnect everything is discarded. The food was never sent to the kitchen, and the cashier sees only a count.
- The test at `:289` asserts the drop-all behaviour. No test covers the 50 cap.

**H3 — New + committed. The hard reset (licence, device token, machine identity) can be reached with no PIN, mid-shift, with unsent sales.** Verified.
- `packages/shared_module/lib/features/setup/presentation/force_reset_dialog.dart:206-212`: an unreachable database gives `_Who.unchecked`, which is allowed the **soft** reset only. Intended.
- The soft reset (`lib/app/providers.dart`, `TerminalReset.run`) sets `setupComplete=false` and resets the deployment. It keeps the licence and the device token.
- Next Cmd+Shift+R: `setUp` is false, so `who = _Who.notAsked` (`force_reset_dialog.dart:46-57`). `shiftRepositoryProvider` is now `UnconfiguredShiftRepository` (`current()` → `null`), and `heldSyncCount()` → `0` (`lib/data/unconfigured/unconfigured_repositories.dart:89,384`), so `openShift == null`, `queued == 0`, `readFailed == false`. The refusal switch (`:94-100`) yields `null`, and the hard reset is offered.
- Second route: the wizard's own button, `setup_wizard.dart:147` → `confirmAndHardReset` (`hard_reset_dialog.dart:20-28`), runs `runHard()` with no sign-in and no shift or outbox check (committed in `ba8913da`).
- Scenario: a cashier pulls the network cable on an offline till mid-shift, soft-resets (allowed, no PIN), then hard-resets. The licence and device token are gone while an open shift and unsent sales sit in the database. That is exactly the case the 2026-11-29 gate was written to refuse. Whether the queued sales can still be sent under a renewed identity is **UNVERIFIED**.
- `test/features/force_reset_gate_test.dart:385` only asserts that the dialog appears when not set up. No test chains a soft reset into a hard one.

**H4 — Committed. Voiding one sent line voids every sent line with the same dish and options, across rounds.** Verified in the engine.
- `lib/domain/services/ticket_engine.dart:471-474`: `if (l.key == lineKey) l.copyWith(voided: voided)` runs on **all** lines. `TicketLine.key` is only `productId:sortedModifierIds` (`lib/domain/models/ticket.dart:239-244`), and `sendRound` (`ticket_engine.dart:498-512`) keeps each round's lines separate.
- Scenario: round 1 sends 2 burgers and round 2 sends 1 burger. The cashier voids the round-2 burger. All 3 are voided, and the guest is not charged for food they ate. Waste is recorded for 3.
- Agent-reported knock-on effects, **UNVERIFIED (agent)**:
  - `cancelLine` (`:406-414`) finds the sent twin first and refuses a legitimate draft cancel, including the waiter's remove and quantity-to-zero.
  - A line discount keyed by `lineKey` survives its line's void (`ticket.dart:722-724`).
- Not covered: `test/domain/ticket_void_test.dart` uses single-line tickets only.

**H5 — Committed. The cloud drain can close a shift on the platform before that shift's later sales are delivered.** Verified: phase order and the server's shift match.
- `apps/xorder_pos_cloud/lib/data/cloud/outbox_drain.dart:305-321`: one pass runs `customer → shift_open → order → cash_movement/refund → shift_close`, each phase capped at `passLimit = 25` (`:53`, `:352`, `:540`). Nothing holds `shift_close` back until that shift's orders are out.
- Server: `PosOrderService.php:523-533` (`resolveShift`) matches only **OPEN** shifts.
- Scenario: a 3-hour outage with 60 sales, then cash-up. Pass 1 sends 25 orders and then the close. The other 35 orders find no open shift, so the platform's shift totals and expected cash are wrong.
- **UNVERIFIED (agent)**: that those orders are still accepted with a null shift and never resent (`PosOrderService.php:105`), and that cash movements get `SHIFT_NOT_OPEN` (`PosShiftService.php:231-237`). No test covers more than 25 rows at close.

**H6 — Committed. Editing a note re-prices the line and strips its combo; there is no stage check.** Verified in the engine.
- `ticket_engine.dart:802-829`: `setLineNote` rebuilds each matching line with `TicketLine(...)` and drops `includedAllowance` (default `Money.zero`, `ticket.dart:189`) and `combo` (`ticket.dart:214`).
- Effect: free options start charging (`ticket.dart:263-272`), and a combo loses its components. It applies to `sent` lines and to every same-key twin.
- The waiter path reaching it (`till_waiter_backend.dart:415-416`, `WaiterSetNote` with no draft check) is **UNVERIFIED (agent)**.

**H7 — Committed. Waiter-link PIN lockout resets on any success, so a supervisor PIN can be brute-forced from a registered handheld.** Verified.
- `packages/xorder_waiter_link/lib/src/server.dart:185`: failures are keyed by device id (or by IP when there is no token), never by username.
- `:205`: `_failures.remove(key)` runs on any successful sign-in.
- `:290-302`: a flat lockout. After it expires the counter starts again from 0.
- Scenario: a waiter tries 4 PINs against the manager's username, signs in once as themselves, and repeats. Nothing ever locks. A 4-digit PIN falls in about 2,500 cycles.
- Also `:199-203`: the right PIN from a user without `operate` returns `notPermitted`, not `wrongPin`, and is not counted. That confirms the PIN is correct.
- Supervisor approvals accept a PIN alone (agent: `postgres_admin_repositories.dart:437`, **UNVERIFIED**).

### Medium

**M1 — New. A lost reply duplicates ops, and later edits to that line are silently lost or resurrected.** Verified on the client. The server dedupe was read.
- `packages/shared_module/lib/data/cloud/cloud_api.dart:352-353`: every `DioException`, including a `receiveTimeout` after the server applied the batch, becomes `CloudReply.offline()`.
- `save()` then enqueues the same ops with the same `client_op_id`s (`platform_parked_store.dart:430-433`). A later qty change or remove of that line is folded into the queued `add` (`_enqueue`, `:451-497`).
- On replay the server answers that `add` as `duplicate` (`PosTableCheckService.php:65-72`) and ignores its new qty. A "removed" line simply stays on the platform, and if a `send` was in the first batch it was cooked.

**M2 — New. One stuck table blocks every other table's replay, possibly forever.** Verified.
- `_retryable` (`platform_parked_store.dart:564-572`) treats every 401/403 as "not now". That includes `POS_CAPABILITY_MISSING` (the queued `acting_user_id` lost `pos.operate`; `PosTableCheckService.php:366`).
- `_flushAll` stops at the first table that returns false (`:502`).
- Scenario: the queue for T1 was made by a since-demoted waiter. T2…T9's offline edits never replay, and the floor only shows "N changes waiting".

**M3 — New. After a restart while offline, a void is done locally while the platform visit stays open.** Verified.
- The queue is persisted (`FilePendingOps`) but `_known` is memory-only (`platform_parked_store.dart:169`).
- After a restart with no network, `voidTable` sees `known == null && held != null` and takes the "never on the platform" branch (`:226-236`): it drops the queue, returns `null` (no waste recorded) and reports success.
- But `held.baseVersion > 0` shows the platform did have the table, with rounds the kitchen made. The visit stays open on the platform and reappears on reconnect. That contradicts the documented "offline, the void is refused".
- The same state makes the offline overlay show only the queued lines (`_view` with `base == null`, `:581-638`), a partial check.

**M4 — New. Replayed edits are attributed to whoever made the first queued edit.** Verified.
- `PendingTable.actingUserId` is final (`platform_ops_queue.dart:14`), and `_enqueue` uses `putIfAbsent` (`platform_parked_store.dart:451-465`). Later edits by another staff member replay as the first person. That is wrong in the audit trail, and it can trigger M2 if that first person lacks the capability.

**M5 — Committed. Rows that are deferred forever starve their outbox phase.** **UNVERIFIED (agent)**: `outbox_drain.dart:137-149` (`classify` defers unknown codes, incl. 403 `POS_CAPABILITY_MISSING`), and the oldest-25 queries at `:334-353`, `:532-543` with no attempts cap or backoff.

**M6 — Committed. Cash-up and cash movements parse amounts with the default exponent.** Partly verified.
- `Money.tryParse(...)` takes no exponent at `features/shift/presentation/shift_dialogs.dart:212,422` and `features/cash/presentation/cash_dialogs.dart:72`.
- This matters only for a non-2-decimal currency. The cloud wiring also hardcodes `currency: 'EGP', exponent: 2` (`apps/xorder_pos_cloud/lib/wiring.dart:63-64`).
- The shift summary's `Money(raw as int)` (`postgres_shift_repository.dart:514-580`) is **UNVERIFIED (agent)**.

**M7 — New (process). The till integrates a contract that is not READY.** `apps/xorder-pos/docs/coordination/POS_TO_BACKEND.md:2362-2364` marks POS-BE-034 **APPROVED, "not READY until the cloud half is on production"**. Neither copy of `BACKEND_TO_POS.md` (the cloud-owned ledger) has a POS-BE-034 entry, nor one for the `/void` amendment. Per `pos-flutter.md`, the cloud till must not ship this before the ledger flips to READY.

### Low

- **L1 — New.** The queue file is `table_ops_queue_${businessId}.json` (`wiring.dart:71`): per business, not per branch. Neither `run()` nor `runHard()` deletes it. Re-pairing to another branch replays the old branch's table ids. The server refuses them (`PosTableCheckService.php:342-344`, 404), so the harm is stale overlay rows and dropped-queue noise, not a cross-tenant write.
- **L2 — New.** `forget()` (`platform_parked_store.dart:289-293`) clears `_ids`/`_known` but not `_pending`/`_shown`.
- **L3 — New.** `refresh()` throws `StateError` when one `check(id)` fetch fails mid-refresh, including an outage (`:340-346`), instead of falling back to the cached floor the way `floor()`'s offline branch does.
- **L4 — New.** The `_changes` broadcast controller (`:120`) is never closed. `_platformTablesProvider` (`wiring.dart`) registers no `onDispose`.
- **L5 — New.** On a cloud till the platform void runs before the local approval is spent (`platform_settling_orders.dart:153-183`). The server re-checks `pos.void`, so this is defence-in-depth only (security-reviewer F5; the order verified by me).
- **L6 — New.** The soft reset keeps the cloud device token (`TerminalReset.run`). Combined with H3's unchecked path, a till can be re-pointed while it still holds the platform credential. Whether the drain would then send another database's rows is **UNVERIFIED**.
- **L7 — Committed, latent.** `postgres_service_charges_repository.dart:59` reads a list column with `row[5] as List?`, which `pos-flutter.md` forbids (use `row_reads.dart`). On SQLite the column is `TEXT` (`sqlite_schema.dart:~901`), so the read throws, and `providers.dart:1574` would silently drop charges from totals (`valueOrNull ?? []`). The cloud till stores no service-charge rows today (nothing in `apps/xorder_pos_cloud/lib` writes them), so this is not live. The same cast pattern breaks `option_groups_admin` on SQLite (offline back office only).
- **L8 — Committed.** Per the agent, waiter sessions keep the sign-in capability snapshot for up to 12 h idle (`server.dart:219,231-242`), and `NetworkLog` prints the pairing code, licence key and customer phone in any non-release build (`network_log.dart:30-55`). Both **UNVERIFIED (agent)**.
- **L9 — l10n.** Every new key has both `en` and `ar` (they are abstract on `AppStrings`, so a gap would not compile). Gaps:
  - Exception text reaches the UI untranslated: `hardResetFailed('$error')` (`force_reset_dialog.dart`, `management_terminal_pane.dart`), and `TableVoidFailed.toString()` (`platform_parked_store.dart:44-50`) shows English in the Arabic UI.
  - The Arabic plural `'$n تعديلات'` (`tablesWaiting` / `tablesConflicts`) is only correct for 3–10.

### Checked and found correct

- `DeploymentConfig.isPrivateNetworkHost` (`deployment.dart:340-366`) needs four numeric octets, so `10.0.evil.com` is rejected. `[::1]` works, and public http is upgraded.
- Pasting a business address repoints the till only in debug builds (`setup_controller.dart`, `setBusinessAddress`). Same for the waiter's `cloudWaiterUri` and the cleartext debug manifest.
- Force-reset sign-in counts every refusal, and an unchecked sign-in never reaches the hard option directly. The gap is only H3's two-step route.
- Platform void: `client_op_id = ticket.id`, a 409 keeps the queue, and offline is refused (apart from M3).
- Per the agent: the order outbox insert is in the order's transaction with `ON CONFLICT DO NOTHING`, the idempotency keys are stable, and `roundHalfUp` is applied once per tax rate.

## 3. Test results

Toolchain: Flutter 3.50.1 (stable, 2026-11-18). A local Homebrew PostgreSQL 16 was available on `127.0.0.1:5432` (test databases only; no production access, `db-backups/` not touched). `pubspec.lock` was unchanged by the runs (sha1 `7c0767d2…` before and after). Logs: `/private/tmp/claude-501/-Users-amerelsayed-Projects-Xorder-mono/22b3dc24-57dd-4094-ae50-b5f7875cc917/scratchpad/logs/`.

| Member | Command | Exit | Result (last line) | Baseline |
|---|---|---|---|---|
| shared_module | `flutter analyze` | 1 | `224 issues found.` — **0 errors, 0 warnings**; all `info • deprecated_member_use` (`package:flutter/material.dart`, `GlobalMaterialLocalizations`, `GlobalCupertinoLocalizations` deprecated in 3.47+) | — |
| shared_module | `flutter test` | 0 | `01:57 +2687 ~79: All tests passed!` | +2687 ✔ |
| shared_module | `POS_TEST_ENGINE=sqlite flutter test` | 1 | `17:54 +3562 ~18 -210: Some tests failed.` | see below |
| xorder_pos_cloud | `flutter analyze` | 1 | `15 issues found.` — 0 errors, 0 warnings (infos only) | — |
| xorder_pos_cloud | `flutter test` | 0 | `00:06 +163 ~9: All tests passed!` | +161 → +163 (new tests in the diff) |
| xorder_pos_offline | `flutter analyze` | 1 | `218 issues found.` — 0 errors, 0 warnings (infos only) | — |
| xorder_pos_offline | `flutter test` | 0 | `01:06 +865 ~1: All tests passed!` | +865 ✔ |
| xorder_pos_waiter | `flutter analyze` | 1 | `13 issues found.` — 0 errors, 0 warnings (infos only) | — |
| xorder_pos_waiter | `flutter test` | 1 | `00:04 +21 -2: Some tests failed.` | +21 -2 ✔ |
| all | `bash scripts/check.sh` | 1 | Stopped at the first `flutter analyze` (`224 issues found.`, `set -e`); cleanup `Dropped 0 of 0.` | — |
| shared_module | `POS_PG_HOST=127.0.0.1 … flutter test --tags integration --concurrency=1` | 1 | `34:44 +1105 ~1 -44: Some tests failed.` (12 files; see below) | — |
| shared_module | the same, only the 12 failing files | 0 | `02:43 +156: All tests passed!` | — |
| offline | `POS_PG_HOST=127.0.0.1 … flutter test --tags integration --concurrency=1` | 0 | `00:05 +6: All tests passed!` | — |
| cloud | `POS_TEST_ENGINE=sqlite flutter test --concurrency=1 test/data` | 0 | `00:23 +239 ~8: All tests passed!` | — |
| cloud (re-run 2026-11-29 04:10, after the other session's XORD-062/063 fix) | `flutter test` | 0 | `00:13 +184 ~10: All tests passed!` (`platform_parked_store_test.dart` alone: `+41`) | — |
| all | `dart run tool/drop_test_databases.dart` | 0 | `Dropped 1 of 1.` | — |

**Analyzer.** It reports no errors or warnings in any member. It still exits 1, because `flutter analyze` treats infos as fatal and Flutter 3.50.1 deprecates `package:flutter/material.dart`. As a result **`scripts/check.sh` cannot pass on this toolchain**: it aborts at the first analyze, before any test, so it gives no PostgreSQL coverage. The PostgreSQL passes were run directly with the same `POS_PG_*` environment (rows above).

**PostgreSQL pass: 44 failures in the full run, all passing in isolation.** In the full integration run (1,150 tests, 35 minutes) 44 failed in 12 files. 23 were in `postgres_admin`, 6 in `till_grants_enforced`, 4 in `shift_history` and the rest 1–2 each. The errors are mostly `relation "pos_businesses"/"pos_roles"/"pos_orders" does not exist` and `no schema has been selected to create in`, plus four 30 s timeouts and three `till_grants_enforced` value mismatches. Re-run alone, the same 12 files pass: `+156`, rc 0. So these come from the shared one-database fixture (state left by an earlier suite in the same run, and a slow server), not from code. That matches section 8.2 of the QA file, which already records the full PostgreSQL suite failing on an untouched commit. Not investigated further. During the run the only connections to the server were this run's own test database.

**Waiter: the 2 known failures, confirmed and machine-dependent.** Both are in `apps/xorder_pos_waiter/test/waiter_flow_test.dart` and are pre-existing:
- "address, name and PIN; a table, an item and a round — on a phone, in Arabic"
- "a wrong PIN is worded; a revoked phone is told, then registers itself again"

Both fail on `Expected: 'mona · linux'  Actual: 'mona · macos'`: the device name includes the host OS. These are not regressions.

**SQLite full run: 210 failures in 39 files, none in a suite meant for SQLite.** `check.sh` runs 28 named suites under SQLite. **None of those 28 failed** (checked by script against the log). The failures are suites written for the offline (PostgreSQL) till:
- PostgreSQL-only SQL: `SET ROLE`, `SET search_path`, `SCHEMA`, `information_schema.columns`, `:` casts. Examples: `profit_report` 22, `reports` 16, `customer_directory` 14, `finance_reports` 8, `branch_sales` 7, `postgres_permissions` 6, `business_rename` 4.
- `pg_dump` / restore / installer suites: `backup_restore` 14, `installer_owner` 7.
- Suites that dial a host literally named `sqlite`: `local_bootstrap`, `cloud_defaults_seed`, `offline_end_to_end`, `install_provisioning`, `units`, `pg_archive_restore`.
- PostgreSQL value-type assertions: `'3500'` vs `3500`, `true` vs `1`.
- One group is a code smell rather than a wrong-engine artefact: `option_groups_admin` (34) and `service_charges_schema` (6) fail on `type 'String' is not a subtype of type 'List<dynamic>?'`. That is L7, latent on a cloud till today.

Breakdown by file: see `shared_module.sqlite.log` in the log folder.

## 4. QA findings filed in `docs/qa/XORDER_QA_FINDINGS.md`

Next free id is **XORD-062** (the file says "Continue numbering from XORD-062"; highest heading `### XORD-061`). Added to section 7 on the owner's request (2026-11-29), with a status entry in section 8.3; all are "proposed, not started", no box ticked. The file now says to continue from XORD-072. All are bugs, not enhancements.

| Id | Title | From | Severity |
|---|---|---|---|
| XORD-062 | Cloud till: an offline round replays onto a new visit after the table was settled or voided elsewhere | H1 | High |
| XORD-063 | Cloud till: one refused op (or more than 50 queued ops) drops a table's whole offline queue, including sent rounds | H2 | High |
| XORD-064 | Force reset: the hard reset is reachable without a PIN after an unchecked soft reset, or from the wizard button | H3 | High |
| XORD-065 | Voiding one sent line voids every same-item line from other rounds | H4 | High |
| XORD-066 | Cloud drain closes a shift on the platform before that shift's remaining orders are sent | H5 | High |
| XORD-067 | Editing a line note drops free-option allowance and combo, and is allowed on sent lines | H6 | High |
| XORD-068 | Waiter link: the PIN lockout is cleared by any successful sign-in | H7 | High |
| XORD-069 | Cloud till: a lost reply makes later edits to a queued line vanish or come back | M1 | Medium |
| XORD-070 | Cloud till: a table whose replay is refused with 401/403 blocks every other table's queue | M2 | Medium |
| XORD-071 | Cloud till: after a restart offline, a table void succeeds locally while the platform keeps the visit open | M3 | Medium |

M4–M7 and L1–L9 are suggested as notes on these items or as later ids, if the owner wants them tracked. The items marked UNVERIFIED (agent) should be confirmed before they get an id of their own.

## 5. Not covered

- **Only the agents read these, not me:** the outbox classify/backoff internals (M5), `till_waiter_backend.dart`, `refund_engine.dart`, `postgres_shift_repository.dart` summaries, `network_log.dart`, `postgres_admin_repositories.dart` approvals, waiter session lifetime. Their claims are labelled UNVERIFIED (agent) above.
- **Not reviewed by anyone:**
  - the waiter UI/state beyond the diff, and `xorder_waiter_link` `client.dart`/`wire.dart`;
  - tender add/remove and the payment screen;
  - a Riverpod `mounted`/ref-after-dispose sweep;
  - a sweep of the refund, cash-out, drawer and price-override gates;
  - whether a hard reset keeps the previous business's `ticketProvider`.
- No new tests were written (review only). The missing tests on risky paths:
  - visit closed during replay (H1);
  - more than 50 queued ops and a single permanent refusal (H2);
  - soft reset then hard reset (H3);
  - two same-key sent lines voided or cancelled (H4);
  - more than 25 rows at shift close (H5);
  - `setLineNote` on combo or free-option lines (H6);
  - interleaved waiter sign-ins against one username (H7);
  - a receive timeout after apply (M1);
  - a 403 head-of-line table (M2);
  - a void after an offline restart (M3).
- No run on Windows or a device. The waiter app ran in widget tests only.
- The cloud server side (`PosTableCheckService`, `WaiterCheckService`) was read only to rate client severity; it was not reviewed in its own right.
- **Docs drift reported, not fixed:**
  - `docs/FEATURE_INVENTORY.md:79` (waiter-app still "uncommitted"; it is in since `ba8913da`) and `:87` (pos-cloud-sync UNVERIFIED, no "Verified against" revision);
  - `docs/features/waiter-app/API.md:15-16,40` (documents a `/v1/pair` route the code no longer has; `PIN_WRONG` 401 vs 403 in code), `TEST_PLAN.md:5`, `TECHNICAL.md:125` (per security-reviewer).
  - The freshness check (`knowledge.md` rule 2) was not run for these docs.

## 6. Risks and next action

Risks:
- H1/H2/M1 make the POS-BE-034 offline queue unsafe to ship as is. It can both lose orders and cook or bill them twice.
- H3 undoes the security gate added today.
- H4/H6 are live on every till today.

Next action:
1. XORD-062…071 are filed.
2. Fix H1 and H2 before POS-BE-034 leaves this branch, then H3. A replay must refuse to rebase when the visit changed identity. The queue should be chunked to at most 50 ops per request, and refused ops should be dropped per op rather than per table.
3. Then `/implement` H4–H7.

No commits, pushes or migrations were made.

## 7. Review of the XORD-062 / XORD-063 fix (2026-11-29, 04:15)

**What was reviewed:** the fix another session ([Advisor Fabel]) wrote into the working tree between 03:37 and 03:55. Review only; nothing was edited.
- Till: `apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart` (`_flush`, `_nextBatch`, `_resolve`, `_visitGone`, `_retryable`, `save`, `voidTable`), `platform_ops_queue.dart`, `table_sync_status.dart`.
- Platform: `WaiterCheckService::apply` (`visit_id`, `VISIT_CLOSED`), `PosTableCheckService::ops`/`void`.
- The tests that go with them.

**Verdict:** both findings are fixed for the cases they describe. No blocking defect was found. There is one product decision for the owner and three small gaps.

What the fix does, verified by reading:
- **XORD-062.** The till sends `visit_id` on every replay, save and void. The platform refuses a different or closed visit with `409 VISIT_CLOSED` and applies nothing (`WaiterCheckService.php:136-140`, `:156`). On the till, `_visitGone` (`platform_parked_store.dart:814-820`) also treats a `CHECK_CHANGED` naming another visit as closed, and so is version 0 against a non-zero base, from a platform that predates `visit_id`. The queued ops are then dropped and the table is named on the floor. Saves fence on `_ticketVisit` (`:484-488`), and voids fence on the visit the ticket was read from (`:281-289`).
- **XORD-063.**
  - Batches carry at most 50 ops, one person's each, never mixing ops whose answer was lost with fresh ones (`_nextBatch`, `:725-746`).
  - A refused batch is retried one op at a time, so only the bad op and the edits that depend on it are dropped (`:700-711`, `_dropDependents`).
  - Progress is persisted after each accepted batch.
  - The floor lists the tables concerned (`floor_screen.dart:706-708`, `tablesConflictsAt` in en and ar).
- **Also fixed (M1–M4):**
  - edits after a lost answer stay separate ops and are re-keyed to the platform's line once confirmed (`_resolve`);
  - a table that must wait no longer stops the others (`_flushAll`, `:612-618`);
  - `POS_CAPABILITY_MISSING` is final (`:833`);
  - each op replays as its own author (`_actor`);
  - the queue keeps the platform check it was made on, so a void after an offline restart asks the platform first.
- **Platform:** the op keys are written in the same transaction as the batch (`PosTableCheckService.php:83-105`), so a racing retry is a duplicate, not a second round.

Points for the owner (none blocks the fix):

1. **Decision: a round queued on a *free* table joins whatever party is seated there by replay time.** If the till seats a table offline (`visit_id` null, base 0) and a waiter seats the same table on the platform meanwhile, the replay gets `CHECK_CHANGED` and rebases. It also adopts that visit (`p.visitId ??= check['visit_id']`, `:682`), so the till's round lands on the waiter's check. The test `platform_parked_store_test.dart:269` asserts this on purpose ("rounds only append"). That is right when both devices served the same party, and wrong when two parties were given the same table. **Owner decision (2026-11-29): keep merging.** Both devices are taken to be serving the same party; behaviour stays as built, and the decision is recorded under XORD-062 in the QA file.
2. **Small gap: a dropped edit names the table, not the items.** XORD-063's "expected" asks for both. `_refuse` (`:801-809`) records only labels. The message says "the table was changed elsewhere" even when the visit was paid elsewhere.
3. **Small gap (platform, narrow race): a push for a round that was rolled back.** `notifyKitchen` defers the "new order" push to `app()->terminating` (`WaiterCheckService.php:441-460`). `PosTableCheckService::ops` now wraps `apply` in an outer transaction that can still roll back on the op-key unique violation (`:83-105`), after the push was scheduled. Two concurrent tries of the same batch could push "new order" for an order that no longer exists. It is a notification only; no kitchen ticket or money is affected.
4. **Nit: after one refused batch, the rest of the table's queue goes one op per request.** `single` stays true for the remainder of `_flush` (`:635`, `:702`), so 60 queued ops after an early refusal means about 60 requests. Correct, only slow on a big queue.

Checks run on the current tree (all green):

| Command | Result |
|---|---|
| `apps/xorder_pos_cloud`: `flutter analyze` | `15 issues found.` — 0 errors, 0 warnings (infos only) |
| `apps/xorder_pos_cloud`: `flutter test` | `00:13 +184 ~10: All tests passed!` |
| `apps/xorder_pos_cloud`: `flutter test test/data/platform_parked_store_test.dart test/data/platform_settling_orders_test.dart` | `00:00 +53: All tests passed!` |
| `packages/shared_module`: `flutter test test/features/floor_screen_test.dart` | `00:01 +8: All tests passed!` |
| cloud API: `APP_KEY=<throwaway> php -d memory_limit=1G vendor/bin/phpunit --filter 'PosTableChecksTest\|WaiterCheck\|CloudWaiter'` | `passed`, 24 tests, 223 assertions |
| cloud API: the same with `--filter 'Waiter\|TableVisit\|TableCheck'` | `passed`, 70 tests |

Not done:
- no mutation runs, so it is not shown that the new tests fail without the fix;
- the QA checkboxes for XORD-062/063 are left unticked for that reason;
- no run on a real till against a real platform;
- the whole cloud API suite was not run.
