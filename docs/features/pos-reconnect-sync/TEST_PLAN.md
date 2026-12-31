# Test plan: pos-reconnect-sync

Paths are in `apps/xorder-pos/apps/xorder_pos_cloud/test/data/`.

| Criterion | Proven by |
|---|---|
| AC-1, AC-2 | `cloud_sync_timer_test.dart`: a sale made offline goes up soon after the connection returns; live check |
| BR-1, BR-2, AC-6 | same file: 15 / 30 / 60 s steps, sign-in page sent nothing |
| BR-7 | same file: losing the platform again while sending |
| AC-3 | `outbox_drain_test.dart`: 60 sales in three batches; the 20 s gap in `cloud_sync_timer_test.dart` |
| AC-4 | `outbox_drain_test.dart`: refused sale rests, refused among 60 asked once, proxy error page is not a refusal |
| AC-5 | `shift_close_drain_test.dart`: a shift closed offline goes up sales first |
| BR-6 and other waits | `sync_schedule_test.dart` |
| AC-7, AC-8 | `cloud_sync_timer_test.dart` |
| 429 | `outbox_drain_test.dart`, `free_bill_drain_test.dart` |

For a person: the computer sleeping and waking, Windows, several real tills returning at once.
