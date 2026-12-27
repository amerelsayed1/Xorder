import '../models/ticket.dart';

/// Clears a diner round flagged "needs a check" (POS-BE-038) on a table whose
/// check lives on the platform. Only a cloud till has one; elsewhere the
/// provider is null and the "Checked" control is not drawn.
abstract interface class RoundCheckClearer {
  /// Marks [round] on [tableId]'s open bill as checked by the signed-in staff
  /// member — or by [actingUserId] when a waiter on the till's LAN did it —
  /// and returns the rounds still waiting. Idempotent on the platform.
  /// Throws [RoundCheckFailed] when it could not be done now.
  Future<List<RoundToCheck>> markChecked(int tableId, int round, {int? actingUserId});
}

/// The round could not be marked as checked now; nothing changed.
class RoundCheckFailed implements Exception {
  const RoundCheckFailed(this.reason, {this.offline = false});
  final String reason;
  final bool offline;

  @override
  String toString() => offline
      ? 'the platform is not reachable; the round was not marked as checked'
      : 'the platform refused to mark the round as checked ($reason)';
}
