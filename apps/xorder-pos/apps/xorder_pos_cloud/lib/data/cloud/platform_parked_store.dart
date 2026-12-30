import 'dart:async';

import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/discount.dart';
import 'package:shared_module/domain/models/table_sync_status.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/round_check_clearer.dart';
import 'package:shared_module/domain/repositories/table_mover.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:uuid/uuid.dart';

import 'platform_ops_queue.dart';
import 'platform_table_discounts.dart';

/// The four calls of POS-BE-034, as the store needs them. An interface so the
/// store is tested without a socket; [PosCloudTableChecks] is the real one.
abstract interface class TableChecksApi {
  Future<CloudReply> floor({String? etag});
  Future<CloudReply> check(int tableId);
  Future<CloudReply> ops(int tableId, Map<String, Object?> request);
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request);
}

/// POS-BE-038, apart from [TableChecksApi] so a fake of the four POS-BE-034
/// calls stays a fake without it: a store over an api that is not one of
/// these simply cannot clear a round.
abstract interface class RoundCheckApi {
  Future<CloudReply> checkRound(
    int tableId,
    int round,
    Map<String, Object?> request,
  );
}

/// POS-BE-040, apart for the same reason: an api that is not one of these
/// cannot move a table, and the order stays where it is.
abstract interface class TableMoveApi {
  Future<CloudReply> moveTable(int tableId, Map<String, Object?> request);
}

class PosCloudTableChecks
    implements TableChecksApi, RoundCheckApi, TableMoveApi {
  const PosCloudTableChecks(this._api);
  final PosCloudApi _api;

  @override
  Future<CloudReply> floor({String? etag}) => _api.tableFloor(etag: etag);

  @override
  Future<CloudReply> check(int tableId) => _api.tableCheck(tableId);

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) =>
      _api.tableOps(tableId, request);

  @override
  Future<CloudReply> voidTable(int tableId, Map<String, Object?> request) =>
      _api.voidTable(tableId, request);

  @override
  Future<CloudReply> checkRound(
    int tableId,
    int round,
    Map<String, Object?> request,
  ) => _api.checkTableRound(tableId, round, request);

  @override
  Future<CloudReply> moveTable(int tableId, Map<String, Object?> request) =>
      _api.moveTable(tableId, request);
}

/// Voiding a platform table could not be done now (the platform did not
/// answer, or refused): nothing was voided anywhere, the ticket stays.
class TableVoidFailed implements Exception {
  const TableVoidFailed(this.reason, {this.offline = false});
  final String reason;
  final bool offline;
  @override
  String toString() => offline
      ? 'the platform is not reachable; the table was not voided'
      : 'the platform refused the void ($reason)';
}

/// A table's check refused to take an edit the platform cannot represent — a
/// change to a line already sent, which is a void and goes another way.
class PlatformCheckUnsupported implements Exception {
  const PlatformCheckUnsupported(this.reason);
  final String reason;
  @override
  String toString() => 'PlatformCheckUnsupported($reason)';
}

/// The open tables of a cloud till, held by the platform (POS-BE-034, plan 22).
///
/// One check per table visit, shared with the waiter handhelds: a table seated
/// on a phone shows busy here, and the reverse. Tickets with no table (held
/// takeaways) are not table checks; they stay in [_local].
///
/// The version of a table's row is the platform's `check_version`, so the same
/// compare-and-swap the till already speaks (`ParkedTicketChanged`) maps onto
/// the platform's `409 CHECK_CHANGED`.
class PlatformParkedStore
    implements ParkedStore, TableSyncSource, RoundCheckClearer, TableMover {
  PlatformParkedStore({
    required TableChecksApi api,
    required ParkedStore local,
    required TaxConfig Function() taxConfig,
    required int? Function() actingUserId,
    required String currency,
    required int exponent,
    PendingOpsStore? queue,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _queue = queue ?? MemoryPendingOps(),
       _clock = clock ?? DateTime.now,
       _api = api,
       _local = local,
       _taxConfig = taxConfig,
       _actingUserId = actingUserId,
       _currency = currency,
       _exponent = exponent,
       _uuid = uuid ?? const Uuid();

  final TableChecksApi _api;
  final ParkedStore _local;
  final TaxConfig Function() _taxConfig;
  final int? Function() _actingUserId;
  final String _currency;
  final int _exponent;
  final Uuid _uuid;
  final PendingOpsStore _queue;
  final DateTime Function() _clock;

  // ----------------------------------------------------- the offline queue
  //
  // Offline, a table edit is kept as ops (each with its `client_op_id`) and
  // replayed on the next refresh once the platform answers: rounds only
  // append, so two devices' lines both survive; an op the platform refuses on
  // replay is dropped and counted, never retried forever.

  /// Table id → what this till did there that the platform has not seen yet.
  final Map<int, PendingTable> _pending = {};

  /// Table id → when its open visit began, as the platform's floor last said
  /// (`seated_at`, XORD-128). Only tables the floor gave one for.
  final Map<int, DateTime> _seatedAt = {};

  /// The version a queued table's row reported to the floor when its first edit
  /// was queued: what the floor will pass back as `expectedVersion`.
  final Map<int, int> _shown = {};

  /// After a replay moved a table's version on, the floor still holds the old
  /// one until its next read; this maps old → new so that save is not refused.
  ///
  /// Only for the visit it was made in: the platform counts versions from the
  /// start again for the next guests, whose bill must not be taken for an old
  /// copy of this one's (XORD-180).
  final Map<int, ({int from, int to, String? visit})> _alias = {};

  Future<void>? _loading;
  bool _offline = false;
  int _conflicts = 0;

  /// The tables whose refused edits make up [_conflicts], so the floor can
  /// say where to look, not only how many.
  final Set<String> _conflictTables = {};
  final _changes = StreamController<TableSyncStatus>.broadcast(sync: true);

  @override
  Stream<TableSyncStatus> get changes => _changes.stream;

  @override
  TableSyncStatus get current => TableSyncStatus(
    offline: _offline,
    // A discount the platform does not have yet is an edit it has not taken,
    // and the floor says so: a till against a platform that cannot take
    // discounts shows them waiting rather than pretending they landed.
    pendingTables: {..._pending.keys, ..._held.keys}.length,
    pendingOps:
        _pending.values.fold(0, (n, p) => n + p.ops.length) +
        _held.values.fold(0, (n, h) => n + h.discounts.length),
    conflicts: _conflicts,
    conflictTables: _conflictTables.toList(),
  );

  @override
  void dismissConflicts() {
    _conflicts = 0;
    _conflictTables.clear();
    _emit();
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(current);
  }

  void _setOffline(bool value) {
    if (_offline == value) return;
    _offline = value;
    _emit();
  }

  Future<void> _ensureLoaded() => _loading ??= _queue.read().then((saved) {
    for (final p in saved) {
      if (p.discounts.isNotEmpty) {
        _held.putIfAbsent(
          p.tableId,
          () => PendingTable(
            tableId: p.tableId,
            baseVersion: p.baseVersion,
            actingUserId: p.actingUserId,
            tableLabel: p.tableLabel,
            visitId: p.visitId,
            discounts: [...p.discounts],
            holdForSettle: p.holdForSettle,
          ),
        );
        p.discounts.clear();
      }
      // One file holds both: an entry with no rounds is only discounts.
      if (p.ops.isEmpty) continue;
      _pending.putIfAbsent(p.tableId, () => p);
      _shown.putIfAbsent(p.tableId, () => p.baseVersion);
      // A till restarted offline still knows what the platform had there.
      if (p.base case final base?) _known.putIfAbsent(p.tableId, () => base);
    }
    _emit();
  });

  Future<void> _persist() async {
    try {
      await _queue.write([
        for (final id in {..._pending.keys, ..._held.keys})
          if (_pending[id] ?? _held[id] case final p?)
            PendingTable(
              tableId: id,
              baseVersion: p.baseVersion,
              actingUserId: p.actingUserId,
              tableLabel: p.tableLabel,
              visitId: p.visitId,
              base: _pending[id]?.base,
              ops: _pending[id]?.ops,
              discounts: _held[id]?.discounts,
              holdForSettle: _held[id]?.holdForSettle ?? false,
            ),
      ]);
    } on Object {
      // Kept in memory; the next change tries the file again.
    }
  }

  String? _etag;
  ParkedFloor? _lastTables;

  /// The menu the floor was last read with ([_rememberTable]).
  Catalog? _catalog;

  /// Table id → the platform check as last read or written.
  final Map<int, Map<String, Object?>> _known = {};

  /// Tables whose queued edits a replay found to belong to a closed visit: the
  /// ticket the cashier holds for it is for guests who have gone.
  final Set<int> _visitClosed = {};

  /// Ticket id → the platform visit it is the check of, so an edit to the
  /// last guests' ticket never lands on the next guests' visit.
  final Map<String, int> _ticketVisit = {};

  /// One id per table visit, minted when this till first sees the table busy
  /// and dropped when it frees. It is the sale's `client_transaction_id`, so it
  /// must differ between two parties at the same table.
  final Map<int, String> _ids = {};

  /// Put every unsent line of [ticket] on the platform as a sent round, and
  /// return the check's new version: what paying straight from the sale screen
  /// needs, because the platform settles only a sent check. The version
  /// returned is the one to settle against.
  Future<int> sendAll(Ticket ticket, {int? expectedVersion}) {
    final sent = ticket.copyWith(
      lines: [
        for (final l in ticket.lines)
          l.stage == LineStage.draft
              ? l.copyWith(stage: LineStage.sent, roundNumber: ticket.roundsSent + 1)
              : l,
      ],
      roundsSent: ticket.lines.any((l) => l.stage == LineStage.draft)
          ? ticket.roundsSent + 1
          : ticket.roundsSent,
    );
    return save(sent, expectedVersion: expectedVersion);
  }

  /// Void [tableId] on the platform (POS-BE-034 amendment, plan 22 §9 B2/B3).
  ///
  /// Returns how many rounds the platform had — the rounds the kitchen really
  /// received — so the caller records waste for those and nothing else; null
  /// when the platform never had this table at all (everything on it was
  /// still queued here), and nothing was made.
  ///
  /// **Queued edits are taken out before the call** and dropped once the void
  /// lands: a queued `send` never reached the kitchen, and replaying it after a
  /// void would cook food that nobody owes for. If the void fails they are put
  /// back, so nothing is lost. Offline, the void is refused, as settle is.
  /// A 409 (`CHECK_CHANGED`, `ALREADY_CLOSED`) throws [ParkedTicketChanged],
  /// and so does an [expectedVersion] older than the check last read: food the
  /// cashier never saw on the bill must not be voided with it (XORD-180).
  Future<int?> voidTable(
    int tableId, {
    required String reason,
    required int actingUserId,
    required String clientOpId,
    int? expectedVersion,
  }) async {
    await _ensureLoaded();
    // This void already landed (the till's own write after it failed, and
    // the cashier tried again): answer as before rather than "not known".
    if (_voided.containsKey(clientOpId)) return _voided[clientOpId];
    if (expectedVersion == outdatedVersion ||
        !_pending.containsKey(tableId) &&
            _isOlder(tableId, expectedVersion, _known[tableId])) {
      throw ParkedTicketChanged(tableId);
    }
    var known = _known[tableId];
    final held = _pending.remove(tableId);
    final shown = _shown.remove(tableId);

    void restore() {
      if (held != null) _pending[tableId] = held;
      if (shown != null) _shown[tableId] = shown;
    }

    if (known == null && held == null) {
      throw const TableVoidFailed('the table is not known here');
    }

    // Only the platform can say what it has when this till cannot: a request
    // whose answer was lost may have seated the table and sent a round, and a
    // queue made against a platform visit means the kitchen has that visit's
    // rounds even if this till restarted and forgot the check. Offline, that
    // is a refusal, never "nothing was there".
    final uncertain = held?.ops.any((o) => o['_sent'] == true) ?? false;
    final onPlatform =
        known != null || held!.visitId != null || held.baseVersion > 0;
    var fetched = false;
    if (uncertain || (known == null && onPlatform)) {
      final CloudReply now;
      try {
        now = await _api.check(tableId);
      } on Object {
        restore();
        rethrow;
      }
      if (now.offline) {
        restore();
        _setOffline(true);
        throw const TableVoidFailed('offline', offline: true);
      }
      if (!now.ok || !now.parsed) {
        restore();
        throw TableVoidFailed('${now.status} ${now.code}');
      }
      known = now.body;
      _known[tableId] = known;
      fetched = true;
    }

    // The visit being voided is the one the cashier's ticket was read from (or
    // the queue was made on), never whatever the table holds now: closed and
    // seated again, or closed and empty, is a check changed elsewhere, so the
    // next guests are not voided and nothing is said to be voided that was not.
    final meant = _ticketVisit[clientOpId] ?? held?.visitId;
    if (meant != null &&
        known != null &&
        known.containsKey('visit_id') &&
        known['visit_id'] != meant) {
      restore();
      _etag = null;
      throw ParkedTicketChanged(tableId);
    }

    // Never on the platform: the queued edits were all there was.
    if (known == null ||
        (meant == null &&
            fetched &&
            known['visit_id'] == null &&
            (known['version'] ?? 0) == 0)) {
      forget(tableId);
      _alias.remove(tableId);
      _voided[clientOpId] = null;
      await _persist();
      _emit();
      return null;
    }

    final CloudReply reply;
    try {
      reply = await _api.voidTable(tableId, {
        'client_op_id': clientOpId,
        // After a fresh read, that is the check being voided; otherwise the
        // one this till last showed, so a round added unseen is a 409.
        'base_version': fetched
            ? (known['version'] as int?) ?? 0
            : held?.baseVersion ?? (known['version'] as int?) ?? 0,
        'visit_id': ?(meant ?? known['visit_id'] as int?),
        'acting_user_id': actingUserId,
        'reason': reason,
      });
    } on Object {
      restore();
      rethrow;
    }
    if (reply.offline) {
      restore();
      _setOffline(true);
      throw const TableVoidFailed('offline', offline: true);
    }
    _setOffline(false);
    if (reply.status == 409) {
      restore();
      final current = reply.body['check'];
      if (current is Map) {
        _known[tableId] = current.cast<String, Object?>();
      } else {
        _known.remove(tableId);
      }
      _etag = null;
      throw ParkedTicketChanged(tableId);
    }
    if (!reply.ok || !reply.parsed) {
      restore();
      throw TableVoidFailed('${reply.status} ${reply.code}');
    }

    final rounds = (known['rounds_sent'] as int?) ?? 0;
    forget(tableId);
    _alias.remove(tableId);
    _voided[clientOpId] = rounds;
    await _persist();
    _emit();
    return rounds;
  }

  /// How many tables this till has moved. A floor asked for before a move
  /// has the check on its old table: read into the maps, it would undo what
  /// the move just wrote there.
  int _moves = 0;

  void _sameSince(int moves) {
    if (_moves != moves) throw StateError('a table moved during this read');
  }

  /// Visit and destination → the `client_op_id` of a move whose outcome this
  /// till never learned, so asking again cannot be a second move.
  final Map<String, String> _moveIds = {};

  /// Seat [ticket]'s check at [toTableId] on the platform (XORD-160).
  ///
  /// Nothing is queued: a move that waited could land on a table somebody has
  /// sat at since. Whatever this till still holds for the table goes first,
  /// and while that cannot land the table does not move.
  @override
  Future<int> moveTable(
    Ticket ticket,
    int toTableId, {
    int? expectedVersion,
  }) async {
    final from = ticket.tableId!;
    await _ensureLoaded();
    final Object api = _api;
    if (api is! TableMoveApi) {
      throw const TableMoveFailed(TableMove.refused, 'unsupported');
    }
    final actor = _actingUserId();
    if (actor == null) {
      throw const TableMoveFailed(TableMove.refused, 'no signed-in staff');
    }
    if (expectedVersion == outdatedVersion) throw ParkedTicketChanged(from);

    final conflicts = _conflicts;
    if (_pending.containsKey(from)) await _flush(from);
    if (_visitClosed.remove(from)) throw ParkedTicketChanged(from);
    if (_held.containsKey(from) && !_pending.containsKey(from)) {
      await _landDiscounts(from);
    }
    if (_pending.containsKey(from) || _held.containsKey(from)) {
      throw TableMoveFailed(
        _offline ? TableMove.offline : TableMove.refused,
        'edits waiting',
      );
    }

    // Something on the bill was refused just now: the cashier has to see the
    // bill as the platform holds it before it goes anywhere.
    if (_conflicts != conflicts) throw ParkedTicketChanged(from);

    final known = _known[from];
    final visit = known?['visit_id'];
    if (known == null || visit is! int) {
      throw const TableMoveFailed(TableMove.refused, 'no open check');
    }
    if ((_ticketVisit[ticket.id] ?? visit) != visit ||
        _isOlder(from, expectedVersion, known)) {
      throw ParkedTicketChanged(from);
    }

    final attempt = '$visit|$toTableId';
    final request = {
      'client_op_id': _moveIds.putIfAbsent(attempt, _uuid.v4),
      'to_table_id': toTableId,
      'base_version': (known['version'] as int?) ?? 0,
      'visit_id': visit,
      'acting_user_id': actor,
    };
    bool unsure(CloudReply r) =>
        r.offline ? r.maybeDelivered : (r.status ?? 0) >= 500 || r.ok && !r.parsed;
    var reply = await api.moveTable(from, request);
    // It may have moved with the answer lost: asked once more under the same
    // id, which the platform answers without moving anything again.
    final lost = unsure(reply);
    if (lost) reply = await api.moveTable(from, request);
    _setOffline(reply.offline);
    if (reply.offline || unsure(reply)) {
      _etag = null;
      throw TableMoveFailed(
        lost || unsure(reply) ? TableMove.unknown : TableMove.offline,
      );
    }
    _moveIds.remove(attempt);
    if (reply.status == 409) {
      _etag = null;
      if (reply.body['code'] == 'TABLE_TAKEN') {
        throw const TableMoveFailed(TableMove.taken);
      }
      if (reply.body['check'] case final Map current) {
        _known[from] = current.cast<String, Object?>();
      }
      throw ParkedTicketChanged(from);
    }
    if (!reply.ok || !reply.parsed || reply.body['table_id'] != toTableId) {
      throw TableMoveFailed(TableMove.refused, '${reply.status} ${reply.code}');
    }
    // It moved the first time, and has gone from there since.
    if (reply.body['visit_id'] != visit) throw ParkedTicketChanged(from);

    _moves++;
    final seatedAt = _seatedAt.remove(from);
    final agreed = {
      for (final MapEntry(:key, :value) in _agreed.entries)
        if (key.startsWith('$from|$visit|'))
          '$toTableId${key.substring('$from'.length)}': value,
    };
    forget(from);
    _agreed.addAll(agreed);
    _alias.remove(toTableId);
    _visitClosed.remove(toTableId);
    _ids[toTableId] = ticket.id;
    _ticketVisit[ticket.id] = visit;
    _known[toTableId] = reply.body;
    if (seatedAt != null) _seatedAt[toTableId] = seatedAt;
    _rememberTable(toTableId);
    _emit();
    return (reply.body['version'] as int?) ?? 0;
  }

  /// Voids that landed this session: visit id → the platform's round count.
  /// In memory only; a restart loses it, and the platform answers a retried
  /// void as `duplicate` anyway.
  final Map<String, int?> _voided = {};

  /// This till has paid the table: forget the visit.
  ///
  /// Its unlanded discounts go too — the visit they were for is closed —
  /// unless a free bill's settle is waiting for them ([keepDiscountsForSettle]).
  void forget(int tableId) {
    _ids.remove(tableId);
    _known.remove(tableId);
    _alias.remove(tableId);
    // A new floor, not an edit of this one: the screens hold the same maps.
    if (_lastTables case final seen?) {
      _lastTables = ParkedFloor(
        onTables: {...seen.onTables}..remove(tableId),
        versions: {...seen.versions}..remove(tableId),
      );
    }
    _etag = null;
    _forgetDiscounts(tableId);
  }

  void _forgetDiscounts(int tableId, {bool evenForSettle = false}) {
    _agreed.removeWhere((key, _) => key.startsWith('$tableId|'));
    final held = _held[tableId];
    if (held == null || (held.holdForSettle && !evenForSettle)) return;
    _held.remove(tableId);
    unawaited(_persist());
    _emit();
  }

  @override
  Future<ParkedFloor> load(Catalog catalog) async {
    try {
      return await refresh(catalog);
    } on Object {
      return _local.load(catalog);
    }
  }

  @override
  Future<ParkedFloor> refresh(Catalog catalog) async {
    _catalog = catalog;
    await _ensureLoaded();
    final local = await _local.refresh(catalog);
    await _flushAll();
    final moves = _moves;
    final reply = await _api.floor(etag: _etag);
    _sameSince(moves);

    if (reply.offline) {
      // Nothing answered: show the last tables seen, plus what was done here.
      _setOffline(true);
      final seen = _lastTables ?? ParkedFloor(onTables: {}, versions: {});
      return _merge(_overlay(_repriced(seen), catalog), local);
    }
    _setOffline(false);

    if (reply.status == 304 && _lastTables != null) {
      return _merge(_overlay(_repriced(_lastTables!), catalog), local);
    }
    if (!reply.ok || !reply.parsed) {
      throw StateError('floor unavailable (${reply.status})');
    }

    final tables = (reply.body['tables'] as List? ?? const [])
        .whereType<Map>()
        .map((t) => t.cast<String, Object?>())
        .toList();

    final onTables = <int, Ticket>{};
    final versions = <int, int>{};
    for (final t in tables) {
      final id = t['id'] as int;
      // When the open visit began (XORD-128, POS-BE-034 amendment
      // 2026-12-15): the floor's seated timer. Read off every 200, so a
      // platform that stops sending it, or a table seated again, never keeps
      // a stale start; a 304 keeps the last one, which is still true.
      // Absent (an older platform) or unreadable is no timer — never one
      // started by this till's own clock, which would say the party sat
      // down when this till first looked.
      final seatedAt = switch (t['seated_at']) {
        final String raw => DateTime.tryParse(raw)?.toUtc(),
        _ => null,
      };
      if (seatedAt == null) {
        _seatedAt.remove(id);
      } else {
        _seatedAt[id] = seatedAt;
      }
      if ((t['state'] ?? 'free') == 'free') {
        _known.remove(id);
        _ids.remove(id);
        // Free on the platform: whatever visit the discounts were for has
        // closed, a held free bill's included (its settle can only 409 now).
        // Not while this till still has the table's rounds queued: a table
        // seated here whose replay is waiting reads free until it lands.
        if (!_pending.containsKey(id)) {
          _forgetDiscounts(id, evenForSettle: true);
        }
        continue;
      }
      final version = (t['version'] as int?) ?? 0;
      var check = _known[id];
      if (check == null ||
          (check['version'] as int?) != version ||
          (t.containsKey('visit_id') && check['visit_id'] != t['visit_id']) ||
          // POS-BE-038: flagging or clearing a diner round moves no version
          // (another till or a waiter may have cleared it), so the count on
          // the floor is what says this check is out of date.
          ((t['rounds_to_check'] as int?) ?? 0) !=
              RoundToCheck.listFrom(check['rounds_to_check']).length) {
        final fetched = await _api.check(id);
        _sameSince(moves);
        if (!fetched.ok || !fetched.parsed) {
          throw StateError('check $id unavailable (${fetched.status})');
        }
        check = fetched.body;
        _known[id] = check;
      }
      final ticket = _ticketFrom(check, catalog);
      if (ticket == null) continue;
      onTables[id] = ticket;
      versions[id] = (check['version'] as int?) ?? version;
    }

    _etag = reply.etag ?? _etag;
    final floor = ParkedFloor(onTables: onTables, versions: versions);
    _lastTables = floor;
    return _merge(_overlay(floor, catalog), local);
  }

  /// [floor]'s tables priced with the tax settings the till holds **now**.
  ///
  /// XORD-151: a table's ticket carries the settings of the read that built
  /// it, and an unchanged floor (304) or an outage serves the last tables seen
  /// without building them again. The first read after sign-in can run before
  /// the platform's settings have loaded, so every table kept the device
  /// default (12% service, 14% VAT on top) while the platform charged VAT
  /// included, and refused the payment as `payment_total`.
  ParkedFloor _repriced(ParkedFloor floor) {
    final now = _taxConfig();
    if (floor.onTables.values.every((t) => t.taxConfig == now)) return floor;
    return ParkedFloor(
      onTables: {
        for (final MapEntry(:key, :value) in floor.onTables.entries)
          key: value.copyWith(taxConfig: now),
      },
      held: floor.held,
      versions: floor.versions,
      heldVersions: floor.heldVersions,
    );
  }

  /// The platform's floor with this till's queued edits shown on top.
  ParkedFloor _overlay(ParkedFloor floor, Catalog catalog) {
    if (_pending.isEmpty && _held.isEmpty) return floor;
    final on = {...floor.onTables};
    final versions = {...floor.versions};
    // A table whose only unlanded edits are discounts: its check is the
    // platform's, read again so the discounts held here are laid on it.
    for (final id in _held.keys) {
      if (_pending.containsKey(id) || !on.containsKey(id)) continue;
      final check = _known[id];
      final ticket = check == null ? null : _ticketFrom(check, catalog);
      if (ticket != null) on[id] = ticket;
    }
    for (final p in _pending.values) {
      final view = _view(p.tableId);
      final ticket = view == null ? null : _ticketFrom(view, catalog);
      if (ticket == null) {
        on.remove(p.tableId);
        versions.remove(p.tableId);
      } else {
        on[p.tableId] = ticket;
        versions[p.tableId] = _shown[p.tableId] ?? p.baseVersion;
      }
    }
    return ParkedFloor(onTables: on, versions: versions);
  }

  /// Platform tables, plus this till's own held (table-less) tickets.
  ParkedFloor _merge(ParkedFloor tables, ParkedFloor local) => ParkedFloor(
    onTables: tables.onTables,
    versions: tables.versions,
    held: local.held,
    heldVersions: local.heldVersions,
  );

  @override
  Future<int> save(Ticket ticket, {int? expectedVersion}) async {
    final tableId = ticket.tableId;
    if (tableId == null) {
      return _local.save(ticket, expectedVersion: expectedVersion);
    }
    await _ensureLoaded();
    final actor = _actingUserId();
    if (actor == null) throw StateError('no signed-in staff to act as');

    if (expectedVersion == outdatedVersion) throw ParkedTicketChanged(tableId);

    // A ticket this till started carries its own id; it stays the visit's id.
    _ids.putIfAbsent(tableId, () => ticket.id);

    // What the platform will be told first: earlier offline edits, in order.
    if (_pending.containsKey(tableId)) await _flush(tableId);
    if (_visitClosed.remove(tableId)) throw ParkedTicketChanged(tableId);

    final expected = _current(tableId, expectedVersion);

    final known = _view(tableId);
    final meant = _ticketVisit[ticket.id];
    if (meant != null && known?['visit_id'] != meant) {
      // Closed (and maybe seated again) since this ticket was read.
      throw ParkedTicketChanged(tableId);
    }
    // An older copy than the check this till last read (XORD-180). Said before
    // the differences are worked out: they would be the other device's items,
    // taken back off as though this cashier had removed them. Not while edits
    // are queued, whose versions are this till's own.
    if (!_pending.containsKey(tableId) &&
        _isOlder(tableId, expectedVersion, known)) {
      throw ParkedTicketChanged(tableId);
    }
    // Ids are minted once, here: a request whose answer was lost on the way
    // back may have been applied, and its replay must be seen as a duplicate.
    final ops = [
      for (final op in _diff(ticket, known))
        {'client_op_id': _uuid.v4(), ...op},
    ];
    final base = expected ?? (known?['version'] as int?) ?? 0;
    // What this save makes of the version is this till's own doing: a ticket
    // still at the one before it — a payment whose settle then failed — is
    // not out of date for it.
    Future<int> moved(Future<int> save) async {
      final version = await save;
      if (expectedVersion != null && version != expectedVersion) {
        _alias[tableId] = (
          from: expectedVersion,
          to: version,
          visit: _ids[tableId],
        );
      }
      _rememberTable(tableId);
      return version;
    }

    if (ops.isEmpty) return moved(_syncDiscounts(ticket, tableId, base));

    // Earlier edits are still waiting (offline, or not yet replayable): this
    // one joins them, so the platform sees them in the order they were made.
    if (_pending.containsKey(tableId)) {
      final shown = await _enqueue(tableId, ops, base, actor, ticket.tableLabel);
      await _planDiscounts(ticket, tableId);
      return shown;
    }

    final reply = await _api.ops(tableId, {
      'base_version': base,
      'visit_id': ?(meant ?? known?['visit_id'] as int?),
      'acting_user_id': actor,
      'ops': [for (final op in ops) _wire(op)],
    });
    if (reply.offline) {
      _setOffline(true);
      // If only its answer was lost, the platform may have it already.
      final shown = await _enqueue(
        tableId,
        ops,
        base,
        actor,
        ticket.tableLabel,
        uncertain: reply.maybeDelivered,
      );
      await _planDiscounts(ticket, tableId);
      return shown;
    }
    _setOffline(false);
    if (reply.status == 409 &&
        (reply.body['code'] == 'CHECK_CHANGED' ||
            reply.body['code'] == 'VISIT_CLOSED')) {
      final current = reply.body['check'];
      if (current is Map) {
        _known[tableId] = current.cast<String, Object?>();
        _rememberTable(tableId);
      }
      throw ParkedTicketChanged(tableId);
    }
    if (!reply.ok || !reply.parsed) {
      throw StateError('ops refused (${reply.status} ${reply.code})');
    }
    _known[tableId] = reply.body;
    if (reply.body['visit_id'] case final int visit) {
      _ticketVisit[ticket.id] = visit;
    }
    _etag = null; // the floor changed under us; re-read it next tick
    // The rounds first, then what comes off them: a line rung up in this
    // save has a platform key only now, and a bill discount needs a sent
    // round (`nothing_sent`) — the platform refuses `[add, order_discount,
    // send]` whole. Their own request, too: a batch is all or none, and a
    // discount an older platform does not know must not take the round down.
    return moved(
      _syncDiscounts(ticket, tableId, (reply.body['version'] as int?) ?? 0),
    );
  }

  /// [version] after what this till itself has done to the table since.
  int? _current(int tableId, int? version) {
    final alias = _alias[tableId];
    return alias != null &&
            alias.from == version &&
            alias.visit == _ids[tableId]
        ? alias.to
        : version;
  }

  /// Whether a ticket at [version] is an older copy than [check].
  bool _isOlder(int tableId, int? version, Map<String, Object?>? check) {
    final mine = _current(tableId, version);
    final seen = check?['version'] as int?;
    return mine != null && seen != null && mine != seen;
  }

  /// Put what the platform just answered about [tableId] on the floor an
  /// outage falls back to. Without it the till would show the table as it was
  /// before its own save, and the open bill would follow it back (XORD-180).
  void _rememberTable(int tableId) {
    final catalog = _catalog;
    final seen = _lastTables;
    final check = _known[tableId];
    if (catalog == null || seen == null || check == null) return;
    final ticket = _ticketFrom(check, catalog);
    _lastTables = ParkedFloor(
      onTables: {...seen.onTables, tableId: ?ticket}
        ..removeWhere((id, _) => id == tableId && ticket == null),
      versions: {
        ...seen.versions,
        tableId: (check['version'] as int?) ?? seen.versions[tableId] ?? 0,
      }..removeWhere((id, _) => id == tableId && ticket == null),
    );
  }

  /// Keep [ops] to replay later, folding edits to a line that exists only in
  /// the queue into its own `add` (a line the platform has never seen has no
  /// key to send an edit against).
  ///
  /// [uncertain]: [ops] were sent and the answer was lost, so the platform may
  /// already have them. They are replayed with the same `client_op_id`s (a
  /// duplicate is harmless), and a later edit to one of their lines is kept
  /// as its own op instead of being folded in — the platform would answer the
  /// replayed `add` as a duplicate and never see the folded change.
  Future<int> _enqueue(
    int tableId,
    List<Map<String, Object?>> ops,
    int base,
    int actor,
    String? label, {
    bool uncertain = false,
  }) async {
    final known = _known[tableId];
    final p = _pending.putIfAbsent(
      tableId,
      () => PendingTable(
        tableId: tableId,
        baseVersion: base,
        actingUserId: actor,
        tableLabel: label ?? known?['table_label'] as String?,
        visitId: known?['visit_id'] as int?,
        base: known == null ? null : {...known},
      ),
    );
    _shown.putIfAbsent(tableId, () => base);
    for (final raw in ops) {
      final op = {...raw, '_actor': actor, if (uncertain) '_sent': true};
      final line = op['line'];
      if (line is String && line.startsWith('local:')) {
        final id = line.substring('local:'.length);
        final at = p.ops.indexWhere(
          (o) => o['client_op_id'] == id && o['op'] == 'add',
        );
        if (at < 0) continue;
        if (p.ops[at]['_sent'] == true) {
          // Its add may already be on the platform: kept as its own edit and
          // pointed at the platform's line once that add is confirmed.
          p.ops.add(op);
          continue;
        }
        if (op['op'] == 'remove') {
          p.ops.removeAt(at);
        } else if (op['op'] == 'qty') {
          final qty = (p.ops[at]['qty'] as int) + (op['delta'] as int);
          if (qty <= 0) {
            p.ops.removeAt(at);
          } else {
            p.ops[at] = {...p.ops[at], 'qty': qty};
          }
        }
        continue;
      }
      if (op['op'] == 'guests') {
        p.ops.removeWhere((o) => o['op'] == 'guests' && o['_sent'] != true);
      }
      p.ops.add(op);
    }
    if (p.ops.isEmpty) {
      _pending.remove(tableId);
      _shown.remove(tableId);
    }
    await _persist();
    _emit();
    return _shown[tableId] ?? base;
  }

  Future<void> _flushAll() async {
    for (final id in _pending.keys.toList()) {
      // One table that must wait (a refusal that may lift) does not hold up
      // the others; only the platform not answering at all stops the round.
      if (!await _flush(id) && _offline) break;
    }
    // Discounts after every table's rounds, so each lands on lines the
    // platform has. Not while a platform that cannot take them is resting
    // ([discountRetryAfter]); a cashier's own save still tries at once.
    final resting =
        _discountsRefusedAt != null &&
        _clock().difference(_discountsRefusedAt!) < discountRetryAfter;
    for (final id in _held.keys.toList()) {
      if (_offline || resting) break;
      final held = _held[id];
      if (held == null || held.holdForSettle || _pending.containsKey(id)) {
        continue;
      }
      await _landDiscounts(id);
    }
  }

  /// Most ops one request may carry (`ops` is `max:50` on the platform).
  static const maxOpsPerRequest = 50;

  /// Replay one table's queue. True when it is settled one way or the other
  /// (applied, or dropped as refused); false when it must wait.
  ///
  /// Sent in order, in requests of at most [maxOpsPerRequest] ops, each one
  /// person's and each either all ops whose answer was once lost or none: a
  /// request is applied whole or refused whole. A refused request is retried
  /// op by op, so one edit the platform will never take costs that edit
  /// alone, not the table's other rounds. Edits made on a visit that has
  /// since closed are never replayed onto the next one.
  Future<bool> _flush(int tableId) async {
    final p = _pending[tableId];
    if (p == null) return true;
    var single = false;
    var rebases = 0;
    var closed = false;
    var foreign = false;
    while (p.ops.isNotEmpty) {
      final batch = _nextBatch(p, single: single);
      final reply = await _api.ops(tableId, {
        'base_version': p.baseVersion,
        'visit_id': ?p.visitId,
        'acting_user_id': p.actorOf(batch.first),
        'ops': [for (final op in batch) _wire(op)],
      });
      if (reply.offline) {
        _setOffline(true);
        // The replay itself may have landed with its answer lost (XORD-069).
        // Marked as [_enqueue] marks a first send whose answer was lost, so
        // an edit made before the next replay stays its own op instead of
        // being folded into an `add` the platform will answer `duplicate`
        // and never read again. Leaving them unmarked was the bug: only the
        // first send was covered, not the replay.
        if (reply.maybeDelivered) {
          for (var i = 0; i < batch.length; i++) {
            p.ops[i] = {...p.ops[i], '_sent': true};
          }
        }
        await _persist();
        return false;
      }
      _setOffline(false);

      final code = reply.body['code'];
      final current = reply.body['check'];
      if (reply.status == 409 &&
          (code == 'VISIT_CLOSED' ||
              (code == 'CHECK_CHANGED' &&
                  current is Map &&
                  _visitGone(p, current.cast<String, Object?>())))) {
        // Settled or voided elsewhere: these edits belonged to guests who
        // have gone. Dropped, and the cashier is told which table.
        _refuse(p, p.ops.length);
        if (current is Map) {
          _known[tableId] = current.cast<String, Object?>();
        } else {
          _known.remove(tableId);
        }
        _visitClosed.add(tableId);
        closed = true;
        break;
      }
      if (reply.status == 409 && code == 'CHECK_CHANGED') {
        // Another device edited the table meanwhile. This till's ops append,
        // so they apply on the newer check: rebase onto it and send again.
        if (current is! Map || ++rebases > 3) {
          await _persist();
          return false;
        }
        // The bill on screen has not seen that edit, so its version must not
        // be carried on to the newer check (XORD-180). The next read settles
        // which it was: the same bill, or one to show the cashier.
        foreign = true;
        final check = current.cast<String, Object?>();
        _known[tableId] = check;
        p.baseVersion = (check['version'] as int?) ?? p.baseVersion;
        p.visitId ??= check['visit_id'] as int?;
        continue;
      }
      if (reply.ok && reply.parsed) {
        rebases = 0;
        _known[tableId] = reply.body;
        p.baseVersion = (reply.body['version'] as int?) ?? p.baseVersion;
        p.visitId = (reply.body['visit_id'] as int?) ?? p.visitId;
        p.ops.removeRange(0, batch.length);
        if (batch.first['_sent'] == true) _resolve(p, batch);
        _etag = null;
        await _persist();
        continue;
      }
      if (_retryable(reply)) {
        await _persist();
        return false;
      }
      if (!single && batch.length > 1) {
        // Which op was it? Ask again one at a time.
        single = true;
        continue;
      }
      // The platform will never take this one (a line another device
      // removed, an item taken off the menu): drop it and what depended on it.
      p.ops.removeAt(0);
      _refuse(p, 1 + _dropDependents(p, batch.first));
    }

    final shown = _shown[tableId];
    if (shown != null && !closed && !foreign) {
      _alias[tableId] = (
        from: shown,
        to: p.baseVersion,
        visit: _ids[tableId],
      );
    }
    if (!closed) _rememberTable(tableId);
    _etag = null;
    _clear(tableId);
    await _persist();
    _emit();
    return true;
  }

  /// The leading ops of [p] one request can carry: one person's, at most
  /// [maxOpsPerRequest], and never mixing ops whose answer was lost with ops
  /// never sent (the second may need the first's line keys).
  List<Map<String, Object?>> _nextBatch(
    PendingTable p, {
    required bool single,
  }) {
    final first = p.ops.first;
    if (single) return [first];
    final actor = p.actorOf(first);
    final sent = first['_sent'] == true;
    final batch = <Map<String, Object?>>[];
    for (final op in p.ops) {
      if (batch.length == maxOpsPerRequest ||
          p.actorOf(op) != actor ||
          (op['_sent'] == true) != sent ||
          _refersToLocal(op)) {
        break;
      }
      batch.add(op);
    }
    // An edit to a line still only known here goes alone, after [_resolve]
    // has given it the platform's key.
    return batch.isEmpty ? [first] : batch;
  }

  bool _refersToLocal(Map<String, Object?> op) =>
      (op['line'] as String?)?.startsWith('local:') ?? false;

  /// After ops whose answer was lost are confirmed on the platform (applied or
  /// duplicate, it is the same now), point the queued edits to their lines at
  /// the platform's keys. A remove becomes "take back what this till added",
  /// since the platform merges identical lines from other devices into one.
  void _resolve(PendingTable p, List<Map<String, Object?>> confirmed) {
    final drafts = [
      for (final l in _lines(_known[p.tableId]))
        if (l['stage'] == 'draft') l,
    ];
    for (final add in confirmed.where((o) => o['op'] == 'add')) {
      final local = 'local:${add['client_op_id']}';
      final mods =
          ((add['modifier_ids'] as List?) ?? const []).cast<int>().toList()
            ..sort();
      final match = drafts.where((l) {
        final theirs =
            ((l['modifier_ids'] as List?) ?? const []).cast<int>().toList()
              ..sort();
        return _keyOfRaw(l) == _keyOfRaw(add) &&
            theirs.join(',') == mods.join(',') &&
            (l['note'] as String?) == (add['note'] as String?);
      }).firstOrNull;
      var mine = add['qty'] as int? ?? 0;
      for (var i = 0; i < p.ops.length; i++) {
        final op = p.ops[i];
        if (op['line'] != local) continue;
        if (match == null) {
          // Sent to the kitchen by another device meanwhile, or removed
          // there: an edit to a draft that is no longer one.
          p.ops.removeAt(i--);
          _refuse(p, 1);
          continue;
        }
        final delta = op['op'] == 'remove' ? -mine : (op['delta'] as int? ?? 0);
        mine += delta;
        p.ops[i] = {...op, 'op': 'qty', 'line': match['key'], 'delta': delta};
      }
    }
  }

  /// Drop the queued edits that only make sense after [op] (edits to the
  /// line it added). Returns how many.
  int _dropDependents(PendingTable p, Map<String, Object?> op) {
    if (op['op'] != 'add') return 0;
    final local = 'local:${op['client_op_id']}';
    final before = p.ops.length;
    p.ops.removeWhere((o) => o['line'] == local);
    return before - p.ops.length;
  }

  void _refuse(PendingTable p, int count) {
    if (count <= 0) return;
    _conflicts += count;
    _conflictTables.add(
      p.tableLabel ??
          (_known[p.tableId]?['table_label'] as String?) ??
          '#${p.tableId}',
    );
  }

  /// The platform's [current] check is not the visit [p]'s edits were made
  /// on: it closed (and maybe the table was seated again). A platform from
  /// before `visit_id` answers a closed visit with version 0.
  bool _visitGone(PendingTable p, Map<String, Object?> current) {
    final visit = p.visitId;
    if (visit != null && current.containsKey('visit_id')) {
      return current['visit_id'] != visit;
    }
    return p.baseVersion > 0 && ((current['version'] as int?) ?? 0) == 0;
  }

  void _clear(int tableId) {
    _pending.remove(tableId);
    _shown.remove(tableId);
  }

  /// A refusal that says "not now" rather than "never": the queue keeps its
  /// ops. A person who may no longer work the tables is a "never" for their
  /// edits (they would otherwise hold that table's queue for ever).
  bool _retryable(CloudReply reply) {
    final status = reply.status ?? 0;
    final code = reply.code;
    if (code == 'POS_CAPABILITY_MISSING') return false;
    if (status == 401 || status == 403 || status == 408 || status == 429) {
      return true;
    }
    if (status >= 500 || !reply.parsed) return true;
    return code == 'SHIFT_REQUIRED' || code == 'FEATURE_NOT_ENABLED';
  }

  /// [op] as the platform takes it: this till's own bookkeeping removed.
  Map<String, Object?> _wire(Map<String, Object?> op) => {
    for (final e in op.entries)
      if (!e.key.startsWith('_')) e.key: e.value,
  };

  /// The platform's check for [tableId] with the queued edits applied.
  Map<String, Object?>? _view(int tableId) {
    final p = _pending[tableId];
    final base = _known[tableId];
    if (p == null) return base;

    final lines = <Map<String, Object?>>[
      for (final l in _lines(base)) {...l},
    ];
    var rounds = (base?['rounds_sent'] as int?) ?? 0;
    var guests = base?['guests'];
    for (final op in p.ops) {
      switch (op['op']) {
        case 'guests':
          guests = op['guests'];
        case 'add':
          final local = (op['_local'] as Map?) ?? const {};
          lines.add({
            'key': 'local:${op['client_op_id']}',
            'product_id': op['product_id'],
            if (op['custom'] != null) 'custom': op['custom'],
            'modifier_ids': op['modifier_ids'] ?? const <int>[],
            'note': op['note'],
            'qty': op['qty'],
            'stage': 'draft',
            'name': {'en': local['name_en'], 'ar': local['name_ar']},
            'unit_price_minor': local['unit_price_minor'],
          });
        case 'qty':
          final at = lines.indexWhere((l) => l['key'] == op['line']);
          if (at >= 0) {
            final qty = (lines[at]['qty'] as int) + (op['delta'] as int);
            if (qty <= 0) {
              lines.removeAt(at);
            } else {
              lines[at]['qty'] = qty;
            }
          }
        case 'remove':
          lines.removeWhere((l) => l['key'] == op['line']);
        case 'send':
          rounds += 1;
          for (final l in lines) {
            if (l['stage'] == 'draft') {
              l['stage'] = 'sent';
              l['round'] = rounds;
            }
          }
      }
    }
    return {
      'table_id': tableId,
      'table_label': base?['table_label'] ?? p.tableLabel,
      'visit_id': base?['visit_id'] ?? p.visitId,
      'version': base?['version'] ?? p.baseVersion,
      'guests': guests,
      'rounds_sent': rounds,
      'lines': lines,
      'order_discount': base?['order_discount'],
    };
  }

  @override
  Future<void> remove({
    int? tableId,
    required String transactionId,
    int? expectedVersion,
  }) async {
    if (tableId == null) {
      return _local.remove(
        transactionId: transactionId,
        expectedVersion: expectedVersion,
      );
    }
    await _ensureLoaded();
    // Letting go of an old copy leaves the table to whoever changed it.
    if (expectedVersion == outdatedVersion) return;
    // Wherever this ticket is saved next is a visit of its own. Moved to
    // another table with nothing sent, it kept this table's, and every save
    // there was refused as changed elsewhere (XORD-197).
    _ticketVisit.remove(transactionId);
    final queued = _pending[tableId];
    if (queued != null && !queued.ops.any((o) => o['op'] == 'send')) {
      // What may have landed with its answer lost stays, followed by taking
      // its lines back off, which [_resolve] points at the platform's keys
      // once the replay is confirmed (XORD-069). Dropping the whole queue
      // left those drafts on the platform for the next person to find.
      // Never sent, it all goes, as it always did.
      final unsure = [
        for (final o in queued.ops)
          if (o['_sent'] == true) o,
      ];
      if (unsure.isEmpty) {
        _clear(tableId);
      } else {
        final actor = _actingUserId() ?? queued.actorOf(unsure.first);
        queued.ops
          ..clear()
          ..addAll(unsure)
          ..addAll([
            for (final add in unsure)
              if (add['op'] == 'add')
                {
                  'client_op_id': _uuid.v4(),
                  'op': 'remove',
                  'line': 'local:${add['client_op_id']}',
                  '_actor': actor,
                },
          ]);
      }
      await _persist();
      _emit();
    }
    // The ticket is let go (paid, voided or thrown away): so is what this
    // till meant to take off it — but not a held free bill's, whose settle
    // still needs them on the platform.
    _forgetDiscounts(tableId);
    // Settling closes the visit on the platform, so there is nothing to clear.
    // An unsent ticket that is thrown away leaves drafts behind, which go.
    final known = _known[tableId];
    final drafts = [
      for (final l in _lines(known))
        if (l['stage'] == 'draft') l,
    ];
    _known.remove(tableId);
    _etag = null;
    if (drafts.isEmpty) return;
    final actor = _actingUserId();
    if (actor == null) return;
    await _api.ops(tableId, {
      'base_version':
          _current(tableId, expectedVersion) ??
          (known?['version'] as int?) ??
          0,
      'acting_user_id': actor,
      'ops': [
        for (final l in drafts)
          {'client_op_id': _uuid.v4(), 'op': 'remove', 'line': l['key']},
      ],
    });
  }

  // ------------------------------------------------------------ discounts
  //
  // POS-BE-034 amendment 2026-12-14. A discount is state, not an event: the
  // ticket in the cashier's hand says what should come off each line and the
  // bill, the platform's check says what does, and the ops are the
  // difference — worked out after the rounds of the same save have landed,
  // because a line rung up a moment ago has no platform key before that.
  // What could not be sent yet is held per table ([_held]) beside the queue
  // of rounds, never in it, and laid on the rebuilt ticket so the cashier
  // keeps seeing the price they gave until the platform has it too.
  //
  // Rejected: queueing discount ops among the rounds. A discount an older
  // platform refuses would sit at the head of the replay and hold the
  // table's later rounds behind it, and the queue's folding of edits into
  // their `add` knows only `qty` and `remove`.

  /// Table id → the discount ops this till has not got onto the platform.
  final Map<int, PendingTable> _held = {};

  /// What this till knows about a discount that the wire does not carry —
  /// the approver's name and what was agreed (XORD-103) — by table, what it
  /// is on and its rule, so a check read back from the platform still asks
  /// for approval only when the discount grew past what was agreed.
  ///
  /// In memory only: after a restart a discount the platform holds is taken
  /// as agreed at what it then comes to (the parked codec's rule for a
  /// payload that predates the agreed amount), and growth from there asks.
  final Map<String, AppliedDiscount> _agreed = {};

  /// When the platform last answered a discount op as something it does not
  /// know (an older platform: `400`, or a `422` that is not one of the
  /// amendment's refusals). UNVERIFIED against a real older platform.
  DateTime? _discountsRefusedAt;

  /// How long the floor's refresh leaves held discounts alone after an older
  /// platform refused them: each try is a request per table, and the answer
  /// will not change until the platform is upgraded. A cashier's own save,
  /// and the drain before a held free bill's settle, still try at once.
  static const discountRetryAfter = Duration(minutes: 10);

  /// Hold [tableId]'s unlanded discounts for the drain: a free bill on it was
  /// closed here and its settle refused ([OutboxDrain.holdFreeBillSettle]).
  /// See [PendingTable.holdForSettle].
  Future<void> keepDiscountsForSettle(int tableId) async {
    await _ensureLoaded();
    final held = _held[tableId];
    if (held == null) return;
    held.holdForSettle = true;
    await _persist();
  }

  /// Land a held free bill's discounts at [checkVersion], the version its
  /// settle was refused at, and return the version to settle at now; null
  /// when there is nothing to land or it could not be (the drain then
  /// settles at [checkVersion] as it always did).
  ///
  /// Sent against exactly that version: a table changed since is the
  /// drain's 409, held for a person, never discounts laid on somebody else's
  /// round. Already there (an answer that was lost) counts as landed.
  Future<int?> landDiscountsForSettle(int tableId, int checkVersion) async {
    await _ensureLoaded();
    final held = _held[tableId];
    if (held == null || held.discounts.isEmpty) return null;
    final landed = await _landDiscounts(
      tableId,
      base: checkVersion,
      pinned: true,
    );
    // Some landed and some did not (two approvers, one refused): the version
    // moved all the same, and settling at the refused one would only 409.
    final moved = landed.version != null && landed.version != checkVersion;
    return landed.done || moved ? landed.version : null;
  }

  /// Work out [ticket]'s discount ops against what the platform holds, keep
  /// them, and send them when nothing of the table's is still queued.
  /// Returns the check's version after them — what a settle that follows
  /// must name — or [base] when none went.
  Future<int> _syncDiscounts(Ticket ticket, int tableId, int base) async {
    if (!await _planDiscounts(ticket, tableId)) return base;
    if (_pending.containsKey(tableId)) return base;
    final landed = await _landDiscounts(tableId, base: base, strict: true);
    if (landed.gone) throw ParkedTicketChanged(tableId);
    return landed.version ?? base;
  }

  /// Replace [tableId]'s held discount ops with what [ticket] needs now.
  /// True when there is anything to send.
  ///
  /// Recomputed whole on every save, because the ticket is the whole of the
  /// cashier's intent: an op held from an earlier save that the ticket no
  /// longer wants is simply not there any more. An op that is the same as
  /// one already held keeps its `client_op_id`, so a request whose answer was
  /// lost is answered `duplicate`, not applied twice.
  Future<bool> _planDiscounts(Ticket ticket, int tableId) async {
    _remember(ticket, tableId);
    final ops = _discountOps(ticket, tableId);
    final before = _held[tableId];
    if (ops.isEmpty) {
      if (before == null || before.holdForSettle) return false;
      _held.remove(tableId);
      await _persist();
      _emit();
      return false;
    }
    String identity(Map<String, Object?> op) =>
        '${op['op']}|${op['_key'] ?? ''}|${op['_at_sent'] ?? ''}|'
        '${op['_at_draft'] ?? ''}|${TableDiscountWire.signature(op['discount'] as Map<String, Object?>?)}';
    final kept = {
      for (final op in before?.discounts ?? const <Map<String, Object?>>[])
        identity(op): op['client_op_id'],
    };
    final known = _known[tableId];
    _held[tableId] = PendingTable(
      tableId: tableId,
      baseVersion: (known?['version'] as int?) ?? 0,
      actingUserId: _actingUserId() ?? 0,
      tableLabel: ticket.tableLabel ?? known?['table_label'] as String?,
      visitId: (known?['visit_id'] as int?) ?? before?.visitId,
      discounts: [
        for (final op in ops) {...op, 'client_op_id': kept[identity(op)] ?? op['client_op_id']},
      ],
      holdForSettle: before?.holdForSettle ?? false,
    );
    await _persist();
    _emit();
    return true;
  }

  /// The ops that turn the discounts on the platform's check (as this till
  /// sees it, queued rounds included) into [ticket]'s.
  ///
  /// A line discount is on the first line still charged for with its key, as
  /// `TicketEngine` reads it. That line is found on the check the way
  /// [_diff] pairs lines: a sent line by its place among the sent lines, a
  /// draft by what it is (product, options and note). Each op carries both
  /// that place and, when the line already has one, its platform key, and
  /// is pointed at a key only just before it is sent.
  List<Map<String, Object?>> _discountOps(Ticket ticket, int tableId) {
    final view = _view(tableId);
    final lines = _lines(view);
    final sentLines = [
      for (final l in lines)
        if (l['stage'] == 'sent') l,
    ];
    final ticketSent = [
      for (final l in ticket.lines)
        if (l.stage == LineStage.sent) l,
    ];
    final actorNow = _actingUserId() ?? 0;
    int actorOf(AppliedDiscount? d) {
      if (d == null) return actorNow;
      // A discount a supervisor approved is the supervisor's act on the
      // platform, as a void is (`platform_settling_orders.dart`): they hold
      // `pos.discount`, the cashier they stood beside may not.
      return d.approvedByStaffId ??
          (d.appliedByStaffId > 0 ? d.appliedByStaffId : actorNow);
    }

    final wanted = <int, AppliedDiscount>{};
    for (final d in ticket.lineDiscounts) {
      final line = ticket.lineOf(d);
      if (line == null || line.isVoided) continue;
      // The platform already holds this very rule on a line of this dish:
      // that is the line, wherever it sits. Two rounds of one dish share a
      // key here, so the ticket's "first line with the key" may not be the
      // one the platform discounted, and moving it there would send a set
      // and a clear on every save.
      final rule = TableDiscountWire.rule(d);
      final held = lines.indexWhere((l) {
        final current = l['discount'];
        return _keyOfRaw(l) == _keyOf(line) &&
            current is Map &&
            TableDiscountWire.same(rule, current.cast<String, Object?>());
      });
      if (held >= 0 && !wanted.containsKey(held)) {
        wanted[held] = d;
        continue;
      }
      final int at;
      if (line.stage == LineStage.sent) {
        final i = ticketSent.indexWhere((l) => identical(l, line));
        if (i < 0 || i >= sentLines.length) continue;
        if (_keyOfRaw(sentLines[i]) != _keyOf(line)) continue;
        at = lines.indexWhere((l) => identical(l, sentLines[i]));
      } else {
        final sig = _sig(
          _keyOf(line),
          line.modifierIds,
          line.note,
        );
        at = lines.indexWhere(
          (l) => l['stage'] == 'draft' && _sigOf(l) == sig,
        );
      }
      if (at >= 0) wanted.putIfAbsent(at, () => d);
    }

    final ops = <Map<String, Object?>>[];
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final want = wanted[i];
      final rule = want == null ? null : TableDiscountWire.rule(want);
      final current = l['discount'];
      if (TableDiscountWire.same(
        rule,
        current is Map ? current.cast<String, Object?>() : null,
      )) {
        continue;
      }
      final key = l['key'] as String?;
      final sent = l['stage'] == 'sent';
      ops.add({
        'client_op_id': _uuid.v4(),
        'op': 'line_discount',
        'discount': rule,
        if (key != null && !key.startsWith('local:')) '_key': key,
        if (sent) '_at_sent': sentLines.indexWhere((s) => identical(s, l)),
        if (sent) '_product': _keyOfRaw(l),
        if (!sent) '_at_draft': _sigOf(l),
        '_actor': actorOf(want),
        if (want != null) '_applied': TableDiscountWire.snapshot(want),
      });
    }

    final bill = ticket.orderDiscounts.firstOrNull;
    final billRule = bill == null ? null : TableDiscountWire.rule(bill);
    final current = view?['order_discount'];
    if (!TableDiscountWire.same(
      billRule,
      current is Map ? current.cast<String, Object?>() : null,
    )) {
      ops.add({
        'client_op_id': _uuid.v4(),
        'op': 'order_discount',
        'discount': billRule,
        '_actor': actorOf(bill),
        if (bill != null) '_applied': TableDiscountWire.snapshot(bill),
      });
    }
    return ops;
  }

  /// Send [tableId]'s held discount ops. [base] is the version to send them
  /// against (default: the check as last read); [pinned] sends at exactly
  /// that version or not at all, for a held free bill's settle.
  ///
  /// [strict]: a cashier's own save. A check changed since the version the
  /// ticket was read at is reported (`gone`, thrown as [ParkedTicketChanged]
  /// by [_syncDiscounts]) as the rounds path reports it, never rebased past:
  /// a version returned to the floor that includes a change its ticket never
  /// saw would let the next save diff a stale ticket against it. The ops stay
  /// held, and the floor's refresh lands them on the newer check.
  ///
  /// `version` is the check's version after whatever landed; `done` that
  /// nothing is held any more; `gone` that the visit they were for closed,
  /// or, for [strict], that the check changed.
  Future<({int? version, bool done, bool gone})> _landDiscounts(
    int tableId, {
    int? base,
    bool pinned = false,
    bool strict = false,
  }) async {
    final held = _held[tableId];
    if (held == null || held.discounts.isEmpty) {
      return (version: base, done: true, gone: false);
    }
    if (_pending[tableId]?.ops.isNotEmpty ?? false) {
      return (version: base, done: false, gone: false);
    }
    var check = _known[tableId];
    if (check == null || pinned) {
      final fetched = await _api.check(tableId);
      if (fetched.offline) {
        _setOffline(true);
        return (version: base, done: false, gone: false);
      }
      if (!fetched.ok || !fetched.parsed) {
        return (version: base, done: false, gone: false);
      }
      check = fetched.body;
      _known[tableId] = check;
    }
    var version = base ?? (check['version'] as int?) ?? 0;
    var single = false;
    var rebases = 0;
    var landedAny = false;
    while (true) {
      if (_discountVisitGone(held, check!)) {
        _held.remove(tableId);
        await _persist();
        _emit();
        return (version: version, done: false, gone: true);
      }
      held.visitId ??= check['visit_id'] as int?;
      final ready = _resolveDiscounts(held, check);
      if (pinned && !landedAny && (check['version'] as int?) != base) {
        // Changed since the settle was refused. Only if every op of ours is
        // already on it (the answer was lost) is this still that settle.
        if (ready.isNotEmpty) {
          await _persist();
          return (version: base, done: false, gone: false);
        }
        version = (check['version'] as int?) ?? version;
      }
      if (ready.isEmpty) {
        if (held.discounts.isEmpty) _held.remove(tableId);
        await _persist();
        _emit();
        return (version: version, done: held.discounts.isEmpty, gone: false);
      }

      final actor = held.actorOf(ready.first);
      final batch = single
          ? [ready.first]
          : [
              for (final op in ready.takeWhile((o) => held.actorOf(o) == actor))
                op,
            ].take(maxOpsPerRequest).toList();
      final reply = await _api.ops(tableId, {
        'base_version': version,
        'visit_id': ?(held.visitId ?? check['visit_id'] as int?),
        'acting_user_id': actor,
        'ops': [for (final op in batch) _wire(op)],
      });
      if (reply.offline) {
        _setOffline(true);
        await _persist();
        return (version: version, done: false, gone: false);
      }
      _setOffline(false);

      final code = reply.code;
      final current = reply.body['check'];
      if (reply.status == 409 &&
          (code == 'VISIT_CLOSED' || code == 'CHECK_CHANGED')) {
        if (current is Map) _known[tableId] = current.cast<String, Object?>();
        if (code == 'VISIT_CLOSED') {
          _held.remove(tableId);
          await _persist();
          _emit();
          return (version: version, done: false, gone: true);
        }
        // Another device moved the check on. A discount says what comes off
        // a line, not "add this much", so it holds on the newer check too:
        // rebased and sent again — except for a held free bill, whose
        // settle was refused at one version and means that one.
        if (strict) {
          _etag = null;
          await _persist();
          return (version: version, done: false, gone: true);
        }
        if (pinned || current is! Map || ++rebases > 3) {
          await _persist();
          return (version: version, done: false, gone: false);
        }
        check = current.cast<String, Object?>();
        version = (check['version'] as int?) ?? version;
        continue;
      }
      if (reply.ok && reply.parsed) {
        check = reply.body;
        _known[tableId] = check;
        version = (check['version'] as int?) ?? version;
        final sent = {for (final op in batch) op['client_op_id']};
        held.discounts.removeWhere((o) => sent.contains(o['client_op_id']));
        _discountsRefusedAt = null;
        rebases = 0;
        landedAny = true;
        _etag = null;
        continue;
      }

      switch (_discountRefusal(reply)) {
        case _DiscountRefusal.later:
          await _persist();
          return (version: version, done: false, gone: false);
        case _DiscountRefusal.unsupported:
          // An older platform: nothing in the batch was applied. Kept, and
          // so is the price the cashier gave on this till; it is tried
          // again once [discountRetryAfter] has passed. UNVERIFIED against a
          // real older platform (the amendment says `400 BAD_REQUEST`).
          _discountsRefusedAt = _clock();
          await _persist();
          return (version: version, done: false, gone: false);
        case _DiscountRefusal.never:
          if (!single && batch.length > 1) {
            single = true; // which one? ask again one at a time
            continue;
          }
          // The platform will never take this one: a line it no longer has,
          // a person it will not let discount. Dropped and counted, as a
          // refused round is, so the till shows the platform's price again
          // and the floor names the table.
          held.discounts.removeWhere(
            (o) => o['client_op_id'] == batch.first['client_op_id'],
          );
          _refuse(held, 1);
          continue;
      }
    }
  }

  /// [held]'s ops that still change something on [check], each pointed at
  /// its line's key. Ops already true of the check, and line ops whose line
  /// is gone (removed, or never there), are taken out of [held] as done: a
  /// discount goes with its line, as `TicketEngine` takes it off.
  List<Map<String, Object?>> _resolveDiscounts(
    PendingTable held,
    Map<String, Object?> check,
  ) {
    final lines = _lines(check);
    final ready = <Map<String, Object?>>[];
    final done = <Object?>{};
    for (final op in held.discounts) {
      final rule = op['discount'] is Map
          ? (op['discount']! as Map).cast<String, Object?>()
          : null;
      if (op['op'] == 'order_discount') {
        final current = check['order_discount'];
        if (TableDiscountWire.same(
          rule,
          current is Map ? current.cast<String, Object?>() : null,
        )) {
          done.add(op['client_op_id']);
          continue;
        }
        // A bill discount needs a sent round (`nothing_sent`): it waits for
        // one, and a visit that closes without one takes it away.
        if (rule != null && ((check['rounds_sent'] as int?) ?? 0) == 0) {
          continue;
        }
        ready.add(op);
        continue;
      }
      final at = _locate(op, lines);
      if (at == null) {
        done.add(op['client_op_id']);
        continue;
      }
      final current = lines[at]['discount'];
      if (TableDiscountWire.same(
        rule,
        current is Map ? current.cast<String, Object?>() : null,
      )) {
        done.add(op['client_op_id']);
        continue;
      }
      ready.add({...op, 'line': lines[at]['key']});
    }
    held.discounts.removeWhere((o) => done.contains(o['client_op_id']));
    return ready;
  }

  /// Where on [lines] the line a held discount op is for sits now: by its
  /// platform key while that is still on the check, else by its place among
  /// the sent lines (the same product), else as the draft it was.
  int? _locate(Map<String, Object?> op, List<Map<String, Object?>> lines) {
    final key = op['_key'];
    if (key is String) {
      final at = lines.indexWhere((l) => l['key'] == key);
      if (at >= 0) return at;
    }
    final sentAt = op['_at_sent'];
    if (sentAt is int && sentAt >= 0) {
      var seen = 0;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i]['stage'] != 'sent') continue;
        if (seen++ == sentAt) {
          return _keyOfRaw(lines[i]) == op['_product'] ? i : null;
        }
      }
      return null;
    }
    final draft = op['_at_draft'];
    if (draft is String) {
      final at = lines.indexWhere(
        (l) => l['stage'] == 'draft' && _sigOf(l) == draft,
      );
      if (at >= 0) return at;
    }
    return null;
  }

  /// The platform's [check] is no longer the visit [held] was made on.
  bool _discountVisitGone(PendingTable held, Map<String, Object?> check) {
    final visit = held.visitId;
    final now = check['visit_id'];
    if (visit != null && check.containsKey('visit_id')) return now != visit;
    return held.baseVersion > 0 && ((check['version'] as int?) ?? 0) == 0;
  }

  _DiscountRefusal _discountRefusal(CloudReply reply) {
    final status = reply.status ?? 0;
    final code = reply.code;
    if (code == 'POS_CAPABILITY_MISSING' || status == 404) {
      return _DiscountRefusal.never;
    }
    if (status == 422 && code == 'REFUSED') {
      return switch (reply.body['reason']) {
        'bad_discount' => _DiscountRefusal.never,
        // No round sent yet; it waits for one.
        'nothing_sent' => _DiscountRefusal.later,
        _ => _DiscountRefusal.unsupported,
      };
    }
    if (status == 400 || status == 422) return _DiscountRefusal.unsupported;
    if (_retryable(reply)) return _DiscountRefusal.later;
    // Anything else this build has not heard of is still not a reason to
    // lose what the cashier gave: kept, and tried again later.
    return _DiscountRefusal.unsupported;
  }

  /// Keep what the wire does not carry about each of [ticket]'s discounts.
  void _remember(Ticket ticket, int tableId) {
    for (final d in ticket.discounts) {
      final String on;
      if (d.isOrderLevel) {
        on = 'order';
      } else {
        final line = ticket.lineOf(d);
        if (line == null || line.isVoided) continue;
        on = '${_keyOf(line)}';
      }
      _agreed[_agreedKey(
            tableId,
            _known[tableId]?['visit_id'],
            on,
            TableDiscountWire.rule(d),
          )] =
          d;
    }
  }

  /// By visit too, so the next party at the table never inherits what was
  /// agreed for the last one.
  String _agreedKey(
    int tableId,
    Object? visit,
    String on,
    Map<String, Object?>? rule,
  ) => '$tableId|${visit ?? ''}|$on|${TableDiscountWire.signature(rule)}';

  static String _sig(Object key, Iterable<int> mods, String? note) =>
      '$key|${(mods.toList()..sort()).join(',')}|${note ?? ''}';

  static String _sigOf(Map<String, Object?> line) => _sig(
    _keyOfRaw(line),
    ((line['modifier_ids'] as List?) ?? const []).whereType<int>(),
    line['note'] as String?,
  );

  // ------------------------------------------------------- custom amounts
  //
  // XORD-149: a custom amount (`Product.openPrice`) has no menu item behind
  // it. Its product id is a negative number this ticket made up, which the
  // platform cannot know: it used to go out as `product_id: -1` and come back
  // `unknown_product`, so the till's bill held lines the platform's check did
  // not and the table could not be paid. It now goes out as
  // `custom: {name, unit_price_minor}` (POS-BE-034 amendment 2026-12-27) and
  // a line is matched by [_keyOf] / [_keyOfRaw]: the product id for a menu
  // line, and what the cashier typed (price and name) for a custom one.
  // A combo also has a negative id; it is not a custom amount and is left as
  // it was.

  static bool _isCustom(TicketLine l) =>
      l.product.isOpenPrice && l.combo == null;

  static String _customKey(Object? name, Object? unitMinor) =>
      'custom:$unitMinor:$name';

  static Object _keyOf(TicketLine l) => _isCustom(l)
      ? _customKey(l.product.nameEn, l.unitPrice.minor)
      : l.product.id;

  /// The same key for a platform line, a held op, or a line this till laid on
  /// optimistically. A line with no product and no `custom` block (a sent
  /// custom line, or a menu item deleted since) is named by what it shows.
  static Object _keyOfRaw(Map<String, Object?> raw) {
    final id = raw['product_id'];
    if (id is int) return id;
    final custom = raw['custom'];
    if (custom is Map) {
      return _customKey(custom['name'], custom['unit_price_minor']);
    }
    final names = raw['name'];
    return _customKey(
      names is Map ? names['en'] : null,
      raw['unit_price_minor'],
    );
  }

  // ----------------------------------------------------------------- diff

  /// The ops that turn the platform's check into [ticket].
  List<Map<String, Object?>> _diff(Ticket ticket, Map<String, Object?>? known) {
    final platform = _lines(known);
    final platformSent = platform.where((l) => l['stage'] == 'sent').length;
    final platformDrafts = [
      for (final l in platform)
        if (l['stage'] == 'draft') l,
    ];

    final sent = ticket.lines.where((l) => l.stage == LineStage.sent).toList();
    if (sent.length < platformSent) {
      throw const PlatformCheckUnsupported('sent_line_changed');
    }

    final ops = <Map<String, Object?>>[];
    final guests = ticket.guestCount;
    if (guests != null && guests != known?['guests']) {
      ops.add({'op': 'guests', 'guests': guests});
    }

    // Lines this till has sent that the platform has not: add them as drafts,
    // then send. (A line sent here was a draft on this till a moment ago.)
    final newlySent = sent.skip(platformSent).toList();
    final targetDrafts = ticket.lines
        .where((l) => l.stage == LineStage.draft)
        .toList();

    // Reconcile the platform's drafts with the ticket's, matched by what the
    // line is: product (or, for a custom amount, its name and price), options
    // and note.
    final have = <String, Map<String, Object?>>{
      for (final d in platformDrafts) _sigOf(d): d,
    };
    final wanted = <String, int>{};
    for (final l in targetDrafts) {
      final s = _sig(_keyOf(l), l.modifierIds, l.note);
      wanted[s] = (wanted[s] ?? 0) + l.quantity;
    }

    for (final entry in have.entries) {
      final want = wanted[entry.key];
      final qty = entry.value['qty'] as int;
      if (want == null) {
        ops.add({'op': 'remove', 'line': entry.value['key']});
      } else if (want != qty) {
        ops.add({'op': 'qty', 'line': entry.value['key'], 'delta': want - qty});
      }
    }
    void add(TicketLine l, int qty) => ops.add({
      'op': 'add',
      if (_isCustom(l))
        'custom': {
          'name': l.product.nameEn,
          'unit_price_minor': l.unitPrice.minor,
        }
      else
        'product_id': l.product.id,
      'modifier_ids': l.modifierIds,
      if (l.note != null) 'note': l.note,
      'qty': qty,
      '_local': {
        'name_en': l.product.nameEn,
        'name_ar': l.product.nameAr,
        'unit_price_minor': l.unitPrice.minor,
      },
    });
    for (final l in targetDrafts) {
      final s = _sig(_keyOf(l), l.modifierIds, l.note);
      if (!have.containsKey(s)) {
        add(l, wanted[s]!);
        wanted[s] = 0; // identical lines on the ticket merge into one add
      }
    }
    if (newlySent.isNotEmpty) {
      for (final l in newlySent) {
        add(l, l.quantity);
      }
      ops.add({'op': 'send'});
    }
    return ops;
  }

  // ------------------------------------------------- needs a check (038)

  @override
  Future<List<RoundToCheck>> markChecked(
    int tableId,
    int round, {
    int? actingUserId,
  }) async {
    // Not a subtype of [TableChecksApi], so `is` cannot promote: cast.
    final Object raw = _api;
    if (raw is! RoundCheckApi) {
      throw const RoundCheckFailed('unsupported');
    }
    final RoundCheckApi api = raw;
    final actor = actingUserId ?? _actingUserId();
    if (actor == null) {
      throw const RoundCheckFailed('no signed-in staff');
    }
    final reply = await api.checkRound(tableId, round, {
      'acting_user_id': actor,
    });
    if (reply.offline) {
      _setOffline(true);
      throw const RoundCheckFailed('offline', offline: true);
    }
    _setOffline(false);
    if (!reply.ok || !reply.parsed) {
      // The platform's own code (POS_CAPABILITY_MISSING, NOT_FOUND …) when
      // it sent one, so a handheld is told why; else the status.
      final code = reply.body['code'];
      throw RoundCheckFailed(code is String ? code : '${reply.status}');
    }
    // The reply is the table's fresh check: keep it, so the next floor read
    // does not fetch it again just to learn the round is cleared.
    _known[tableId] = reply.body;
    return RoundToCheck.listFrom(reply.body['rounds_to_check']);
  }

  // -------------------------------------------------------------- reading

  List<Map<String, Object?>> _lines(Map<String, Object?>? check) => [
    for (final l in (check?['lines'] as List? ?? const []))
      if (l is Map) l.cast<String, Object?>(),
  ];

  Ticket? _ticketFrom(Map<String, Object?> check, Catalog catalog) {
    final tableId = check['table_id'];
    if (tableId is! int) return null;
    final raws = _lines(check);
    final lines = <TicketLine>[];
    // Raw line index → the ticket line made from it, for the discounts.
    final made = <int, TicketLine>{};
    // Custom lines get ids below zero, one each, as the engine gives them.
    var open = 0;
    for (var i = 0; i < raws.length; i++) {
      final line = _lineFrom(raws[i], catalog, openId: () => --open);
      if (line == null) continue;
      lines.add(line);
      made[i] = line;
    }
    if (lines.isEmpty) return null;

    // The same table seated again since this till last looked: another party,
    // so another sale id, even though the till never saw the table free.
    final visit = check['visit_id'] as int?;
    final previous = _ids[tableId];
    if (previous != null &&
        visit != null &&
        _ticketVisit[previous] != null &&
        _ticketVisit[previous] != visit) {
      _ids.remove(tableId);
    }
    // A visit this till already has a sale for keeps it, whichever table it
    // is at now (XORD-160).
    final id = _ids.putIfAbsent(
      tableId,
      () =>
          (visit == null
              ? null
              : _ticketVisit.entries
                    .where((e) => e.value == visit)
                    .firstOrNull
                    ?.key) ??
          _uuid.v4(),
    );
    if (visit != null) _ticketVisit[id] = visit;

    final discounts = _discountsFrom(tableId, check, raws, made);
    final ticket = Ticket(
      id: id,
      orderType: OrderType.dineIn,
      tableId: tableId,
      tableLabel: check['table_label'] as String?,
      guestCount: check['guests'] as int?,
      lines: lines,
      discounts: discounts.list,
      taxConfig: _taxConfig(),
      currency: _currency,
      exponent: _exponent,
      roundsSent: (check['rounds_sent'] as int?) ?? 0,
      seatedAt: _seatedAt[tableId],
      roundsToCheck: RoundToCheck.listFrom(check['rounds_to_check']),
    );
    // The platform's discounts come at the platform's figures, which are the
    // ones settle takes. Ones laid on from here are priced as the engine
    // prices them, against the lines as they now are.
    return discounts.overlaid ? TicketEngine.repriceDiscounts(ticket) : ticket;
  }

  /// The discounts of [check] as the till's [AppliedDiscount]s, with what
  /// this till holds and the platform has not yet laid on top.
  ///
  /// Each discount is tied to the very line it was echoed on, by that line's
  /// id (`p:<platform key>`, stable across reads), so two sent rounds of one
  /// dish can each carry their own and each is re-priced against its own
  /// line (XORD-065). Before line ids the ticket held one discount per key
  /// and re-priced it against the first line with that key.
  ({List<AppliedDiscount> list, bool overlaid}) _discountsFrom(
    int tableId,
    Map<String, Object?> check,
    List<Map<String, Object?>> raws,
    Map<int, TicketLine> made,
  ) {
    final list = <AppliedDiscount>[];
    AppliedDiscount? fromWire(
      Object? raw,
      TicketLine? line,
      String on,
    ) {
      if (raw is! Map) return null;
      final rule = raw.cast<String, Object?>();
      final key = _agreedKey(tableId, check['visit_id'], on, rule);
      final d = TableDiscountWire.fromWire(
        rule,
        lineKey: line?.key,
        lineId: line?.id,
        currency: _currency,
        exponent: _exponent,
        remembered: _agreed[key],
      );
      // First sight: what it comes to now is what was agreed, and growth
      // from here asks again.
      if (d != null) _agreed.putIfAbsent(key, () => d);
      return d;
    }

    for (final MapEntry(key: i, value: line) in made.entries) {
      // One per line, the line it was echoed on (XORD-065): two rounds of
      // one dish can each carry their own.
      if (list.any((d) => d.lineId == line.id)) continue;
      final d = fromWire(raws[i]['discount'], line, '${_keyOf(line)}');
      if (d != null) list.add(d);
    }
    if (fromWire(check['order_discount'], null, 'order') case final bill?) {
      list.add(bill);
    }

    final held = _held[tableId];
    var overlaid = false;
    for (final op in held?.discounts ?? const <Map<String, Object?>>[]) {
      final TicketLine? on;
      if (op['op'] == 'order_discount') {
        on = null;
      } else {
        final at = _locate(op, raws);
        on = at == null ? null : made[at];
        if (on == null) continue;
      }
      list.removeWhere(
        (d) => on == null ? d.isOrderLevel : d.lineId == on.id,
      );
      overlaid = true;
      if (op['discount'] == null) continue;
      final d = TableDiscountWire.fromSnapshot(
        op['_applied'],
        lineKey: on?.key,
        lineId: on?.id,
        currency: _currency,
        exponent: _exponent,
      );
      if (d != null) list.add(d);
    }
    return (list: list, overlaid: overlaid);
  }

  TicketLine? _lineFrom(
    Map<String, Object?> raw,
    Catalog catalog, {
    required int Function() openId,
  }) {
    final productId = raw['product_id'];
    final qty = raw['qty'];
    if (qty is! int || qty <= 0) return null;
    final sent = raw['stage'] == 'sent';
    final names = raw['name'] as Map? ?? const {};
    Money money(int? minor) =>
        Money(minor ?? 0, currency: _currency, exponent: _exponent);
    final platformKey = raw['key'];
    final id = platformKey is String && platformKey.isNotEmpty
        ? 'p:$platformKey'
        : null;

    // XORD-149: no product behind it — a custom amount (draft or sent), or a
    // menu item deleted since it was sent. It was dropped here, so the till's
    // bill silently left out a line the platform charges. It comes back as a
    // custom line at the platform's price, under the name the platform holds.
    if (productId is! int) {
      final custom = raw['custom'];
      final name =
          (custom is Map ? custom['name'] as String? : null) ??
          (names['en'] as String?) ??
          (names['ar'] as String?);
      final unit = custom is Map
          ? custom['unit_price_minor'] as int?
          : raw['unit_price_minor'] as int?;
      if (name == null || name.isEmpty || unit == null) return null;
      return TicketLine(
        id: id,
        product: Product.openPrice(
          id: openId(),
          name: name,
          price: money(unit),
        ),
        quantity: qty,
        modifiers: _named(raw['modifiers'], const [], money(0)),
        note: raw['note'] as String?,
        stage: sent ? LineStage.sent : LineStage.draft,
        roundNumber: raw['round'] as int?,
      );
    }

    final live = catalog.products.where((p) => p.id == productId).firstOrNull;
    final mods = ((raw['modifier_ids'] as List?) ?? const []).cast<int>();
    final catalogMods = [
      for (final id in mods)
        ?catalog.modifierGroups
            .expand((g) => g.modifiers)
            .where((m) => m.id == id)
            .firstOrNull,
    ];

    // A draft prices from the live catalogue (the platform priced it from the
    // same menu). A sent line is frozen: its unit price already includes its
    // options, so it is rebuilt from that snapshot and the options only name it.
    // The platform's own key for the line (`s<order item id>` once sent) is
    // stable across reads, so the line keeps one id however often the table
    // is rebuilt (XORD-065): a selection or a discount stays on it.
    if (!sent && live != null && catalogMods.length == mods.length) {
      return TicketLine(
        id: id,
        product: live,
        quantity: qty,
        modifiers: catalogMods,
        note: raw['note'] as String?,
      );
    }
    final unit = raw['unit_price_minor'] as int? ?? 0;
    final snapshot = Product(
      id: productId,
      categoryId: live?.categoryId ?? 0,
      nameEn: (names['en'] as String?) ?? live?.nameEn ?? 'Item $productId',
      nameAr: names['ar'] as String? ?? live?.nameAr,
      price: money(unit),
      taxGroupId: live?.taxGroupId,
    );
    return TicketLine(
      id: id,
      product: snapshot,
      quantity: qty,
      modifiers: _named(
        raw['modifiers'],
        catalogMods,
        money(0),
        ids: sent ? const [] : mods,
      ),
      note: raw['note'] as String?,
      stage: sent ? LineStage.sent : LineStage.draft,
      roundNumber: raw['round'] as int?,
    );
  }

  /// A frozen line's options, by name only (XORD-181): its unit price already
  /// includes them and the platform gives a sent line no option ids. [raw] is
  /// its `modifiers` (`[{en, ar?}]`); a round still queued here has none yet
  /// and is named from the menu by the ids it was rung up with.
  ///
  /// [ids] are an unsent line's, whose option has left this till's menu. They
  /// are kept: a save compares and sends them, and without them it would take
  /// the item off and put it back without its options.
  static List<Modifier> _named(
    Object? raw,
    List<Modifier> fromMenu,
    Money free, {
    List<int> ids = const [],
  }) {
    final named = <Modifier>[
      for (final m in raw is List ? raw : const [])
        if (m is Map)
          if ((m['en'] ?? m['ar']) case final String name when name.isNotEmpty)
            Modifier.named(
              nameEn: name,
              nameAr: m['ar'] is String ? m['ar'] as String : null,
              free: free,
            ),
    ];
    if (ids.isNotEmpty) {
      return [
        for (final (i, id) in ids.indexed)
          Modifier(
            id: id,
            groupId: 0,
            nameEn: named.elementAtOrNull(i)?.nameEn ?? 'Option',
            nameAr: named.elementAtOrNull(i)?.nameAr,
            priceDelta: free,
          ),
      ];
    }
    if (named.isNotEmpty) return named;
    return [
      for (final m in fromMenu)
        Modifier.named(nameEn: m.nameEn, nameAr: m.nameAr, free: free),
    ];
  }
}

/// How a refused discount op is dealt with (see
/// [PlatformParkedStore._landDiscounts]).
enum _DiscountRefusal {
  /// Not now: offline-shaped, a shift not open, no round sent yet. Kept.
  later,

  /// A platform that does not know the op. Kept, retried after a rest.
  unsupported,

  /// The platform will never take it. Dropped and counted as a conflict.
  never,
}
