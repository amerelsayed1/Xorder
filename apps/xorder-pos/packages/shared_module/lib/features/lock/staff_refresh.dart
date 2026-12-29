import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/config/deployment.dart';
import '../../domain/models/shift.dart';

/// How often a username this till has never heard of may send it to the
/// platform for its staff (XORD-055).
///
/// Per till, not per username. Per username, somebody typing a different
/// wrong name each time — or a child at the counter — would sync the till on
/// every attempt; per till, the platform hears from this terminal about an
/// unknown name at most once a minute however many are typed. The four-hour
/// idle pass (`SyncSchedule.idle`) is untouched: this is an extra pass, only
/// when somebody is standing at the till with a name it does not know.
class StaffRefreshGate {
  StaffRefreshGate(this._clock);

  static const floor = Duration(minutes: 1);

  final DateTime Function() _clock;
  DateTime? _last;

  /// True, and the minute starts, when a pass may run now.
  bool tryAcquire() {
    final now = _clock();
    final last = _last;
    if (last != null && now.difference(last) < floor) return false;
    _last = now;
    return true;
  }
}

final staffRefreshGateProvider = Provider<StaffRefreshGate>(
  (ref) => StaffRefreshGate(() => ref.read(tillClockProvider)()),
);

/// How long a door waits for that pass before giving its answer anyway.
///
/// A dead network must not hold a cashier at a full PIN pad: past this, the
/// sign-in is refused as it always was and the pass finishes in the
/// background, where the next try can use what it brought.
const staffRefreshWait = Duration(seconds: 8);

/// Sign in by name and PIN; when the name is one this till does not know,
/// fetch the staff from the platform at once and try once more (XORD-055,
/// owner decision 2026-12-14).
///
/// A cashier added on the dashboard could not sign in on a running cloud till
/// until its next pass — up to four hours. The lock screen already nudged a
/// pass on arrival and on a wrong PIN, but a nudge is debounced and not
/// awaited, so the cashier's try was answered before it ran. Here the door
/// waits for the pass (up to [staffRefreshWait]) and asks again.
///
/// Only for a name nobody active on this till holds. A known name with a
/// wrong PIN is a wrong PIN, and keeps the existing nudge; syncing on every
/// one would let a stranger turn the PIN pad into a way of hammering the
/// platform. Gated by [StaffRefreshGate] as well.
///
/// Not on a till whose operator chose to sync by hand: a pass also drains
/// the sales queue, and [SyncPolicy.manual] is that operator's choice of when
/// money moves. Not on an offline till, which has no platform
/// ([cloudSyncProvider] is null): the answer there is exactly as before.
///
/// One answer either way — null for a wrong name and a wrong PIN alike — so
/// the retry tells nobody which usernames exist. The caller counts one
/// failure against its limiter, after this returns.
Future<PosStaff?> signInRefreshingStaff(
  WidgetRef ref, {
  required String username,
  required String pin,
}) async {
  final staff = await ref
      .read(sessionRepositoryProvider)
      .signInAs(username: username, pin: pin);
  if (staff != null) return staff;

  final sync = ref.read(cloudSyncProvider);
  if (sync == null) return null;
  if (ref.read(deploymentProvider).syncPolicy != SyncPolicy.automatic) {
    return null;
  }
  if (await _knownHere(ref, username)) return null;
  if (!ref.read(staffRefreshGateProvider).tryAcquire()) return null;

  try {
    await sync.run().timeout(staffRefreshWait);
  } on TimeoutException {
    // Asked again below all the same: this pass may have waited behind one
    // that already brought the staff.
  } on Object {
    // Failed: the refusal stands, as it did before this.
    return null;
  }
  return ref
      .read(sessionRepositoryProvider)
      .signInAs(username: username, pin: pin);
}

/// Whether somebody active on this till signs in as [username], compared as
/// `signInAs` compares it. A roster that cannot be read counts as known: a
/// till that cannot read its own staff table has a problem a pass will not
/// fix, and the platform is not asked to find out.
Future<bool> _knownHere(WidgetRef ref, String username) async {
  final wanted = username.trim().toLowerCase();
  if (wanted.isEmpty) return true;
  try {
    final staff = await ref
        .read(staffDirectoryRepositoryProvider)
        .all(includeInactive: false);
    return staff.any(
      (person) => person.username?.trim().toLowerCase() == wanted,
    );
  } on Object {
    return true;
  }
}
