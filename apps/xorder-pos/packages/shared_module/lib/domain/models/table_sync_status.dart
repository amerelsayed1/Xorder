/// How a cloud till's shared table checks are keeping up with the platform
/// (POS-BE-034, plan 22): what the floor's "offline" badge shows.
class TableSyncStatus {
  const TableSyncStatus({
    this.offline = false,
    this.pendingTables = 0,
    this.pendingOps = 0,
    this.conflicts = 0,
    this.conflictTables = const [],
  });

  /// The platform did not answer the last time the till asked.
  final bool offline;

  /// Tables with edits made here that the platform has not taken yet.
  final int pendingTables;
  final int pendingOps;

  /// Queued edits the platform refused on replay (a line another device had
  /// already removed, say), dropped rather than retried forever. Cleared when
  /// the cashier dismisses the notice.
  final int conflicts;

  /// The labels of the tables those refused edits were for, so the cashier
  /// knows where to look (and what to ring up again).
  final List<String> conflictTables;

  bool get isQuiet => !offline && pendingOps == 0 && conflicts == 0;

  @override
  bool operator ==(Object other) =>
      other is TableSyncStatus &&
      other.offline == offline &&
      other.pendingTables == pendingTables &&
      other.pendingOps == pendingOps &&
      other.conflicts == conflicts &&
      _sameLabels(other.conflictTables, conflictTables);

  static bool _sameLabels(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    offline,
    pendingTables,
    pendingOps,
    conflicts,
    Object.hashAll(conflictTables),
  );
}

/// The live [TableSyncStatus] and the one thing the cashier can do about it.
abstract interface class TableSyncSource {
  /// Changes whenever the status does; the floor listens.
  Stream<TableSyncStatus> get changes;
  TableSyncStatus get current;

  /// The cashier has seen the refused-edits notice.
  void dismissConflicts();
}
