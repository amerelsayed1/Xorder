import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_cloud/data/cloud/cloud_sync.dart';

/// When the next sync pass runs.
///
/// Owner decision, 27 Sep 2026: four hours normally, thirty minutes until
/// everything is through. Amended 28 Dec 2026 (pos-reconnect-sync): a till
/// that cannot reach the platform looks again within a minute. The cost — a sale reaching the dashboard up to four
/// hours late — was named and accepted, and what buys it back is the retry.
/// So the claim worth holding is not the two numbers but the word "until":
/// a till with anything still queued must come back in half an hour and not in
/// four, and one nobody answered sooner than that.
void main() {
  SyncOutcome outcome({
    bool heartbeatOk = true,
    bool tokenRejected = false,
    int delivered = 0,
    int deferred = 0,
    int quarantined = 0,
    bool wentOffline = false,
    bool reached = true,
    bool moreWaiting = false,
    bool throttled = false,
    int rested = 0,
  }) => SyncOutcome(
    heartbeatOk: heartbeatOk,
    deviceTokenRejected: tokenRejected,
    platformReached: reached,
    drain: DrainReport(
      delivered: delivered,
      deferred: deferred,
      quarantined: quarantined,
      wentOffline: wentOffline,
      moreWaiting: moreWaiting,
      throttled: throttled,
      rested: rested,
    ),
  );

  group('everything is through', () {
    test('an empty queue and a live platform waits four hours', () {
      expect(SyncSchedule.after(outcome()), SyncSchedule.idle);
      expect(SyncSchedule.idle, const Duration(hours: 4));
    });

    test('so does a pass that delivered everything it had', () {
      expect(SyncSchedule.after(outcome(delivered: 12)), SyncSchedule.idle);
    });
  });

  group('something is still pending', () {
    test('a platform that stopped answering is tried again in seconds, then '
        'every minute', () {
      final gone = outcome(wentOffline: true, reached: false);
      expect(
        [for (var n = 1; n <= 5; n++) SyncSchedule.after(gone, failures: n)],
        const [
          Duration(seconds: 15),
          Duration(seconds: 30),
          Duration(seconds: 60),
          Duration(seconds: 60),
          Duration(seconds: 60),
        ],
      );
    });

    test('a heartbeat nobody answered is the same answer', () {
      // The drain can report a clean pass simply because it never ran.
      expect(
        SyncSchedule.after(outcome(heartbeatOk: false, reached: false)),
        const Duration(seconds: 15),
      );
    });

    test('a platform that answers with an error is there, and keeps the half '
        'hour', () {
      expect(SyncSchedule.after(outcome(heartbeatOk: false)), SyncSchedule.retry);
      expect(SyncSchedule.retry, const Duration(minutes: 30));
    });

    test('a full batch is followed after the floor, even with a refusal in it',
        () {
      expect(
        SyncSchedule.after(outcome(delivered: 25, moreWaiting: true)),
        const Duration(seconds: 20),
      );
      expect(
        SyncSchedule.after(
          outcome(delivered: 24, deferred: 1, moreWaiting: true),
        ),
        const Duration(seconds: 20),
      );
    });

    test('"too many requests" waits a minute, batch or not', () {
      expect(
        SyncSchedule.after(
          outcome(delivered: 25, moreWaiting: true, throttled: true),
        ),
        const Duration(seconds: 60),
      );
    });

    test('a refused record left to rest is still owed', () {
      expect(
        SyncSchedule.after(outcome(rested: 1)),
        const Duration(minutes: 5),
      );
      // One this very pass refused has its whole half hour ahead of it.
      expect(
        SyncSchedule.after(outcome(deferred: 1, rested: 1)),
        SyncSchedule.retry,
      );
    });

    test('the spread is a fifth either way', () {
      const minute = Duration(seconds: 60);
      expect(SyncSchedule.spread(minute, 0), const Duration(seconds: 48));
      expect(SyncSchedule.spread(minute, 0.5), minute);
      expect(SyncSchedule.spread(minute, 1), const Duration(seconds: 72));
    });

    test('money held for retry holds the till at the fast cadence', () {
      expect(SyncSchedule.after(outcome(deferred: 1)), SyncSchedule.retry);
    });

    test('a rejected device token comes back soon, so re-pairing is felt', () {
      expect(
        SyncSchedule.after(outcome(heartbeatOk: false, tokenRejected: true)),
        SyncSchedule.retry,
      );
    });
  });

  group('a nudge', () {
    // Before this, "automatic" meant one pass at launch and one every four
    // hours: a sale rung up at noon reached the dashboard at four, and a
    // cashier added on the dashboard could not sign in without a restart.
    final t0 = DateTime.utc(2026, 10, 16, 9);

    test('with no pass yet waits only the debounce', () {
      expect(
        SyncSchedule.nudgeAfter(lastPass: null, now: t0),
        SyncSchedule.nudgeDelay,
      );
    });

    test('long after the last pass waits only the debounce', () {
      expect(
        SyncSchedule.nudgeAfter(
          lastPass: t0.subtract(const Duration(minutes: 5)),
          now: t0,
        ),
        SyncSchedule.nudgeDelay,
      );
    });

    test('right after a pass waits out the floor, so a busy counter makes '
        'one pass per floor and not one per sale', () {
      expect(
        SyncSchedule.nudgeAfter(
          lastPass: t0.subtract(const Duration(seconds: 5)),
          now: t0,
        ),
        SyncSchedule.nudgeFloor - const Duration(seconds: 5),
      );
    });
  });

  test('a quarantined row does NOT hold the till at the fast cadence', () {
    // POS-BE-019: the record itself is at fault and retrying will never change
    // the answer. Letting one count as "not yet synced" would have a single bad
    // row polling the platform every half hour forever, on a till that is
    // otherwise completely in sync — and the person who has to fix it is not
    // reading a timer.
    expect(
      SyncSchedule.after(outcome(delivered: 3, quarantined: 1)),
      SyncSchedule.idle,
    );
  });
}
