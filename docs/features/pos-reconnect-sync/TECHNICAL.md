# Build plan — pos-reconnect-sync
Status: approved and built 2026-12-28, committed 2026-12-29, not released · Behavior and criteria: `FEATURE.md`

## Shape
Till only. No API, database, permission or cloud change, so nothing to deploy on the platform and no contract to version. The heartbeat endpoint is used as it is. Its limit is 120 a minute per address; one unreachable till would make about one a minute.

## Stages
**1. One timer, set by every pass** (G1, BR-3)
- Move the timer out of `wiring.dart` into `CloudSync` (`start()`, stopped by `dispose()`), and set it when any pass ends.
- Keep what the present timer guarantees: first pass 5 s after launch, passes never overlap, 20 s floor, no timer under manual sync.

**2. Quick checks while unreachable** (G2, BR-1, 2, 5, 6, 7)
- `SyncSchedule` gets the 15 / 30 / 60 s steps and takes the number of failed tries. The 20% variation is injected, so tests are exact.
- "Unreachable" is the existing `platformReached == false`. A platform that answers with an error keeps 30 minutes.
- A timed check that gets no valid heartbeat reply stops there. Today the drain runs anyway; passes started by a sale or by "Sync now" keep doing that.

**3. Keep going after a full batch** (G3, BR-4)
- `DrainReport` gets `moreWaiting`: a step read its full 25 and delivered at least one, or set at least one aside for a person (both leave the queue). It makes the outcome unsettled, with a 20 s wait.
- That condition stops 25 refused sales from looping every 20 s.
- Every timed pass leaves out rows refused (`attempts > 0`) in the last 29 minutes (`_notResting`). The plan said follow-up batches only; an unsteady connection would have retried refused rows every minute the same way. Rows left out are reported as `rested`, so the till keeps its 30-minute retry.
- A "too many requests" answer (429) ends the pass without raising `attempts`; today it counts as a refusal (`classify` defers it and `attempts` goes up). Next try after 60 s.

**4. Tests, docs, live check**

## Found while building
- A pass during which a sale is rung up could miss it and then wait four hours. The sale now gets a pass of its own afterwards; so does "Sync now" pressed during a timed pass.
- A sign-in page that answers the heartbeat with a 200 counted as "everything sent". `SyncOutcome.settled` now needs `platformReached`.
- A pass that threw (the till's own database failing) ended the old timer for good. It now retries after 30 minutes, and says so in the log.

## Changed after review (2026-12-28)
- A sale whose own pass met a 502 page during a server restart was recorded as refused and rested 30 minutes. When the pass's heartbeat was not answered by the platform, an unreadable reply now leaves `last_attempt_at` empty, so the sale goes on the next timed pass. `attempts` still goes up.
- 25 sales in a row set aside for a person hid sale 26 for four hours; fixed in `moreWaiting`.
- A record left to rest makes the till look again after 5 minutes (`SyncSchedule.rested`), so its retry comes 29 to about 35 minutes after the refusal, not up to an hour.
- A disposed loop no longer starts the pass somebody had asked for.
- `signInRefreshingStaff` asks once more after its 8 s limit: its pass may have waited behind one that already brought the new cashier.

## Files
`apps/xorder-pos/apps/xorder_pos_cloud/lib/data/cloud/cloud_sync.dart`, `outbox_drain.dart` beside it, `wiring.dart` two folders up; `apps/xorder-pos/packages/shared_module/lib/domain/models/sync_outcome.dart`.

## Tests
| Criteria | Test |
|---|---|
| AC-1, 2, 7, 8 | New `test/data/cloud_sync_timer_test.dart`, controlled clock and fake platform. AC-1 must fail on today's code first |
| AC-3 | New case in `outbox_drain_test.dart` with 60 sales. Must fail first |
| AC-4, follow-up batches and 429 | New cases in `outbox_drain_test.dart`: 60 sales with 3 refused, and a 429 part-way |
| AC-4 and the step values | `sync_schedule_test.dart`; its "half an hour when it stopped answering" cases change on purpose, its refused, rejected and quarantined cases must not |
| AC-5 | Existing XORD-066 cases, plus one reconnecting after an offline close |
| AC-6 | New case beside the sign-in page cases |
| Once only | Existing idempotency tests, unchanged |

Then the full `shared_module`, cloud till (SQLite and default) and offline suites, plus the analyzer. Live: on the elmenzlawy till, stop the local server, make a sale, start the server, touch nothing, time it.

## Risks
| Risk | Answer |
|---|---|
| A shift closes on the platform before its sales | BR-5; AC-4 and AC-5 |
| All tills return at once after a platform outage | Variation, heartbeat first, 25 at a time |
| Tills sharing one address reach the 240-a-minute limit | 25 a batch, 20 s apart, is about 75 a minute per till, plus table reads. Three busy tills with long backlogs could reach it; stage 3 ends the pass on that answer and does not count it as a refusal |
| The computer sleeps | Timers pause; the check runs soon after it wakes. Not proven on Windows |

## Rejected
- Only shortening 30 minutes: leaves G1 and G3 and speeds up refusals, against BR-5.
- Asking the operating system whether there is internet: a new dependency, and a network is not proof the platform answers.
- Sending as soon as a table request succeeds: works only while a sale or floor screen is open. Could be added later to save up to a minute.

## Rollback
Reinstall the previous till build. No stored data changes shape.

## Approval
Timing approved by the owner 2026-12-28. Nothing is committed or released without a separate yes.
