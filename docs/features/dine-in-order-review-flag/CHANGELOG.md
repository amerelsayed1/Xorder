# Changelog: dine-in-order-review-flag

## 2026-12-28: fixes after an independent code review (no blockers found)

- The cloud waiter clear now requires `pos.operate`, as a waiter edit and the till clear do (`WaiterCheckService::markRoundChecked`).
- Working out the flag can no longer refuse a diner's order. A failure is reported and the round goes unflagged (`PublicOrderController::reviewReasons`, BR-1).
- A refused clear from a LAN handheld now answers `422 REFUSED` with the platform's code, instead of `404 NOT_FOUND` (`WaiterRoundCheckRefused`).
- An open sale screen follows a flag raised or cleared elsewhere at the floor's next refresh (`followRoundsToCheck`). Only the flag follows; lines and money do not.
- The `Ticket` doc comment was moved back onto `Ticket`.

## 2026-12-28: built (uncommitted, branch `feat/floor-sections-timers`, base `ac3bdbc4`)

- Spec written from the user's request. It revives old xorder-cloud branch `feat/order-review-flag`, redesigned per round and shown on the POS. Decisions D1–D6.
- Plan approved by the user ("approve, build all"): the migration, contract POS-BE-038 and every stage.
- **Cloud.**
  - Migration `2026_12_28_000100` (four nullable columns on `order_rounds`).
  - `RoundReviewSignals` computes the reasons when a diner's table round is recorded.
  - The floor and the check gain `rounds_to_check`.
  - New clear routes for the till (`pos.operate`) and the waiter (`waiter:shift`).
  - The table context gains `location_requested`.
  - `GeoFence` exposes the accuracy tolerance and a signal-fence test.
  - `CustomerDirectory::upsert` also says whether the phone was known.
- **Menu (Vue).** For a fenced branch with enforcement off, the menu asks for location; a refusal or no fix still opens the menu.
- **POS till (cloud app).**
  - `Ticket.roundsToCheck` and `DiningTable.roundsToCheck`.
  - A round banner with reasons and a "Checked" button in the cart.
  - A "Check" marker on the floor tile.
  - `PlatformParkedStore.markChecked`. It re-reads a check when the floor's count changes, because a clear does not move `check_version`.
  - Strings in English and Arabic.
- **Waiter.**
  - Optional `rounds_to_check` on the LAN wire.
  - `WaiterClient.checkRound` and the LAN route `tables/{id}/rounds/{round}/checked`.
  - The till forwards the clear to the platform as the waiter.
  - The handheld shows the marker, the banner and "Checked", in English and Arabic.
- Ledgers: POS-BE-038 added to both `BACKEND_TO_POS.md` copies.
- Rollout: deploy cloud first (additive), then the POS and handheld builds. Either order is safe for old clients.
- 2026-12-31 — XORD-201: the till's "checked" call needs an open shift (`403 SHIFT_REQUIRED`). Cloud only; `PosRoundCheckTest::test_with_no_open_shift_the_round_is_not_cleared`.
