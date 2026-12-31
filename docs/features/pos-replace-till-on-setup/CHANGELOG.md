# Changelog — pos-replace-till-on-setup

## 2026-12-28 — built (uncommitted)
- Cloud `PosProvisioningService::claim`: refuses a different computer claiming an active till with an open shift (`422 TERMINAL_SHIFT_OPEN`); every claim clears `previous_token_hash` / `device_token_rotated_at`; audit `replaced_device`. EN/AR messages. 7 new tests.
- POS: `PosTerminalSummary` gains `shiftOpen`, `pendingCount`, `lastSeenAt`, `isReplaceable`; cloud app parses them.
- POS setup: no auto-register beside a till in service on the branch; terminal step lists tills in service ("Replace"), blocked ones disabled with the reason; confirmation dialog before replacing; a server refusal marks the till blocked; changing branch drops a till-in-service pick. EN/AR strings, refusal mapping. New `test/features/replace_till_step_test.dart`; `auto_placement_test.dart` test at the old `:129` reversed (it pinned the silent second till).
- Contract: POS-BE-023 amendment in both `BACKEND_TO_POS.md` copies; POS-BE-016 table title corrected.
- Rollout: cloud first, then the POS build.
