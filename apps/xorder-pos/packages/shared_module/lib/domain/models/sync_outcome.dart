/// What a sync pass reports back to the till — data, not logs.
///
/// Shared by both apps (pos-split-apps, stage 3): the cloud app produces these
/// from its outbox drain and heartbeat; the shared shell consumes them
/// (`applySyncOutcome`, the sync pill, the held-sync counts). The producer
/// lives in `apps/xorder_pos_cloud`; the words it speaks live here so the
/// offline app never links the drain.
library;

/// What one drain pass did. The sync pill renders it.
class DrainReport {
  const DrainReport({
    this.delivered = 0,
    this.quarantined = 0,
    this.deferred = 0,
    this.wentOffline = false,
    this.moreWaiting = false,
    this.throttled = false,
    this.rested = 0,
  });

  final int delivered;
  final int quarantined;

  /// Held for retry — a refusal whose cure is time, not a person.
  final int deferred;

  /// True when the platform stopped answering mid-pass. The pass stops there:
  /// hammering a dead endpoint once per queued order helps nobody.
  final bool wentOffline;

  /// The pass took as many records as one pass may, delivered or held some of
  /// them, and there may be more behind them (pos-reconnect-sync).
  final bool moreWaiting;

  /// The platform answered "too many requests". The pass stops there and no
  /// record is blamed for it.
  final bool throttled;

  /// Records a timed pass left alone because the platform refused them a short
  /// while ago. Still owed.
  final int rested;

  int get attempted => delivered + quarantined + deferred;
}

/// What one sync pass — heartbeat, config refresh and drain — came to.
class SyncOutcome {
  const SyncOutcome({
    required this.drain,
    this.reseeded = false,
    this.deviceTokenRejected = false,
    this.heartbeatOk = false,
    this.logoChanged = false,
    this.behindPlatform = false,
    this.platformReached = true,
  });

  final DrainReport drain;

  /// The pass reached the platform: the heartbeat got a JSON answer and the
  /// drain did not lose the connection part-way (XORD-104).
  ///
  /// Any status counts — a 401 or a 422 is a platform that is there and saying
  /// something else, and the pill has its own words for a rejected terminal.
  /// A reply that is not JSON (a captive portal's page, a proxy's error) is
  /// not the platform, and does not count. True by default so an outcome built without asking
  /// (a test, a pass that never ran) does not call a till offline.
  ///
  /// What the sync pill's "offline" reads. Before this the pill's state was a
  /// prototype toggle nothing called, so a till with its cable out still said
  /// "synced · 0 queued" while every sale piled up behind it.
  final bool platformReached;

  /// The platform has a newer bundle — menu, staff and PINs, prices, tax —
  /// than this till holds, and the till could not apply it (XORD-098).
  ///
  /// Sticky across passes: set when a heartbeat names a newer version and the
  /// apply does not land, cleared only by a pass whose heartbeat finds the till
  /// caught up or whose apply lands. A pass that never heard the platform says
  /// nothing new about it, so it carries the last answer forward. Before this,
  /// a failed apply was swallowed and the pill still said "synced", so a PIN
  /// set on the dashboard never arrived and the cashier saw only "wrong PIN".
  ///
  /// Not part of [settled] on purpose: a bundle the till cannot apply fails the
  /// same way every time, and the reason quarantined rows stay out of it holds
  /// here too. A sale, the lock screen and "Sync now" still try again sooner.
  final bool behindPlatform;

  /// The platform answered the heartbeat. False when it could not be reached
  /// at all, which is the difference between "nothing to send" and "nobody
  /// listening" — the sync schedule needs to tell those apart.
  final bool heartbeatOk;

  /// Everything this till had to say has been said, and the platform was
  /// there to hear it.
  ///
  /// **Quarantined rows do not count against this.** A quarantined record is
  /// held for a person (POS-BE-019: the record itself is at fault, retrying
  /// will never change the answer), so letting one hold the till at the fast
  /// cadence would mean a single bad row polling the platform every half hour
  /// until somebody noticed — forever, on a till that is otherwise perfectly
  /// in sync.
  bool get settled =>
      heartbeatOk &&
      // A sign-in page answers 200 too, and is not the platform.
      platformReached &&
      !deviceTokenRejected &&
      !drain.wentOffline &&
      !drain.moreWaiting &&
      !drain.throttled &&
      drain.rested == 0 &&
      drain.deferred == 0;

  /// The platform's `config_version` moved past ours, so the bundle was
  /// re-fetched and re-seeded — catalog, staff, floor, money rules.
  final bool reseeded;

  /// The business logo stored on this till changed in this pass (XORD-021): a
  /// new picture was downloaded, or the platform's was removed.
  final bool logoChanged;

  /// `DEVICE_TOKEN_INVALID` came back. The queue is untouched — money is never
  /// discarded over a credential — but the till has to be re-paired, and the
  /// UI must say so rather than showing an eternally-stuck pill.
  final bool deviceTokenRejected;
}
