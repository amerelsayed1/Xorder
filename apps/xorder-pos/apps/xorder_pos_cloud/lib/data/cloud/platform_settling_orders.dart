import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart'
    show ParkedTicketChanged;
import 'package:shared_module/domain/models/free_bill.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/repositories/repositories.dart';

import 'outbox_drain.dart';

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
    required Future<Tender?> Function(int? platformTenderId, Money amount)
    localTender,
    required void Function(int tableId) onSettled,
    Future<void> Function(Ticket ticket, int checkVersion, String why)?
    holdFreeBill,
    required Future<int?> Function(
      int tableId, {
      required String reason,
      required int actingUserId,
      required String clientOpId,
      int? expectedVersion,
    })
    voidTable,
  }) : _inner = inner,
       _voidTable = voidTable,
       _settle = settle,
       _sendAll = sendAll,
       _tender = platformTenderId,
       _localTender = localTender,
       _onSettled = onSettled,
       _holdFreeBill = holdFreeBill;

  final OrdersRepository _inner;
  final Future<CloudReply> Function(int, Map<String, Object?>) _settle;
  final Future<int> Function(Ticket, int?) _sendAll;
  final Future<int?> Function(int) _tender;

  /// A payment the platform recorded, as this till's own tender; null when the
  /// till does not have that method.
  final Future<Tender?> Function(int? platformTenderId, Money amount)
  _localTender;

  /// A check version no table can be at. A settle sent with it can only be
  /// answered from the sale's own key, "this bill is already paid", or be
  /// refused as changed: it never takes a payment.
  static const askOnlyVersion = 2147483647;

  final void Function(int) _onSettled;

  /// Hold the sale's outbox row for the drain to retry its settle (XORD-107,
  /// [OutboxDrain.holdFreeBillSettle]). Null in tests that never give a
  /// table away; a refused free bill then fails as any refused settle does.
  final Future<void> Function(Ticket ticket, int checkVersion, String why)?
  _holdFreeBill;
  final Future<int?> Function(
    int tableId, {
    required String reason,
    required int actingUserId,
    required String clientOpId,
    int? expectedVersion,
  })
  _voidTable;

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

    // The platform settles a sent check: put any unsent lines on it first,
    // then the discounts on them, so the version settled at is one whose
    // platform total is the discounted total this till charged.
    final free = ticket.freeBill;
    // Empty for a free bill: there is no money, and the platform takes
    // `payments: []` when `free_bill` says why (XORD-107).
    final payments = await _payments(ticket);
    Future<CloudReply> settleAt(int version) => _settle(tableId, {
      'check_version': version,
      'client_transaction_id': ticket.id,
      'acting_user_id': servedBy.id,
      'payments': payments,
      if (free != null) 'free_bill': freeBillWire(free),
    });

    var version = askOnlyVersion;
    CloudReply reply;
    try {
      version = await _sendAll(ticket, parkedVersion);
      reply = await settleAt(version);
    } on ParkedTicketChanged {
      // Changed or closed since this ticket was read. That is also what this
      // till sees after its OWN settle landed and only the answer was lost
      // (XORD-157), so the platform is asked about this sale's key before the
      // cashier is told somebody else did it.
      reply = await settleAt(askOnlyVersion);
      if (reply.status == 409) throw CheckChangedElsewhere(tableId);
      if (!reply.ok || !reply.parsed) {
        throw StateError('settle unknown (${reply.status} ${reply.code})');
      }
    }

    // XORD-107: a free table bill the platform will not settle — an older
    // platform still requires a payment, a newer one refuses a check whose
    // platform total is not 0, which a table comped by discount is when the
    // platform did not take its discounts ([_sendAll] lands them first since
    // the table-check discounts amendment, 2026-12-14). The meal was eaten
    // and the supervisor approved, so the bill closes HERE and the sale is
    // held for the drain, which lands the held discounts and settles later;
    // see [OutboxDrain.freeBillSettleHeld]. UNVERIFIED against a real
    // platform.
    final holdFreeBill = _holdFreeBill;
    if (free != null &&
        holdFreeBill != null &&
        OutboxDrain.refusesFreeBillSettle(reply)) {
      // The refused version goes in with the sale itself, so the drain sees
      // the bill as unsettled even if the till dies before the hold below.
      final result = await _inner.submit(
        ticket.copyWith(freeBill: free.refusedAt(version)),
        servedBy: servedBy,
      );
      await holdFreeBill(
        ticket,
        version,
        reply.refusal,
      );
      _onSettled(tableId);
      return result;
    }

    if (reply.status == 409) {
      // Another device changed or paid this table between this sale's items
      // landing and its settle. No payment was recorded.
      throw CheckChangedElsewhere(tableId, itemsSaved: true);
    }
    // XORD-119: a WhatsApp order from this table is waiting for acceptance,
    // and the platform will not close the visit without it. `reason` sits at
    // the top of the body beside `code`, not under `data`. Any other reason
    // keeps the generic failure below, so a refusal this build has never
    // heard of still restores the ticket rather than being misnamed.
    if (reply.status == 422 &&
        reply.code == 'REFUSED' &&
        reply.body['reason'] == 'pending_orders') {
      final count = reply.body['pending_orders'];
      throw TableHasPendingOrders(tableId, count is int && count > 0 ? count : null);
    }
    if (!reply.ok || !reply.parsed) {
      // Offline, refused or malformed: the money is not recorded anywhere, so
      // the payment screen restores the ticket and the cashier can retry.
      throw StateError('settle failed (${reply.status} ${reply.code})');
    }

    // The platform has it — as it says, which after a lost answer may not be
    // how it was tendered this time (XORD-157). Record what it holds: its
    // payment is the one that closed the table, and a till that wrote down
    // the second one would leave the drawer and the platform disagreeing by
    // the whole bill.
    final paid = await _paidOtherwise(ticket, payments, reply);
    if (paid != null &&
        paid.fold<int>(0, (sum, t) => sum + t.amount.minor) !=
            ticket.totals.total.minor) {
      throw TableAlreadyPaid(tableId, paid);
    }

    // No parked row on this till stands behind a platform check, so no
    // version to compare.
    final result = await _inner.submit(
      paid == null ? ticket : ticket.copyWith(tenders: paid),
      servedBy: servedBy,
    );
    _onSettled(tableId);
    if (paid == null) return result;
    return SubmitOrderResult(
      clientTransactionId: result.clientTransactionId,
      queued: result.queued,
      serverId: result.serverId,
      invoiceNumber: result.invoiceNumber,
      dayOrderNumber: result.dayOrderNumber,
      totalsMismatch: result.totalsMismatch,
      settledAs: paid,
    );
  }

  /// The payments the platform holds for this sale, when they are not [sent];
  /// null when they are, or when the reply does not list them.
  ///
  /// Compared by method and amount, in any order. The approval number is not
  /// compared: the platform does not give it back.
  Future<List<Tender>?> _paidOtherwise(
    Ticket ticket,
    List<Map<String, Object?>> sent,
    CloudReply reply,
  ) async {
    final data = reply.body['data'];
    final held = data is Map ? data['payments'] : null;
    if (held is! List) return null;
    final rows = [
      for (final p in held)
        if (p is Map && p['amount_minor'] is int)
          (p['tender_type_id'] as int?, p['amount_minor'] as int),
    ];
    if (rows.length != held.length) return null;

    final left = [
      for (final p in sent)
        (p['tender_type_id'] as int?, p['amount_minor']! as int),
    ];
    if (left.length == rows.length && rows.every(left.remove)) return null;

    final total = ticket.totals.total;
    final paid = <Tender>[];
    for (final (platformId, minor) in rows) {
      final tender = await _localTender(
        platformId,
        Money(minor, currency: total.currency, exponent: total.exponent),
      );
      if (tender == null) {
        throw StateError('paid by method $platformId, unknown on this till');
      }
      paid.add(tender);
    }
    return paid;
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

  /// [free] as the platform's `free_bill` object — the one builder the drain
  /// uses too, so the settle and the order create cannot disagree.
  static Map<String, Object?> freeBillWire(FreeBill free) {
    final recipient = free.recipient;
    return OutboxDrain.freeBillJson(
      approvedByUserId: free.approvedByStaffId,
      reasonCode: free.reasonCode,
      reason: free.note ?? free.reasonNameEn,
      recipientKind: recipient.kind.wire,
      staffUserId: switch (recipient) {
        StaffRecipient(:final staffId) => staffId,
        CustomerRecipient() => null,
      },
      name: switch (recipient) {
        StaffRecipient(:final name) => name,
        CustomerRecipient(:final name) => name,
      },
      phone: switch (recipient) {
        StaffRecipient() => null,
        CustomerRecipient(:final phone) => phone,
      },
    );
  }

  @override
  Future<int> pendingSyncCount() => _inner.pendingSyncCount();

  @override
  Future<String?> platformInvoiceNumber(String id) => _inner.platformInvoiceNumber(id);

  /// Void a platform table: the platform's act first, then the waste here.
  ///
  /// `POST /api/pos/tables/{table}/void` cancels the sent rounds and closes the
  /// visit for every device; only then is the waste written to this till's
  /// ledger, and only for the rounds the platform had — a round this till
  /// queued offline never reached the kitchen. Offline or refused, nothing is
  /// voided anywhere and the ticket stays (the flow says it could not record).
  @override
  Future<SubmitOrderResult> voidOrder(
    Ticket ticket, {
    required PosStaff by,
    int? reasonId,
    String? note,
    Approval? approval,
    PosStaff? servedBy,
    int? parkedVersion,
  }) async {
    final tableId = ticket.tableId;
    if (tableId == null) {
      return _inner.voidOrder(
        ticket,
        by: by,
        reasonId: reasonId,
        note: note,
        approval: approval,
        servedBy: servedBy,
        parkedVersion: parkedVersion,
      );
    }

    final int? platformRounds;
    try {
      platformRounds = await _voidTable(
        tableId,
        reason: _reasonText(reasonId, note),
        // A void a supervisor approved is the supervisor's act on the
        // platform: they hold `pos.void`, the cashier who asked does not (the
        // server refuses the cashier with 403). The till's own record still
        // names the cashier as `voided_by`, the approver on the audit row.
        actingUserId: approval?.approver.id ?? by.id,
        // The ticket id is this visit's id, so a retry of the same void is
        // answered as a duplicate on the platform.
        clientOpId: ticket.id,
        expectedVersion: parkedVersion,
      );
    } on ParkedTicketChanged {
      throw CheckChangedElsewhere(tableId);
    }

    // What the kitchen really made: rounds past the platform's count were
    // only queued here, so they are no waste. They are left out, not turned
    // into drafts: the waste record's total counts every line it is given.
    final made = ticket.copyWith(
      lines: [
        for (final l in ticket.lines)
          if (!(l.stage == LineStage.sent &&
              (platformRounds == null || (l.roundNumber ?? 0) > platformRounds)))
            l,
      ],
    );
    if (!made.lines.any((l) => l.stage == LineStage.sent && !l.isVoided)) {
      return SubmitOrderResult(clientTransactionId: ticket.id, queued: false);
    }
    return _inner.voidOrder(
      made,
      by: by,
      reasonId: reasonId,
      note: note,
      approval: approval,
      servedBy: servedBy,
    );
  }

  /// The platform keeps the reason as text: the cashier's note, else the
  /// till's reason code, else a plain word.
  static String _reasonText(int? reasonId, String? note) {
    final typed = note?.trim() ?? '';
    if (typed.isNotEmpty) return typed.length > 200 ? typed.substring(0, 200) : typed;
    if (reasonId != null) return 'reason $reasonId';
    return 'void';
  }
}
