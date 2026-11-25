import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';

/// Pays a platform-held table check (POS-BE-034, plan 22).
///
/// The platform owns an open table's check, so paying it is the platform's act
/// first: `POST /api/pos/tables/{table}/settle` records the order and payments
/// and closes the visit in one transaction, for every device at once. Only then
/// does the till record the sale in its own file — shifts, cash-up, receipts
/// and the outbox all read it there. The drain's later `POST /api/pos/orders`
/// finds the order by the same `client_transaction_id` and is answered as a
/// replay, so the sale is never counted twice.
///
/// A cloud till's tables are all the platform's; a ticket with no table
/// (counter, takeaway, delivery) passes straight through (owner decision D3).
class PlatformSettlingOrders implements OrdersRepository {
  PlatformSettlingOrders({
    required OrdersRepository inner,
    required Future<CloudReply> Function(int tableId, Map<String, Object?>) settle,
    required Future<int> Function(Ticket, int? version) sendAll,
    required Future<int?> Function(int localTenderTypeId) platformTenderId,
    required void Function(int tableId) onSettled,
  }) : _inner = inner,
       _settle = settle,
       _sendAll = sendAll,
       _tender = platformTenderId,
       _onSettled = onSettled;

  final OrdersRepository _inner;
  final Future<CloudReply> Function(int, Map<String, Object?>) _settle;
  final Future<int> Function(Ticket, int?) _sendAll;
  final Future<int?> Function(int) _tender;
  final void Function(int) _onSettled;

  @override
  Future<SubmitOrderResult> submit(
    Ticket ticket, {
    PosStaff? servedBy,
    int? parkedVersion,
  }) async {
    final tableId = ticket.tableId;
    if (tableId == null) {
      return _inner.submit(ticket, servedBy: servedBy, parkedVersion: parkedVersion);
    }
    if (servedBy == null) {
      throw StateError('a platform table is paid by a signed-in staff member');
    }

    // The platform settles a sent check: put any unsent lines on it first.
    final version = await _sendAll(ticket, parkedVersion);
    final reply = await _settle(tableId, {
      'check_version': version,
      'client_transaction_id': ticket.id,
      'acting_user_id': servedBy.id,
      'payments': await _payments(ticket),
    });

    if (reply.status == 409) {
      // Another device changed or paid this table first. Nothing was recorded.
      throw CheckChangedElsewhere(tableId);
    }
    if (!reply.ok || !reply.parsed) {
      // Offline, refused or malformed: the money is not recorded anywhere, so
      // the payment screen restores the ticket and the cashier can retry.
      throw StateError('settle failed (${reply.status} ${reply.code})');
    }

    // The platform has it. Record it here too; no parked row on this till
    // stands behind a platform check, so no version to compare.
    final result = await _inner.submit(ticket, servedBy: servedBy);
    _onSettled(tableId);
    return result;
  }

  /// What was APPLIED to the bill, not what was handed over: cash tendered
  /// above what is due is change, and the platform refuses an overpayment.
  Future<List<Map<String, Object?>>> _payments(Ticket ticket) async {
    var remaining = ticket.totals.total.minor;
    final out = <Map<String, Object?>>[];
    for (final tender in ticket.tenders) {
      if (remaining <= 0) break;
      final platformId = await _tender(tender.typeId);
      if (platformId == null) {
        throw StateError('payment method ${tender.typeId} is not a platform tender');
      }
      final applied = tender.amount.minor < remaining ? tender.amount.minor : remaining;
      remaining -= applied;
      out.add({
        'tender_type_id': platformId,
        'amount_minor': applied,
        if (tender.reference != null) 'reference': tender.reference,
      });
    }
    return out;
  }

  @override
  Future<int> pendingSyncCount() => _inner.pendingSyncCount();

  @override
  Future<String?> platformInvoiceNumber(String id) => _inner.platformInvoiceNumber(id);

  /// Voiding a platform table's check is not built: the platform has no cancel
  /// call yet, so this records the waste locally and leaves the check open.
  @override
  Future<SubmitOrderResult> voidOrder(
    Ticket ticket, {
    required PosStaff by,
    int? reasonId,
    String? note,
    Approval? approval,
    PosStaff? servedBy,
    int? parkedVersion,
  }) => _inner.voidOrder(
    ticket,
    by: by,
    reasonId: reasonId,
    note: note,
    approval: approval,
    servedBy: servedBy,
  );
}
