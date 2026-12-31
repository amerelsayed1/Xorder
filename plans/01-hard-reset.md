# Plan 01 — Hard reset (Cloud and Offline POS)

**Status:** ready to build · **Updated:** 2026-11-24 · **Decision D1 (owner):** settings-only. A hard reset erases this machine's memory, never sales or database data.
**Scope:** `packages/shared_module`, `apps/xorder_pos_offline`, `apps/xorder_pos_cloud`

## 1. What exists today (read from source, not run)

| Piece | Where | Does |
|---|---|---|
| `TerminalReset.run()` | `packages/shared_module/lib/app/providers.dart` (~L2589) | "Ordinary" reset: clears `config.json`, setup progress, DB credentials, admin DB secret. **Keeps** licence and terminal id. |
| `TerminalReset.runHard()` | same file (~L2630) | Everything `run()` does, plus: licence file + cached verdict, `secrets.json`, the whole OS secret store, renewed terminal id, staff signed out. Touches no sale, database, backup or platform record. |
| `hardResetSurvivorsProvider` | same file; cloud override `apps/xorder_pos_cloud/lib/wiring.dart:69` | Puts the cloud data-file key back after the wipe so unsent sales stay readable. Correct under D1; keep as is. |
| Hard-reset dialog | `features/setup/presentation/hard_reset_dialog.dart`, button at `setup_wizard.dart:147` | **The only caller of `runHard()`.** |
| Force reset, Ctrl/Cmd+Shift+R | `force_reset_dialog.dart:93` | PIN-gated, works mid-shift — but calls `run()`, not `runHard()`. |
| Back office "Reset terminal" | `apps/xorder_pos_offline/.../management_terminal_pane.dart:105` | Offline app only; refuses while a shift is open; calls `run()`. |
| Tests | `test/features/hard_reset_test.dart`, `force_reset_gate_test.dart` | Cover the wizard button and the force-reset gate. |

## 2. The actual gap

`runHard()` exists and is correct, but it is **only reachable from the setup wizard's first screen** — i.e. on a till that is *not yet set up*. On a till that is set up:

- **Cloud app:** only the hidden shortcut, which keeps the licence and saved secrets (device token). No visible control at all. There is no back office to host one.
- **Offline app:** the back office button, same limitation, and it refuses mid-shift with no escape.
- Neither can do the "blank till / hand to another business / new licence" reset without first doing an ordinary reset to reach the wizard, then pressing the wizard's hard-reset button (works, but undiscoverable and not gated by who the user is).

So the work is **reachability, gating and honesty about cost**, not new wiping logic.

## 3. Goal

On both apps, an authorised person can run the hard reset from a set-up till, with the same safeguards as force reset, and it ends at the same blank-till state the wizard button produces today.

## 4. Behaviour

**One shared flow** (lives in `shared_module`, so both apps get it):
1. **Entry points**
   - Both apps: Settings menu → "Reset this terminal…" (new, in the shared Settings bar), plus the existing shortcut.
   - Offline app: keep the back office System › Terminal pane, add a "Hard reset" action beside "Reset terminal".
   - Wizard first screen: unchanged.
2. **Choice** in one dialog: *Reset setup (keep licence)* → `run()` · *Hard reset (blank till)* → `runHard()`. Hard is the stronger, clearly labelled option.
3. **Gate:** supervisor/owner PIN via `checkStaffPin` with the existing 5-try lockout (reuse the force-reset gate; do not fork it). A till that is not set up is not asked, as today.
4. **Cost screen before confirming** (reuse force reset's cost read; unknown shown as unknown, never as "nothing"):
   - open shift — on a hard reset this is a **warning with explicit confirmation**, not a refusal (matches force reset; the back-office pane's refusal stays for the ordinary reset).
   - **Cloud only:** unsent/held sales in `pos_outbox`. They survive (data is untouched) but this till will not sync them until it is licensed and provisioned again — say so.
   - **Offline only:** if other tills are connected, say they keep working against the same database; only this machine forgets it.
   - Always state what is kept: sales, database, backups, platform records.
5. **Run** `runHard()`, then route to `PosRoutes.start` (as `_forceReset` does).
6. **After a hard reset on Cloud:** the data file and its key remain; re-provisioning the same business must find the file again rather than create a second one (see §6, risk R1).

## 5. Work breakdown

| # | Work | Files (expected) | Size |
|---|---|---|---|
| 1 | Extract the force-reset gate + cost read into a reusable `TerminalResetFlow` (PIN gate → cost → choice → run) | `features/setup/presentation/force_reset_dialog.dart` → new shared widget | M |
| 2 | Add the choice step ("keep licence" vs "hard reset") and wire `runHard()` | same + `providers.dart` untouched | S |
| 3 | Settings-bar entry in the shared shell; permission check | `app/app.dart`, settings bar | S |
| 4 | Offline back office: add Hard reset next to Reset terminal | `management_terminal_pane.dart` | S |
| 5 | Cloud: cost screen shows unsent sales count; verify survivor key + data file after hard reset | `apps/xorder_pos_cloud` | S |
| 6 | Strings, EN + AR, differ from each other (existing test checks this) | `core/l10n/app_strings.dart` | S |
| 7 | Tests (§7) | shared `test/`, each app's `test/` | M |
| 8 | Docs: one line in `CLAUDE.md`, support note in `docs/pos/10-offline-install-runbook.md` | docs | S |

Order: 1 → 2 → (3 ∥ 4 ∥ 5) → 6 → 7 → 8.

## 6. Risks

- **R1 (cloud):** after hard reset the data-file key survives but the terminal id is renewed. Confirm a re-provisioned till reopens the existing `xorder_pos_cloud.db` instead of starting a second file, and what happens if it is provisioned for a *different* business (old business's sales sitting in the file). Needs a decision or a guard — see D6.
- **R2:** a hard reset mid-shift orphans the open shift's terminal id. Already accepted for force reset; carry the same wording.
- **R3:** the Windows installer's `ProgramData` role and credentials are not the app's to delete; document, don't touch.
- **R4:** two entry points with different strength can be confused — the choice dialog must name the licence consequence in the buttons themselves, not only the body text.

## 7. Acceptance criteria

- On a set-up Cloud till and a set-up Offline till, Settings → Reset this terminal → Hard reset ends on the welcome/wizard screen with no licence, no saved secrets, a new terminal id, signed-out staff.
- After it: every sale, shift and backup is still present (offline: rows in PostgreSQL; cloud: file and key intact) — asserted in tests for both engines.
- A cashier, a wrong PIN, and a fifth failed try cannot reach the cost screen.
- Cancel at any step changes nothing.
- An open shift shows a warning and still allows the reset; unsent cloud sales are counted on screen.
- EN and AR wording exist and differ; `hard_reset_test.dart` and `force_reset_gate_test.dart` still pass; new widget tests cover the choice step and both apps' entry points.
- `scripts/check.sh` green.

## 8. Open decisions

- **D1** ~~Erase data?~~ **Answered: no, settings only.**
- **D2** Who may do it: owner only, or any role with the terminal-manage permission? (Force reset today: anyone who passes its gate.)
- **D3** Should the hard reset also be offered on the Cloud app's welcome screen when the till is unconfigured but a licence is present? (Wizard button covers this today.)
- **D4** Keep the hidden shortcut once a visible Settings entry exists?
- **D5** Does a hard reset on Cloud also tell the platform to free the device seat (needs plan 12 / backend), or stay strictly local as today?
- **D6** Cloud re-provision after hard reset: reopen the existing data file, and refuse (or warn) if the new business differs from the one that wrote it?
