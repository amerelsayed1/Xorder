# Waiting sales go out soon after the connection returns — pos-reconnect-sync
Status: built 2026-12-28, committed 2026-12-29, not released · Source: owner, "Plan how waiting sales go out soon after reconnecting; no code yet" · Verified against: `e8df7abc` plus the uncommitted working tree

## 1. Summary
When a cloud till loses its connection, sales wait on the till. Today they can wait up to four hours after the connection returns. They should go out by themselves within about a minute.

## 2. Why
The owner's dashboard shows wrong sales until the till sends. It hurts most where nobody touches the till after the outage: the last sales of the night, a quiet café, a food truck with weak signal. No sale is lost: it stays in the till's own database.

## 3. Before this change
All in `apps/xorder-pos/apps/xorder_pos_cloud/lib/`.

| # | What happens | Where |
|---|---|---|
| G1 | A sale rung up offline is tried about 2 seconds later (at most every 20 seconds). If that fails, nothing brings the next timed try forward: only timed passes set the timer. If the last timed pass had gone well, that is up to **4 hours** away | `wiring.dart` `schedule()`; `CloudSync.nudge` drops the result of its pass |
| G2 | If the timed pass itself fails, the next is in **30 minutes**, even if the connection returns after one | `cloud_sync.dart` `SyncSchedule.retry` |
| G3 | One pass sends at most 25 sales and 25 records per later step. A full batch that all goes through counts as "everything sent", so sale 26 onward waits up to **4 hours** | `outbox_drain.dart` `passLimit`; `SyncOutcome.settled` |

What sends sooner today: another sale, shift or cash record, opening the start or lock screen, or pressing sync.

Evidence: G1 was seen on the elmenzlawy till on 2026-12-28. The till was getting answers to its table requests again while the 12.00 sale stayed queued for about two minutes, until a new action sent it. The four-hour limits in G1 and G3 come from reading the code, not from waiting.

## 4. Scope
In: automatic sending on cloud tills. Out: tills set to manual sync, the offline app, refused records (30-minute retry stays), paying a table while offline (XORD-105), the 4-hour rhythm when nothing is waiting.

## 5. Rules
- BR-1 While the platform cannot be reached, the till checks again after 15 s, 30 s, then every 60 s, each varied by up to 20% so tills do not all return at once.
- BR-2 A check is the small heartbeat only. Waiting records are sent once the platform answers it.
- BR-3 The result of every pass, whoever started it, decides when the next one runs.
- BR-4 If a batch was full and something in it was delivered, or was set aside for a person, the next batch follows after 20 s, until nothing is left.
- BR-5 A record the platform answered and refused for now keeps its 30-minute retry. This matters: after five such answers a shift's close stops waiting for that record (XORD-066), so faster retries could close the shift without its sales. Every pass the till starts by itself therefore skips records refused in the last 30 minutes. A new sale or "Sync now" still retries them at once, as today.
- BR-6 A rejected device keeps the 30-minute retry.
- BR-7 If the connection drops again while sending, the wait does not go back to 15 s; only a pass that finishes resets it.
- BR-8 Manual sync stays manual.

## 6. Acceptance criteria
- AC-1 Given a settled till and a lost connection, when a sale is made and its first try fails, then the next check is seconds away, not hours.
- AC-2 Given a waiting sale, when the platform answers again, then the sale is sent within about 75 seconds with nobody touching the till, and exists once on the platform. (Longer if a request is hanging: a connection attempt can take 10 s and an unanswered request 30 s.)
- AC-3 Given 60 waiting sales and a working platform, then all go out in three batches about 20 s apart.
- AC-4 Given a sale refused for now, then timed passes retry it after 30 minutes, and neither follow-up batches nor reconnect checks raise its refusal count before that. (A sale answered by a proxy error or a sign-in page while the platform was away was not refused: it goes on the first pass after the platform is back.)
- AC-5 Given a shift closed offline, then its sales, cash records and refunds reach the platform before its close.
- AC-6 Given a sign-in page or proxy error answering in place of the platform, then no sale is sent by the timed checks.
- AC-7 Given manual sync, then no check runs by itself.
- AC-8 Given nothing waiting and a working platform, then passes stay four hours apart.

## 7. Venues
Helps all four models, most of all food trucks. No table, address or venue type is assumed.

## 8. Decisions
2026-12-28, owner: build all of it. This changes the 27 Sep 2026 timing rule, but only while the platform is unreachable (BR-1) and after a full batch (BR-4).
