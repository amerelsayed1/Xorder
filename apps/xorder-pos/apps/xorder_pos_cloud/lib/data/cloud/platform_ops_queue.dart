import 'dart:convert';
import 'dart:io';

/// Edits to one table made while the platform was out of reach, waiting to be
/// replayed (POS-BE-034, offline-first queue — plan 22 decision D1).
///
/// The queue is a log of ops, not a copy of the ticket: the platform appends
/// rounds from other devices meanwhile, and replaying only what this till did
/// (each op carrying its `client_op_id`) lets both sides' lines survive.
class PendingTable {
  PendingTable({
    required this.tableId,
    required this.baseVersion,
    required this.actingUserId,
    this.tableLabel,
    this.visitId,
    this.base,
    List<Map<String, Object?>>? ops,
    List<Map<String, Object?>>? discounts,
    this.holdForSettle = false,
  }) : ops = ops ?? [],
       discounts = discounts ?? [];

  final int tableId;

  /// The platform check version the first queued op was made against.
  int baseVersion;

  /// Who made the first queued edit: the actor of any op saved before ops
  /// carried their own (`_actor`, see [actorOf]).
  final int actingUserId;
  final String? tableLabel;

  /// The platform visit these edits were made on, or null when the table was
  /// free (this till seats it). Replay never lands them on another visit:
  /// the platform answers `VISIT_CLOSED` (POS-BE-034, 2026-11-29).
  int? visitId;

  /// The platform's check as last seen before the first edit was queued, so a
  /// till restarted while offline still knows the table was on the platform,
  /// and still shows its sent rounds under the queued lines.
  Map<String, Object?>? base;
  final List<Map<String, Object?>> ops;

  /// The table's discount ops this till has not got onto the platform yet
  /// (POS-BE-034 amendment 2026-12-14): `line_discount` / `order_discount`,
  /// each with where its line is (`_key`, `_at_sent`, `_at_draft`) rather
  /// than only a key, because a line rung up in the same breath has none
  /// until its add or send is answered.
  ///
  /// Beside [ops], never in it: a discount the platform will not take yet
  /// (an older platform answers the op 400) must not sit at the head of the
  /// replay and hold every later round of the table behind it. Additive in
  /// the file: a build that predates it reads an entry with no [ops] and
  /// drops it, which costs only these.
  final List<Map<String, Object?>> discounts;

  /// A free bill on this table was closed here and its settle is held for
  /// the drain (XORD-107, `OutboxDrain.freeBillSettleHeld`). [discounts] are
  /// then the drain's to land, at the check version the settle was refused
  /// at: landed by the floor's refresh instead, they would move the version
  /// under the held settle and turn it into a table "changed elsewhere".
  bool holdForSettle;

  /// The staff member who made [op].
  int actorOf(Map<String, Object?> op) => switch (op['_actor']) {
    final int actor => actor,
    _ => actingUserId,
  };

  Map<String, Object?> toJson() => {
    'table_id': tableId,
    'base_version': baseVersion,
    'acting_user_id': actingUserId,
    'table_label': tableLabel,
    'visit_id': visitId,
    'base': base,
    'ops': ops,
    if (discounts.isNotEmpty) 'discounts': discounts,
    if (holdForSettle) 'hold_for_settle': true,
  };

  /// Read after a crash or a power cut, so nothing here casts: a field of the
  /// wrong type reads as absent and costs only itself. A cast that threw used
  /// to empty the whole file, every table's rung-up rounds with it.
  static PendingTable? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final tableId = raw['table_id'];
    final base = raw['base_version'];
    final actor = raw['acting_user_id'];
    if (tableId is! int || base is! int || actor is! int) return null;
    return PendingTable(
      tableId: tableId,
      baseVersion: base,
      actingUserId: actor,
      tableLabel: switch (raw['table_label']) {
        final String label => label,
        _ => null,
      },
      visitId: switch (raw['visit_id']) {
        final int visit => visit,
        _ => null,
      },
      base: switch (raw['base']) {
        final Map b => b.cast<String, Object?>(),
        _ => null,
      },
      ops: [
        for (final o in switch (raw['ops']) {
          final List ops => ops,
          _ => const <Object?>[],
        })
          if (o is Map && o['client_op_id'] is String && o['op'] is String)
            o.cast<String, Object?>(),
      ],
      discounts: [
        for (final o in switch (raw['discounts']) {
          final List ops => ops,
          _ => const <Object?>[],
        })
          if (o is Map && o['client_op_id'] is String && o['op'] is String)
            o.cast<String, Object?>(),
      ],
      holdForSettle: raw['hold_for_settle'] == true,
    );
  }
}

/// Where the queue is kept so it survives a restart: a crash or a power cut
/// while offline must not lose what the cashier already rang up.
abstract interface class PendingOpsStore {
  Future<List<PendingTable>> read();
  Future<void> write(List<PendingTable> tables);
}

class MemoryPendingOps implements PendingOpsStore {
  MemoryPendingOps([List<PendingTable>? initial]) : _tables = initial ?? [];
  List<PendingTable> _tables;

  @override
  Future<List<PendingTable>> read() async => [
    for (final t in _tables) PendingTable.fromJson(t.toJson())!,
  ];

  @override
  Future<void> write(List<PendingTable> tables) async {
    _tables = [for (final t in tables) PendingTable.fromJson(t.toJson())!];
  }
}

/// One small JSON file beside the till's datastore, named for the business so
/// a till reset onto another restaurant never replays the old one's edits.
class FilePendingOps implements PendingOpsStore {
  FilePendingOps(this._file);
  final Future<File> Function() _file;

  @override
  Future<List<PendingTable>> read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return [];
      return [
        for (final raw in decoded) ?PendingTable.fromJson(raw),
      ];
    } on Object {
      // A queue that cannot be read is an empty one: the till must not brick.
      return [];
    }
  }

  @override
  Future<void> write(List<PendingTable> tables) async {
    final file = await _file();
    if (tables.isEmpty) {
      if (await file.exists()) await file.delete();
      return;
    }
    // Write beside, then rename, so a crash mid-write leaves the old queue.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final t in tables) t.toJson()]), flush: true);
    await tmp.rename(file.path);
  }
}
