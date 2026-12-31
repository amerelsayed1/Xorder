import '../models/ticket.dart';

/// Seats an open check at another table where the check lives, when that is
/// not on this till (XORD-160, POS-BE-040). Only a cloud till's table store is
/// one; a till that keeps its own tables moves a ticket by saving it there.
abstract interface class TableMover {
  /// Moves [ticket]'s check to [toTableId] and returns its new version.
  ///
  /// Throws `ParkedTicketChanged` when the check is not the one on screen any
  /// more, and [TableMoveFailed] when it could not be moved now.
  Future<int> moveTable(Ticket ticket, int toTableId, {int? expectedVersion});
}

/// How "Change table" ended. [unknown]: asked for, and no answer came back, so
/// the order is on one of the two tables. The others leave it where it was.
enum TableMove { moved, taken, changedElsewhere, offline, refused, unknown }

class TableMoveFailed implements Exception {
  const TableMoveFailed(this.why, [this.detail = '']);
  final TableMove why;
  final String detail;

  @override
  String toString() => 'the table was not moved (${why.name} $detail)';
}
