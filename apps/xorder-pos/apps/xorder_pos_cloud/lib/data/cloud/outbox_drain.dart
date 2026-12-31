import 'dart:convert';

import 'package:uuid/uuid.dart';
import 'package:shared_module/data/sql/sql.dart';

import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';
import 'package:shared_module/data/sql/row_reads.dart';

export 'package:shared_module/domain/models/sync_outcome.dart' show DrainReport;

/// How the drain reacts to a POS-BE-019 code.
enum DrainAction {
  /// The record itself is at fault; retrying will never change the answer.
  /// Held out of the loop for a person, never deleted (money changed hands).
  quarantine,

  /// The refusal is about the tenant, the terminal or the moment — not the
  /// record. Everything stays queued and the pass moves on. This is also the
  /// fallback for a code this build has never heard of: *retry later, never
  /// discard* is the client's standing rule.
  defer,
}

/// Drains `pos_outbox` to `POST /api/pos/orders` (POS-BE-006/007).
///
/// The queue's invariants, restated where they are enforced:
///
/// * A sale is **never** removed from the outbox — `delivered_at` is set, rows
///   are not deleted. A till that forgets what it sent is a till that sends it
///   twice.
/// * The idempotency key is the order's `client_transaction_id`, so a pass that
///   dies between the server writing and the till recording gets the same
///   answer — same id, same invoice number — on the next pass (POS-BE-007).
/// * A rejection quarantines **that record**; it never stops the queue.
/// * A payment names its tender by the **platform's** id, read off the tender
///   row the bootstrap seeder wrote. A payment whose tender row did not come
///   from the platform is held here, before anything is sent — see
///   [tenderNotFromPlatform].
class OutboxDrain {
  const OutboxDrain({
    required SqlDatabase database,
    required this.config,
    required this.api,
    this.landTableDiscounts,
  }) : _db = database;

  final SqlDatabase _db;
  final DeploymentConfig config;
  final PosCloudApi api;

  /// Put a held free table bill's discounts on the platform before its
  /// settle is asked again, at the check version the settle was refused at;
  /// answers the version to settle at now, or null when there was nothing to
  /// land or it could not be (`PlatformParkedStore.landDiscountsForSettle`).
  ///
  /// A table comped by discount comes to 0 on the platform only once the
  /// platform has those discounts (POS-BE-034 amendment 2026-12-14), and
  /// landing them moves the check's version: settling at the version it was
  /// refused at would then be a 409, held for a person for ever. Null where
  /// there is no table store (tests of the drain alone).
  final Future<int?> Function(int tableId, int checkVersion)?
  landTableDiscounts;

  /// How many orders one pass will attempt. A four-hour outage drains over a
  /// few passes rather than one giant one, so a single bad connection blip
  /// costs a batch, not the backlog.
  static const passLimit = 25;

  /// How many refusals from the platform a shift's record may collect before
  /// the shift's close stops waiting for it (XORD-066). Below this the record
  /// is simply late and the close waits; at it, the record is stuck and a
  /// close that kept waiting would leave the shift open on the platform for
  /// good. Being offline is not a refusal and does not count.
  static const closeWaitsForAttempts = 5;

  /// Leaves out what the platform refused in the last half hour, for the
  /// passes the till starts by itself (pos-reconnect-sync, BR-5).
  ///
  /// Those can now run a minute or less apart, and every refusal counts
  /// towards [closeWaitsForAttempts]: retrying at that pace would let a
  /// shift's close go up ahead of its sales within minutes. A minute under the
  /// thirty of the retry, so the retry itself never finds its record resting.
  /// `attempts` is part of it because a sale waiting for its customer has a
  /// `last_attempt_at` and was never refused.
  static String _notResting(String table) =>
      'AND ($table.attempts = 0 OR $table.last_attempt_at IS NULL '
      "OR $table.last_attempt_at < now() - interval '29 minutes')";

  /// The standard RFC 4122 URL namespace, used to derive **stable** per-payment
  /// keys from rows that predate `Tender.clientId`. Deterministic on purpose:
  /// the same payment row must present the same `client_transaction_id` on
  /// every pass, or a retry after a timeout would double-record the money.
  static const _namespace = '6ba7b811-9dad-11d1-80b4-00c04fd430c8';

  /// The quarantine code for a sale paid on a tender the platform never sent.
  ///
  /// Decided on the till, not by a refusal from the platform, because the
  /// platform's answer is not safe to wait for: an id it does not know gets a
  /// 422, but an id that happens to match one of ITS tenders is accepted and
  /// booked against the wrong one — and card money counted as cash in a
  /// cash-up is found a week later, if at all. Nor is null an option: the
  /// platform's shift maths counts a payment with no tender as cash.
  static const tenderNotFromPlatform = 'TENDER_NOT_FROM_PLATFORM';

  /// The quarantine code for a refund given as a flat amount off the bill
  /// that the platform it was sent to cannot take yet.
  ///
  /// `RefundEngine.quoteForAmount` attaches **no lines** on purpose: nobody
  /// said which food the money was for, so inventing an attribution would move
  /// `refunded_quantity` on a line the operator never chose. Since the §010
  /// amendment of 2026-12-14 (XORD-109) the platform takes exactly that shape —
  /// `lines: []` and an order-level `amount_minor` — and the drain sends it.
  ///
  /// The platform deploys first and the till follows, but nothing promises the
  /// one this till talks to has: a platform without the amendment answers
  /// `422 VALIDATION_FAILED` on `lines` ([refusesRefundByAmount]). That refund
  /// is held under THIS code rather than the platform's, because unlike every
  /// other quarantine it is cured by time: the drain picks rows with this code
  /// up again on every pass (see [_drainLifecycle]) and the first platform with
  /// the amendment takes them, with nobody having to release them. Builds
  /// before 2026-12-14 held every refund by amount here without asking the
  /// platform at all; those rows are picked up the same way.
  ///
  /// The rejected alternative was deferring instead of holding: retried just
  /// the same, but a deferred row keeps the till at the fast sync cadence
  /// ([SyncOutcome.settled]), counts as pending money in the heartbeat and
  /// holds the shift's close on the platform until it lands — weeks of a
  /// "behind" till for a platform that simply has not been upgraded yet.
  static const refundHasNoLines = 'REFUND_HAS_NO_LINES';

  /// Whether a refusal of a refund by amount is a platform without the §010
  /// amendment, rather than something wrong with the refund (XORD-109).
  ///
  /// Narrow on purpose: that platform still requires `lines`, and its field
  /// errors are under `details.errors` (POS-BE-019). Any other
  /// `VALIDATION_FAILED` is the record's fault and stays held under the
  /// platform's own code, for a person — retrying it on every pass would ask
  /// the same question for ever and get the same answer.
  static bool refusesRefundByAmount(CloudReply reply) {
    if (reply.status != 422 || reply.code != 'VALIDATION_FAILED') return false;
    final details = reply.body['details'];
    final errors = details is Map ? details['errors'] : null;
    return errors is Map && errors.containsKey('lines');
  }

  /// The quarantine code for a free table bill (XORD-107) whose settle the
  /// platform refused, held so the drain asks again.
  ///
  /// The till closed the bill — the meal was eaten, the supervisor approved —
  /// and that is never undone because the platform said no. Two platforms say
  /// no today, and neither is the record's fault: one without the free-bill
  /// change still requires `payments` (min 1), and one with it refuses
  /// `free_bill` on a table whose platform total is not 0 — which a table
  /// comped by discount is until the platform holds those discounts. So the row is held under THIS code
  /// and the drain retries the SETTLE, never the order: `POST /api/pos/orders`
  /// for it would create a second, unpaid order while the visit stays open on
  /// every other device. The settle is retried against the check version it
  /// was refused at (`pos_order_free_bills.platform_check_version`); a table
  /// changed since is a 409, and that one is held for a person instead.
  ///
  /// Since the table-check discounts amendment (2026-12-14) a till lands its
  /// discounts on the check before settling, so a comped table settles at
  /// once on an upgraded platform. What still lands here: a platform that
  /// did not take the discounts then (older, or unreachable for them). The
  /// held discounts go first, at the refused version, and the settle follows
  /// at the version they produced ([landTableDiscounts]).
  ///
  /// Same shape as [refundHasNoLines], for the same reason: deferring would
  /// keep the till "behind" for as long as the platform is.
  static const freeBillSettleHeld = 'FREE_BILL_SETTLE_HELD';

  /// The quarantine code for a held free table bill whose check changed on the
  /// platform since: settling it now would close somebody else's round. For a
  /// person, who decides what that table owes.
  static const freeBillCheckChanged = 'FREE_BILL_CHECK_CHANGED';

  /// The `last_error` on a delivered free bill the platform booked as unpaid.
  ///
  /// A platform without the free-bill change takes a 0.00 order with no
  /// payments and ignores `free_bill`, answering `settlement_status: UNPAID`.
  /// The order is there — marking it undelivered would resend it for ever —
  /// but the platform does not know it was given away. Not retried: §007
  /// replays the stored order, and resending the same key with a different
  /// body is `IDEMPOTENCY_PAYLOAD_MISMATCH`. Flagged instead
  /// (`totals_mismatch`), for the reconciliation view.
  static const freeBillNotRecognised = 'FREE_BILL_NOT_RECOGNISED';

  /// Whether a refused table settle is the platform declining a free bill —
  /// see [freeBillSettleHeld] — rather than something wrong with it. Narrow,
  /// like [refusesRefundByAmount]: a 422 on `payments` or on `free_bill…`.
  static bool refusesFreeBillSettle(CloudReply reply) {
    if (reply.status != 422 || reply.code != 'VALIDATION_FAILED') return false;
    final details = reply.body['details'];
    final errors = details is Map ? details['errors'] : null;
    if (errors is! Map) return false;
    return errors.keys.any(
      (k) => k == 'payments' || '$k'.startsWith('free_bill'),
    );
  }

  /// The `free_bill` object of the order create and the table settle
  /// (XORD-107), exactly as the platform validates it
  /// (`StorePosOrderRequest::freeBillRules`).
  ///
  /// `approved_by_user_id` is the approver's `pos_users.id`, which on a cloud
  /// till IS the platform's user id — the bootstrap seeder writes staff rows
  /// under the platform's ids — the same reference the refund sends as
  /// `authorized_by_user_id`. A staff recipient's name rides along although
  /// the platform requires only the id: it is what was on the slip.
  static Map<String, Object?> freeBillJson({
    required int approvedByUserId,
    required String reasonCode,
    String? reason,
    required String recipientKind,
    int? staffUserId,
    String? name,
    String? phone,
  }) => {
    'approved_by_user_id': approvedByUserId,
    'reason_code': reasonCode,
    'reason': ?_clip(reason, 255),
    'recipient': {
      'kind': recipientKind,
      'staff_user_id': ?staffUserId,
      'name': ?_clip(name, 150),
      'phone': ?_clip(phone, 32),
    },
  };

  static String? _clip(String? text, int max) {
    final t = text?.trim() ?? '';
    if (t.isEmpty) return null;
    return t.length > max ? t.substring(0, max) : t;
  }

  /// Hold a free table bill whose settle was refused (see
  /// [freeBillSettleHeld]), remembering the check version it was refused at.
  ///
  /// Called by the table-settling repository straight after it recorded the
  /// sale here; static so it needs no drain and tests can call it alone.
  /// `attempts` is left alone, as [_hold] leaves it: this was the till's own
  /// conversation, not a drain pass.
  static Future<void> holdFreeBillSettle(
    SqlDatabase db,
    DeploymentConfig config, {
    required String clientTransactionId,
    required int businessId,
    required int checkVersion,
    required String why,
  }) => db.runTx(config, (tx) async {
    final order = await tx.execute(
      Sql.named(
        'SELECT id FROM pos_orders '
        'WHERE client_transaction_id = @txn AND business_id = @business',
      ),
      parameters: {'txn': clientTransactionId, 'business': businessId},
    );
    if (order.isEmpty) return;
    final orderId = order.first[0]! as int;
    await tx.execute(
      Sql.named(
        'UPDATE pos_order_free_bills SET platform_check_version = @version '
        'WHERE order_id = @order',
      ),
      parameters: {'order': orderId, 'version': checkVersion},
    );
    await tx.execute(
      Sql.named('''
        UPDATE pos_outbox
           SET quarantined_at = now(), quarantine_code = @code,
               last_error = @error
         WHERE order_id = @order AND delivered_at IS NULL
      '''),
      parameters: {
        'order': orderId,
        'code': freeBillSettleHeld,
        'error':
            'Free bill closed on this till; the platform refused to settle the '
            'table ($why). Retried on every sync. The table may still show as '
            'open on other devices until it lands.',
      },
    );
  });

  /// The `last_error` on a row whose 2xx did not prove the platform wrote it.
  ///
  /// A captive portal, a proxy, a half-deployed backend: each can answer 200
  /// with a page, or with nothing, and before this the drain wrote
  /// `delivered_at` on the strength of the status alone — a sale the platform
  /// never saw, marked sent, never retried (D4). Deferred, never quarantined:
  /// the record is fine and the network is not, so the next pass on a real
  /// connection gets the real answer — and §007 idempotency makes the resend
  /// safe even if the platform did write it behind the page.
  static const malformedAck = 'MALFORMED_ACK';

  /// The `last_error` on a sale whose customer is still waiting to reach the
  /// platform (G2).
  ///
  /// The sale names the platform's id for its customer, never the local row
  /// number — a local id is meaningless there and could match somebody else's
  /// customer. A customer created at the counter during an outage has no
  /// platform id until its own record goes up, which the customer phase of
  /// the same pass normally does first; while it is still queued, the sale
  /// waits behind it. Deferred, never quarantined: nothing is wrong with
  /// either record.
  static const customerNotYetOnPlatform = 'CUSTOMER_NOT_YET_ON_PLATFORM';

  /// Whether a reply to `POST /api/pos/orders` proves the order exists there.
  ///
  /// The platform's own id is the proof, because it is the one field §006
  /// promises on both the 201 and the idempotent replay. The invoice number is
  /// deliberately not required: the contract makes it nullable, and refusing a
  /// genuine acceptance for lacking it would be a sale resent forever behind a
  /// server that had already said yes.
  static bool acknowledgesOrder(CloudReply reply) =>
      reply.ok && reply.parsed && reply.data['id'] is int;

  /// Whether a 2xx to a lifecycle endpoint proves anything at all: a JSON
  /// object. Most of these replies tell the till nothing it keeps, so there is
  /// no field to insist on — the customer's id is the exception, and it asks
  /// for it through its event's own `acknowledges`.
  static bool acknowledgesRecord(CloudReply reply) => reply.ok && reply.parsed;

  static String paymentClientId({
    required String orderClientId,
    required int paymentRowId,
  }) => const Uuid().v5(
    _namespace,
    'xorder-pos:payment:$orderClientId:$paymentRowId',
  );

  /// Which codes condemn the record rather than the moment.
  ///
  /// Everything else — feature disabled, subscription lapsed, terminal revoked
  /// (BE-A04 says queued records are still accepted; if a server rejects
  /// anyway, that is a fight to have later, not money to discard), rate limits,
  /// codes from a future backend — defers.
  static DrainAction classify(String? code) => switch (code) {
    'VALIDATION_FAILED' ||
    'IDEMPOTENCY_PAYLOAD_MISMATCH' ||
    'MENU_ITEM_NOT_FOUND' ||
    'BRANCH_NOT_IN_TENANT' ||
    'CUSTOMER_NOT_FOUND' ||
    // §010: the platform's counters say this refund would give back more than
    // the sale took, in quantity or in money. Time cannot cure that — the
    // ceiling only ever comes down — so retrying it forever would be a queue
    // that never empties behind a record that will never be accepted.
    'REFUND_EXCEEDS_SOLD' => DrainAction.quarantine,
    _ => DrainAction.defer,
  };

  /// The money revision in a pinned money payload (`pos_shifts.money_payload`:
  /// jsonb on PostgreSQL, text on SQLite), or null.
  static int? moneyRevisionOf(Object? payload) {
    final map = switch (payload) {
      final Map m => m,
      final String text => switch (_tryDecode(text)) {
        final Map m => m,
        _ => null,
      },
      _ => null,
    };
    return switch (map?['revision']) {
      final int r when r > 0 => r,
      final num r when r > 0 => r.toInt(),
      _ => null,
    };
  }

  static Object? _tryDecode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// The §006 request, as a pure function of local rows so it is testable
  /// without a database or a socket.
  ///
  /// `actingUserId` and `shiftClientId` are nullable per the 2026-09-02 v1
  /// relaxation: local rows can predate sign-in enforcement, and local shifts
  /// are not yet synced. The platform accepts and flags rather than rejects.
  static Map<String, Object?> buildOrderRequest({
    required String clientTransactionId,
    required int branchId,
    required String orderType,
    required String currency,
    required int exponent,
    required DateTime occurredAt,
    required int subtotalMinor,
    int discountMinor = 0,
    required int serviceMinor,
    required int vatMinor,
    required int totalMinor,
    required List<Map<String, Object?>> lines,
    required List<Map<String, Object?>> payments,
    int? tableId,
    int? actingUserId,
    String? shiftClientId,
    DateTime? catalogSyncedAt,
    Map<String, Object?>? orderDiscount,
    int? customerId,
    Map<String, Object?>? freeBill,
    int? moneyRevision,
  }) => {
    'client_transaction_id': clientTransactionId,
    'branch_id': branchId,
    'order_type': orderType,
    'table_id': tableId,
    // tax-change-safety (additive): left out when unknown, so a sale from a
    // shift opened before migration 71 is priced live, as before.
    'money_revision': ?moneyRevision,
    // The platform's id for the customer (G2); left out for a walk-in.
    'customer_id': ?customerId,
    'acting_user_id': actingUserId,
    'shift_client_id': shiftClientId,
    'created_at': occurredAt.toUtc().toIso8601String(),
    'priced_offline': true,
    'catalog_synced_at': catalogSyncedAt?.toUtc().toIso8601String(),
    'lines': lines,
    'order_discount': ?orderDiscount,
    'asserted_totals': {
      'subtotal_minor': subtotalMinor,
      'discount_minor': discountMinor,
      'charges_minor': serviceMinor,
      'tax_minor': vatMinor,
      'total_minor': totalMinor,
    },
    'payments': payments,
    // XORD-107. Left out entirely on every other sale, never sent as null:
    // the platform hashes the body into the idempotency key, and an ordinary
    // order must keep the payload — and the stored hash — it always had.
    'free_bill': ?freeBill,
    'currency': currency,
    'exponent': exponent,
  };

  /// One line of the §006 request.
  ///
  /// [clientLineId] is the till's own name for the line, and it is the LOCAL
  /// `pos_order_lines.id` as a string — required rather than optional because
  /// a line sent without one is a line no offline refund can ever address
  /// (§010: a refund line names itself by `client_line_id` when it has never
  /// seen `order_items.id`, which is every refund built during an outage).
  ///
  /// Not `line_key`. `TicketLine.keyFor` is `productId:sortedModifierIds` and
  /// `TicketEngine` merges only draft lines with the same key AND the same
  /// note, so one order legitimately holds two rows with the same key — a sent
  /// line plus a new draft of the same dish. The platform indexes
  /// `unique(order_id, client_line_id)`, so a key would make the second row a
  /// constraint failure on an order that is perfectly valid here.
  static Map<String, Object?> lineJson({
    required int? menuItemId,
    required String clientLineId,
    required String nameSnapshot,
    required List<int> optionIds,
    required int quantity,
    required int unitPriceMinor,
    String? note,
    Map<String, Object?>? discount,
    Map<String, Object?>? priceOverride,
  }) => {
    'client_line_id': clientLineId,
    'menu_item_id': menuItemId,
    // The variant option, when there is one, travels inside option_ids[] —
    // the 2026-09-02 amendment; the server resolves is_variant itself.
    'option_ids': optionIds,
    'quantity': quantity,
    'note': note,
    'name_snapshot': nameSnapshot,
    'unit_price_minor': unitPriceMinor,
    'discount': ?discount,
    'price_override': ?priceOverride,
  };

  /// The §010 request, a pure function of local rows for the same reason
  /// [buildOrderRequest] is one.
  ///
  /// [orderClientId] is the ORDER'S OWN `client_transaction_id`, never a
  /// platform id. §010 accepts either and detects a UUID by format, and the
  /// till's own key is the one it is certain of: the platform id arrives on the
  /// order's reply, which a refund written during the same outage has not seen.
  ///
  /// `kind` is always `refund`. The platform's `refund | void` axis asks
  /// whether a sale is being erased, and nothing reaches here to erase one — a
  /// local void takes no money, so §010 has nothing to record for it (the
  /// platform's order simply has no payments). `pos_refunds.kind`
  /// (`full | partial`) is a different question entirely, and the platform
  /// derives that one itself from its own counters.
  static Map<String, Object?> buildRefundRequest({
    required String clientTransactionId,
    required String orderClientId,
    required DateTime occurredAt,
    required List<Map<String, Object?>> lines,
    required List<Map<String, Object?>> tenders,
    String? reason,
    int? actingUserId,
    int? authorizedByUserId,
    String? shiftClientId,
    int? amountMinor,
  }) => {
    'client_transaction_id': clientTransactionId,
    'order_id': orderClientId,
    'kind': 'refund',
    'reason': reason,
    'acting_user_id': actingUserId,
    'authorized_by_user_id': authorizedByUserId,
    'shift_client_id': shiftClientId,
    'occurred_at': occurredAt.toUtc().toIso8601String(),
    'lines': lines,
    // A refund by amount (XORD-109): `lines` is empty and this is the money.
    // Left out entirely on a line refund, not sent as null — the platform
    // hashes it into the idempotency key only when present, so every line
    // refund keeps the payload, and the stored hash, it always had.
    'amount_minor': ?amountMinor,
    'tenders': tenders,
  };

  /// One line of the §010 request, addressed the way [lineJson] promised it
  /// would be — so the two together are the whole of the mapping that used to
  /// be missing.
  static Map<String, Object?> refundLineJson({
    required int orderLineId,
    required int quantity,
    required int amountMinor,
  }) => {
    'client_line_id': '$orderLineId',
    'quantity': quantity,
    'amount_minor': amountMinor,
  };

  /// XORD-152: the §006 report of a table sale, slimmed to what lets the
  /// platform key its lines (`PosOrderService::stampTableLineKeys`).
  ///
  /// Sent only for a sale the platform already holds, which it answers as a
  /// replay without reading anything but the lines. A table sale was settled
  /// through the table check and carries no payload hash, so a report without
  /// payments or totals is not a payload mismatch.
  static Map<String, Object?> tableSaleRelinkRequest({
    required String clientTransactionId,
    required int branchId,
    required String orderType,
    required int tableId,
    required DateTime occurredAt,
    required List<Map<String, Object?>> lines,
  }) => {
    'client_transaction_id': clientTransactionId,
    'branch_id': branchId,
    'order_type': orderType,
    'table_id': tableId,
    'created_at': occurredAt.toUtc().toIso8601String(),
    'lines': lines,
  };

  /// XORD-153: each refund line's `amount_minor` is the money that line hands
  /// back, so the lines add up to the tenders, as §010 checks
  /// (`PosRefundService`: "Refund tenders must equal the refund lines").
  ///
  /// `pos_refund_lines.line_total_minor` is the line's bare price. Service, and
  /// any VAT not already inside the price, sit on the refund's total only, so
  /// sending the bare price made every dine-in line refund refused. The total
  /// [totalMinor] is spread over the lines by their bare price, half-up, and
  /// the last line takes what is left, so the sum is exact.
  static List<Map<String, Object?>> spreadRefundTotal(
    List<Map<String, Object?>> lines,
    int totalMinor,
  ) {
    final weights = [for (final l in lines) l['amount_minor'] as int];
    final weight = weights.fold<int>(0, (sum, w) => sum + w);
    if (lines.isEmpty || weight <= 0 || totalMinor < 0) return lines;

    // Largest remainder: every line takes the whole part of its share, and
    // the units left over go one each to the lines with the biggest fraction
    // (the earlier line on a tie). Never negative, never more than one unit
    // from its exact share, and where the total is the bare sum every line
    // keeps exactly its own price.
    final shares = [for (final w in weights) w * totalMinor ~/ weight];
    final left = totalMinor - shares.fold<int>(0, (sum, v) => sum + v);
    final byFraction = [for (var i = 0; i < lines.length; i++) i]
      ..sort((a, b) {
        final fa = weights[a] * totalMinor % weight;
        final fb = weights[b] * totalMinor % weight;
        return fa != fb ? fb.compareTo(fa) : a.compareTo(b);
      });
    for (final i in byFraction.take(left)) {
      shares[i]++;
    }
    return [
      for (var i = 0; i < lines.length; i++)
        {...lines[i], 'amount_minor': shares[i]},
    ];
  }

  /// Drains causal lifecycle records around the sale queue.  A shift must
  /// exist before an order can name it; cash movements and refunds need the
  /// order/shift graph; a close comes last so the server computes the same
  /// drawer the terminal just closed.  This is the serial form of POS-BE-021's
  /// documented batch ordering and keeps one rejected record from holding
  /// money that follows it hostage.
  ///
  /// [restRefused] is set by a pass nobody asked for: see [_notResting].
  /// [platformAnswered] is false when this pass's heartbeat was answered by
  /// something else or by nobody: see [_attemptedAt].
  Future<DrainReport> run({
    bool restRefused = false,
    bool platformAnswered = true,
  }) async {
    // Kept as a cheap guard (pos-split-apps, stage 4), though in this app the
    // mode is always cloud: the drain is the one thing that sends money, and a
    // config built by hand — a tool, a test, a future caller — that says
    // offline must still drain nothing rather than trust its caller.
    if (!config.mode.syncsSalesToPlatform) return const DrainReport();

    final reports = <DrainReport>[];
    for (final phase in const [
      // Customers first, and before orders on purpose: a sale can name one,
      // and the platform has to know who they are before it is told what they
      // bought. Same reasoning as the shift, which must exist before an order
      // can name it.
      ['customer'],
      ['shift_open'],
      ['order'],
      ['cash_movement', 'refund'],
      ['shift_close'],
    ]) {
      final report = phase.first == 'order'
          ? await _drainOrders(
              restRefused: restRefused,
              platformAnswered: platformAnswered,
            )
          : await _drainLifecycle(
              phase,
              restRefused: restRefused,
              platformAnswered: platformAnswered,
            );
      reports.add(report);
      if (report.wentOffline || report.throttled) break;
    }

    return DrainReport(
      delivered: reports.fold(0, (sum, report) => sum + report.delivered),
      quarantined: reports.fold(0, (sum, report) => sum + report.quarantined),
      deferred: reports.fold(0, (sum, report) => sum + report.deferred),
      wentOffline: reports.any((report) => report.wentOffline),
      moreWaiting: reports.any((report) => report.moreWaiting),
      throttled: reports.any((report) => report.throttled),
      rested: restRefused ? await _restingCount() : 0,
    );
  }

  /// When a refused record was refused, for [_notResting]: never, when a proxy
  /// or a sign-in page spoke for a platform that was not there. That says
  /// nothing about the record, so it goes as soon as the platform is back.
  static String _attemptedAt(CloudReply reply, bool platformAnswered) =>
      platformAnswered || reply.parsed ? 'now()' : 'NULL';

  /// How many records [_notResting] leaves out: they are still owed, so the
  /// till must not go back to its four-hour rhythm over them. Counted after
  /// the pass, so one it refused itself is in here as well as in `deferred`.
  Future<int> _restingCount() async {
    final rows = await _db.query(config, '''
      SELECT
        (SELECT COUNT(*) FROM pos_outbox ob
          WHERE ob.delivered_at IS NULL AND ob.quarantined_at IS NULL
            AND NOT (ob.attempts = 0 OR ob.last_attempt_at IS NULL
                     OR ob.last_attempt_at < now() - interval '29 minutes')),
        (SELECT COUNT(*) FROM pos_sync_outbox e
          WHERE e.delivered_at IS NULL AND e.quarantined_at IS NULL
            AND NOT (e.attempts = 0 OR e.last_attempt_at IS NULL
                     OR e.last_attempt_at < now() - interval '29 minutes'))
      ''');
    return (rows.first[0] as int) + (rows.first[1] as int);
  }

  /// One pass: oldest first, stop on silence.
  Future<DrainReport> _drainOrders({
    required bool restRefused,
    required bool platformAnswered,
  }) async {

    final pending = await _db.query(config, '''
      SELECT ob.id, o.id, o.client_transaction_id, o.branch_id, o.order_type,
             o.table_id, o.currency, o.exponent, o.subtotal_minor,
             o.discount_minor, o.service_minor, o.vat_minor, o.total_minor,
             o.occurred_at, o.served_by, s.client_transaction_id,
             o.business_id, o.customer_id, c.platform_id,
             EXISTS (
               SELECT 1 FROM pos_sync_outbox e
                WHERE e.event_type = 'customer' AND e.source_id = o.customer_id
                  AND e.business_id = o.business_id
                  AND e.delivered_at IS NULL AND e.quarantined_at IS NULL
             ),
             s.money_payload
      FROM pos_outbox ob
      JOIN pos_orders o ON o.id = ob.order_id
      LEFT JOIN pos_shifts s ON s.id = o.shift_id
      LEFT JOIN pos_customers c ON c.id = o.customer_id
      WHERE ob.delivered_at IS NULL
        AND (ob.quarantined_at IS NULL OR ob.quarantine_code = @settleHeld)
        ${restRefused ? _notResting('ob') : ''}
      ORDER BY CASE WHEN ob.quarantined_at IS NULL THEN 0 ELSE 1 END,
               ob.enqueued_at
      LIMIT $passLimit
      ''', parameters: {'settleHeld': freeBillSettleHeld});

    var delivered = 0, quarantined = 0, deferred = 0;

    for (final row in pending) {
      final outboxId = row[0] as int;
      final orderId = row[1] as int;
      final clientTransactionId = row[2].toString();

      final freeBill = await _freeBillFor(orderId);

      // A free table bill the platform would not settle (XORD-107): the
      // settle is asked again first, and the order follows only once it has
      // landed — see [freeBillSettleHeld].
      if (freeBill != null && freeBill.heldSettle) {
        final settled = await _retryFreeBillSettle(
          outboxId: outboxId,
          tableId: row[5] as int?,
          clientTransactionId: clientTransactionId,
          actingUserId: row[14] as int?,
          freeBill: freeBill,
        );
        switch (settled) {
          case _SettleRetry.offline:
            return DrainReport(
              delivered: delivered,
              quarantined: quarantined,
              deferred: deferred,
              wentOffline: true,
            );
          case _SettleRetry.throttled:
            return DrainReport(
              delivered: delivered,
              quarantined: quarantined,
              deferred: deferred,
              throttled: true,
            );
          case _SettleRetry.stillHeld:
            quarantined++;
            continue;
          case _SettleRetry.settled:
            break;
        }
      }

      final payments = await _paymentsFor(
        orderId,
        clientTransactionId,
        businessId: row[16] as int,
      );
      if (payments.stranded.isNotEmpty) {
        await _hold(outboxId, payments.stranded);
        quarantined++;
        continue;
      }

      // G2: who the sale was for, by the platform's id. A customer still on
      // its way up holds the sale back a pass (see [customerNotYetOnPlatform]).
      // One that will never get there — its record held for a person, or
      // never queued — does not hold the money hostage: the sale goes without
      // a customer, as a walk-in would.
      final customerPlatformId = row[18] as int?;
      if (row[17] != null && customerPlatformId == null && readBool(row[19]) == true) {
        await _db.query(
          config,
          '''
          UPDATE pos_outbox
             SET last_attempt_at = now(), last_error = @error
           WHERE id = @id
          ''',
          parameters: {'id': outboxId, 'error': customerNotYetOnPlatform},
        );
        deferred++;
        continue;
      }

      final request = buildOrderRequest(
        clientTransactionId: clientTransactionId,
        branchId: row[3] as int,
        orderType: row[4] as String,
        tableId: row[5] as int?,
        currency: row[6] as String,
        exponent: row[7] as int,
        subtotalMinor: row[8] as int,
        discountMinor: row[9] as int,
        serviceMinor: row[10] as int,
        vatMinor: row[11] as int,
        totalMinor: row[12] as int,
        occurredAt: (row.dateTime(13)),
        actingUserId: row[14] as int?,
        shiftClientId: row[15]?.toString(),
        lines: await _linesFor(
          orderId,
          namingApprovers: true,
          cashierId: row[14] as int?,
        ),
        orderDiscount: await _orderDiscountFor(
          orderId,
          cashierId: row[14] as int?,
        ),
        payments: payments.sendable,
        customerId: customerPlatformId,
        freeBill: freeBill?.json,
        // tax-change-safety: the settings a counter sale was priced with are
        // its shift's pinned copy, so its revision is the one in that copy.
        // A table sale is priced with the live settings (as the platform
        // prices table checks) and names none.
        moneyRevision: row[5] == null ? moneyRevisionOf(row[20]) : null,
      );

      final reply = await api.submitOrder(request);

      if (reply.offline) {
        return DrainReport(
          delivered: delivered,
          quarantined: quarantined,
          deferred: deferred,
          wentOffline: true,
        );
      }

      // "Too many requests" is about the till's pace, not about this sale.
      if (reply.status == 429) {
        return DrainReport(
          delivered: delivered,
          quarantined: quarantined,
          deferred: deferred,
          throttled: true,
        );
      }

      // A 2xx that does not carry the order back is not a delivery (D4). Not
      // treated as offline either: something did answer, and stopping the
      // pass would let one portal page hold the whole backlog — while every
      // row it touches still counts the attempt, so a network that only ever
      // answers like this shows up as a climbing `attempts`, not as silence.
      if (reply.ok && !acknowledgesOrder(reply)) {
        await _db.query(
          config,
          '''
          UPDATE pos_outbox
             SET attempts = attempts + 1,
                 last_attempt_at = ${_attemptedAt(reply, platformAnswered)},
                 last_error = @error
           WHERE id = @id
          ''',
          parameters: {'id': outboxId, 'error': malformedAck},
        );
        deferred++;
        continue;
      }

      if (reply.ok) {
        final data = reply.data;
        final invoice = data['invoice_number'] as String?;
        // A free bill the platform booked as unpaid did not understand the
        // free bill — see [freeBillNotRecognised]. Delivered all the same.
        final unrecognised =
            freeBill != null &&
            data['settlement_status'] is String &&
            data['settlement_status'] != 'PAID';
        await _db.runTx(config, (tx) async {
          // One parameter map per statement, not one shared between the two.
          // The driver refuses a map carrying a variable its statement does
          // not name, and the shared map meant EVERY delivered sale threw here
          // — after the platform had accepted it. The sale was safe (§007
          // idempotency) and the queue never emptied: `delivered_at` was never
          // written, so the same sale was resent on every pass forever and the
          // "owed to the platform" count never came down.
          await tx.execute(
            Sql.named('''
              UPDATE pos_outbox
                 SET delivered_at = now(), attempts = attempts + 1,
                     last_attempt_at = now(), last_error = @note,
                     server_order_id = @serverId,
                     server_invoice_number = @invoice,
                     totals_mismatch = @mismatch,
                     quarantined_at = NULL, quarantine_code = NULL
               WHERE id = @id
            '''),
            parameters: {
              'id': outboxId,
              'serverId': data['id'] is int ? data['id'] : null,
              'invoice': invoice,
              // The server re-priced and disagreed. The order still exists on
              // both sides — this marks it for the reconciliation view, it
              // does not fail anything (POS-R081).
              'mismatch': data['totals_mismatch'] == true || unrecognised,
              'note': unrecognised
                  ? '$freeBillNotRecognised: the platform booked this free '
                        'bill as ${data['settlement_status']}. It has the '
                        'order but not that it was given away.'
                  : null,
            },
          );
          // The platform invoice is authoritative for later history and
          // reprints.  Keep the terminal's provisional sequence separately:
          // two offline tills can legitimately issue the same local reference,
          // so overwriting the locally unique `invoice_number` would turn a
          // successful sync into a constraint failure.
          //
          // The "only if there is one" guard is in Dart rather than in a
          // `WHERE @invoice IS NOT NULL`: in that position PostgreSQL has no
          // column to infer the parameter's type from and refuses the
          // statement outright (42P08), which is the second half of the same
          // defect as the shared parameter map above.
          if (invoice != null) {
            await tx.execute(
              Sql.named(
                'UPDATE pos_orders SET server_invoice_number = @invoice '
                'WHERE id = @order',
              ),
              parameters: {'order': orderId, 'invoice': invoice},
            );
          }
        });
        delivered++;
        continue;
      }

      final action = classify(reply.code);
      await _db.query(
        config,
        '''
        UPDATE pos_outbox
        SET attempts = attempts + 1, last_error = @error,
            last_attempt_at = ${_attemptedAt(reply, platformAnswered)}
            ${action == DrainAction.quarantine ? ', quarantined_at = now(), quarantine_code = @code' : ''}
        WHERE id = @id
        ''',
        parameters: {
          'id': outboxId,
          'error': reply.refusal,
          if (action == DrainAction.quarantine) 'code': reply.code,
        },
      );
      if (action == DrainAction.quarantine) {
        quarantined++;
      } else {
        deferred++;
      }
    }

    return DrainReport(
      delivered: delivered,
      quarantined: quarantined,
      deferred: deferred,
      // Either kind leaves the queue, so the next batch is a different one.
      moreWaiting:
          pending.length == passLimit && delivered + quarantined > 0,
    );
  }

  Future<DrainReport> _drainLifecycle(
    List<String> types, {
    required bool restRefused,
    required bool platformAnswered,
  }) async {
    // Unheld rows, plus the one hold time cures: a refund by amount that a
    // platform without the §010 amendment could not take (XORD-109). Unheld
    // rows go first, so a pile of held refunds cannot take the pass's room
    // from records that have not been tried at all. Kept out of the SQL as
    // comments: both engines' statement layers scan the text for quotes and
    // parameters, and prose is the wrong thing to make them parse.
    final pending = await _db.query(
      config,
      '''
      SELECT id, event_type, source_id, client_transaction_id
        FROM pos_sync_outbox e
       WHERE delivered_at IS NULL
         AND (quarantined_at IS NULL
              OR (event_type = 'refund' AND quarantine_code = @byAmountHeld))
         AND event_type = ANY(@types)
         ${restRefused ? _notResting('e') : ''}
       ORDER BY CASE WHEN quarantined_at IS NULL THEN 0 ELSE 1 END,
                enqueued_at
       LIMIT $passLimit
      ''',
      parameters: {'types': types, 'byAmountHeld': refundHasNoLines},
    );
    var delivered = 0, quarantined = 0, deferred = 0;

    for (final row in pending) {
      final eventId = row[0] as int;
      final eventType = row[1] as String;
      final sourceId = row[2] as int;
      final clientId = row[3].toString();
      final prepared = await _lifecycleEvent(
        eventType: eventType,
        sourceId: sourceId,
        clientTransactionId: clientId,
      );

      switch (prepared) {
        case _Held(:final code, :final message):
          await _quarantineLifecycle(eventId, code: code, message: message);
          quarantined++;

        case _Waiting(:final why):
          // `attempts` is left alone on purpose, exactly as [_hold] leaves it:
          // it counts conversations with the platform, and this record never
          // opened one. The cure is the next pass, once whatever it waits
          // behind has landed — so nothing here needs a person.
          await _db.query(
            config,
            'UPDATE pos_sync_outbox SET last_error = @error WHERE id = @id',
            parameters: {'id': eventId, 'error': why},
          );
          deferred++;

        case _Sendable(:final event):
          final reply = await event.send();
          if (reply.offline) {
            return DrainReport(
              delivered: delivered,
              quarantined: quarantined,
              deferred: deferred,
              wentOffline: true,
            );
          }
          if (reply.status == 429) {
            return DrainReport(
              delivered: delivered,
              quarantined: quarantined,
              deferred: deferred,
              throttled: true,
            );
          }
          // Same rule as the order path, same reason: a 2xx is only a
          // delivery when the body proves the platform wrote the record.
          if (reply.ok && !event.acknowledges(reply)) {
            await _db.query(
              config,
              '''
              UPDATE pos_sync_outbox
                 SET attempts = attempts + 1,
                     last_attempt_at = ${_attemptedAt(reply, platformAnswered)},
                     last_error = @error
               WHERE id = @id
              ''',
              parameters: {'id': eventId, 'error': malformedAck},
            );
            deferred++;
            continue;
          }
          if (reply.ok) {
            // One transaction, so "this was delivered" and whatever the reply
            // carried back about the record cannot end up disagreeing — the
            // same discipline the order path applies to its invoice number.
            final data = reply.data;
            await _db.runTx(config, (tx) async {
              // The hold is cleared with it: a refund by amount held for an
              // older platform (XORD-109) is delivered from a held row, and a
              // row that says both "delivered" and "held" would be counted as
              // stuck money in every heartbeat after.
              await tx.execute(
                Sql.named('''
                  UPDATE pos_sync_outbox
                     SET delivered_at = now(), attempts = attempts + 1,
                         last_attempt_at = now(), last_error = NULL,
                         quarantined_at = NULL, quarantine_code = NULL
                   WHERE id = @id
                '''),
                parameters: {'id': eventId},
              );
              await event.record?.call(tx, data);
            });
            delivered++;
            continue;
          }

          if (event.heldInstead?.call(reply) case final held?) {
            await _quarantineLifecycle(
              eventId,
              code: held.code,
              message: held.message,
              incrementAttempt: true,
            );
            quarantined++;
            continue;
          }

          final action = classify(reply.code);
          if (action == DrainAction.quarantine) {
            await _quarantineLifecycle(
              eventId,
              code: reply.code ?? 'REJECTED',
              message: reply.refusal,
              incrementAttempt: true,
            );
            quarantined++;
          } else {
            await _db.query(
              config,
              '''
              UPDATE pos_sync_outbox
                 SET attempts = attempts + 1,
                     last_attempt_at = ${_attemptedAt(reply, platformAnswered)},
                     last_error = @error
               WHERE id = @id
              ''',
              parameters: {
                'id': eventId,
                'error': reply.refusal,
              },
            );
            deferred++;
          }
      }
    }
    return DrainReport(
      delivered: delivered,
      quarantined: quarantined,
      deferred: deferred,
      // Either kind leaves the queue, so the next batch is a different one.
      moreWaiting:
          pending.length == passLimit && delivered + quarantined > 0,
    );
  }

  /// What one queued lifecycle row turned into, before a word was said to the
  /// platform.
  ///
  /// An event type this build does not know quarantines rather than defers,
  /// which is the opposite of the rule for an unknown *error* code — and
  /// deliberately so. An unknown code comes from a newer server and the record
  /// is fine; an unknown `event_type` in our own queue means something wrote a
  /// row this code cannot build a request from, and no amount of waiting will
  /// teach it how.
  Future<_Prepared> _lifecycleEvent({
    required String eventType,
    required int sourceId,
    required String clientTransactionId,
  }) async => switch (eventType) {
    'shift_open' => _sendableOrHeld(
      eventType,
      await _shiftOpenEvent(sourceId, clientTransactionId),
    ),
    'shift_close' =>
      await _shiftCloseWaiting(sourceId) ??
          _sendableOrHeld(
            eventType,
            await _shiftCloseEvent(sourceId, clientTransactionId),
          ),
    'cash_movement' => _sendableOrHeld(
      eventType,
      await _cashMovementEvent(sourceId, clientTransactionId),
    ),
    'customer' => _sendableOrHeld(
      eventType,
      await _customerEvent(sourceId, clientTransactionId),
    ),
    'refund' => await _refundEvent(sourceId, clientTransactionId),
    _ => _sendableOrHeld(eventType, null),
  };

  /// The shared answer for the three record types whose only local failure is
  /// "the source row no longer carries a complete payload".
  static _Prepared _sendableOrHeld(String eventType, _LifecycleEvent? event) =>
      event == null
      ? _Held(
          code: 'LOCAL_SOURCE_MISSING',
          message:
              'The local ${eventType.replaceAll('_', ' ')} source row no '
              'longer has a complete platform payload. It was not sent.',
        )
      : _Sendable(event);

  /// A customer created at the counter (POS-BE-014).
  ///
  /// **The reply is worth keeping**, unlike a shift's: it carries the
  /// platform's own customer id, and writing it back is what lets a sale
  /// uploaded afterwards name the person the dashboard already knows rather
  /// than a local row number that means nothing there.
  ///
  /// Only rows that have never been delivered are queued, so a customer who
  /// came DOWN in a bundle is never sent back up — they already have a
  /// `platform_id`, and re-posting them would be a write the platform has to
  /// resolve for no reason.
  Future<_LifecycleEvent?> _customerEvent(
    int sourceId,
    String clientTransactionId,
  ) async {
    final rows = await _db.query(
      config,
      'SELECT name, phone, email, address, client_transaction_id '
      'FROM pos_customers WHERE id = @id',
      parameters: {'id': sourceId},
    );
    if (rows.isEmpty || rows.first[4]?.toString() != clientTransactionId) {
      return null;
    }

    final row = rows.first;
    final request = <String, Object?>{
      'client_transaction_id': clientTransactionId,
      'name': row[0] as String,
      'phone': row[1] as String,
      'email': row[2] as String?,
      'address': row[3] as String?,
    };

    return _LifecycleEvent(
      request: request,
      send: () => api.createCustomer(request),
      // The id is the point of sending a customer at all. Marked delivered
      // without one, the row is never resent and `platform_id` is never
      // written — permanently, since a delivered row is never looked at
      // again — so the customer stays a local row number to the platform.
      // Requiring only a JSON object would have let `{}` do exactly that.
      acknowledges: (reply) =>
          acknowledgesRecord(reply) && reply.data['id'] is int,
      record: (tx, data) async {
        if (data['id'] case final int platformId) {
          await tx.execute(
            Sql.named(
              'UPDATE pos_customers SET platform_id = @platform '
              'WHERE id = @id',
            ),
            parameters: {'platform': platformId, 'id': sourceId},
          );
        }
      },
    );
  }

  Future<_LifecycleEvent?> _shiftOpenEvent(
    int sourceId,
    String clientTransactionId,
  ) async {
    final rows = await _db.query(
      config,
      '''
      SELECT branch_id, opened_by, opened_at, opening_float_minor,
             client_transaction_id
        FROM pos_shifts WHERE id = @id
      ''',
      parameters: {'id': sourceId},
    );
    if (rows.isEmpty || rows.first[4]?.toString() != clientTransactionId) {
      return null;
    }
    final row = rows.first;
    final request = <String, Object?>{
      'client_transaction_id': clientTransactionId,
      'branch_id': row[0] as int,
      'acting_user_id': row[1] as int,
      'opened_at': (row.dateTime(2)).toUtc().toIso8601String(),
      'opening_float_minor': row[3] as int,
    };
    return _LifecycleEvent(request: request, send: () => api.openShift(request));
  }

  /// The platform's cap on `variance_reason` (`CloseShiftRequest`).
  static const _varianceReasonMax = 255;

  /// What goes out as a shift close's `variance_reason`.
  ///
  /// The cashier's own note when there is one. The till has no field for a note
  /// today, so most closes have none, and then the reason is the till's own
  /// figures: that is a fact the platform can set against its own, which is
  /// what a reason is for. It is sent even when the till saw no variance — the
  /// platform's expected cash comes from the sales it attributed to the shift,
  /// and the two can disagree while the till's count balances.
  ///
  /// Never empty and never longer than the platform accepts.
  static String shiftCloseReason({
    required String? note,
    required int countedMinor,
    required int expectedMinor,
    required int varianceMinor,
  }) {
    final trimmed = note?.trim() ?? '';
    final reason = trimmed.isNotEmpty
        ? trimmed
        : 'No cashier note. Till closed with counted $countedMinor against '
              'expected $expectedMinor (variance $varianceMinor, minor units).';
    // Characters, as the platform counts them, not UTF-16 units: an Arabic or
    // emoji note cut by `substring` could end in half a character.
    final characters = reason.runes;
    return characters.length <= _varianceReasonMax
        ? reason
        : String.fromCharCodes(characters.take(_varianceReasonMax));
  }

  /// Why a shift's close must wait a pass, or null when it may go.
  ///
  /// XORD-066: one pass sends at most [passLimit] sales, then the close. The
  /// platform puts a sale on a shift only while that shift is open, so a close
  /// sent ahead of the shift's last sales leaves them off the platform's shift
  /// and its expected cash wrong. The close therefore waits until every sale,
  /// cash movement and refund of **this** shift, and its own opening, has
  /// landed. Self-healing, like a refund waiting for its sale: the next pass
  /// sends them, and the close goes after.
  ///
  /// A record held for a person does not hold the close as well: the shift
  /// would then stay open on the platform until somebody found that record,
  /// and nobody looks for a close. The held record is on the till's sync
  /// screen either way. The same goes for the two kinds of record that are
  /// pending but will not move on their own: a refund whose sale is held (it
  /// waits for that sale, see [_refundEvent]), and anything the platform has
  /// already answered "not now" to [closeWaitsForAttempts] times.
  Future<_Waiting?> _shiftCloseWaiting(int shiftId) async {
    final rows = await _db.query(
      config,
      '''
      SELECT
        (SELECT COUNT(*) FROM pos_outbox ob
           JOIN pos_orders o ON o.id = ob.order_id
          WHERE o.shift_id = @id
            AND ob.delivered_at IS NULL AND ob.quarantined_at IS NULL
            AND ob.attempts < @stuck),
        (SELECT COUNT(*) FROM pos_sync_outbox e
           JOIN pos_cash_movements m ON m.id = e.source_id
          WHERE e.event_type = 'cash_movement' AND m.shift_id = @id
            AND e.delivered_at IS NULL AND e.quarantined_at IS NULL
            AND e.attempts < @stuck),
        (SELECT COUNT(*) FROM pos_sync_outbox e
           JOIN pos_refunds r ON r.id = e.source_id
          WHERE e.event_type = 'refund' AND r.shift_id = @id
            AND e.delivered_at IS NULL AND e.quarantined_at IS NULL
            AND e.attempts < @stuck
            AND NOT EXISTS (
              SELECT 1 FROM pos_outbox held
               WHERE held.order_id = r.order_id
                 AND held.quarantined_at IS NOT NULL)),
        (SELECT COUNT(*) FROM pos_sync_outbox e
          WHERE e.event_type = 'shift_open' AND e.source_id = @id
            AND e.delivered_at IS NULL AND e.quarantined_at IS NULL
            AND e.attempts < @stuck)
      ''',
      parameters: {'id': shiftId, 'stuck': closeWaitsForAttempts},
    );
    final row = rows.first;
    final sales = row[0] as int;
    final others = (row[1] as int) + (row[2] as int) + (row[3] as int);
    if (sales == 0 && others == 0) return null;
    return _Waiting(
      'Waiting for $sales sale(s) and $others other record(s) of this shift '
      'to reach the platform before closing it there. Nothing was sent.',
    );
  }

  Future<_LifecycleEvent?> _shiftCloseEvent(
    int sourceId,
    String clientTransactionId,
  ) async {
    final rows = await _db.query(
      config,
      '''
      SELECT client_transaction_id, close_client_transaction_id, closed_by,
             closed_at, counted_cash_minor, expected_cash_minor,
             variance_minor, closing_note
        FROM pos_shifts WHERE id = @id
      ''',
      parameters: {'id': sourceId},
    );
    if (rows.isEmpty ||
        rows.first[0] == null ||
        rows.first[1]?.toString() != clientTransactionId ||
        rows.first[2] == null ||
        rows.first[3] == null ||
        rows.first[4] == null ||
        rows.first[5] == null ||
        rows.first[6] == null) {
      return null;
    }
    final row = rows.first;
    final shiftClientId = row[0].toString();
    final request = <String, Object?>{
      'client_transaction_id': clientTransactionId,
      'acting_user_id': row[2] as int,
      'closed_at': (row.dateTime(3)).toUtc().toIso8601String(),
      'counted_cash_minor': row[4] as int,
      // Always sent. The platform works out its own expected cash and answers
      // 422 to a count that differs from it unless a reason comes with it;
      // this drain quarantines a 422, so a close sent without one that the
      // platform disagreed with would stay open on the dashboard for good.
      'variance_reason': shiftCloseReason(
        note: row[7] as String?,
        countedMinor: row[4] as int,
        expectedMinor: row[5] as int,
        varianceMinor: row[6] as int,
      ),
    };
    return _LifecycleEvent(
      request: request,
      send: () => api.closeShift(shiftClientId, request),
    );
  }

  Future<_LifecycleEvent?> _cashMovementEvent(
    int sourceId,
    String clientTransactionId,
  ) async {
    final rows = await _db.query(
      config,
      '''
      SELECT m.client_transaction_id, s.client_transaction_id, m.kind,
             m.amount_minor, reason.code, m.note, m.user_id, m.occurred_at,
             m.approved_by_id
        FROM pos_cash_movements m
        JOIN pos_shifts s ON s.id = m.shift_id
        LEFT JOIN pos_reason_codes reason ON reason.id = m.reason_id
       WHERE m.id = @id
      ''',
      parameters: {'id': sourceId},
    );
    if (rows.isEmpty ||
        rows.first[0]?.toString() != clientTransactionId ||
        rows.first[1] == null) {
      return null;
    }
    final row = rows.first;
    final kind = row[2] as String;
    final direction = switch (kind) {
      'pay_in' || 'float_adjust' => 'in',
      'pay_out' => 'out',
      _ => null,
    };
    if (direction == null) return null;
    final request = <String, Object?>{
      'client_transaction_id': clientTransactionId,
      'shift_client_id': row[1].toString(),
      'direction': direction,
      'amount_minor': row[3] as int,
      'reason': row[4] as String?,
      'reference': row[5] as String?,
      'acting_user_id': row[6] as int,
      // POS-BE-039: the supervisor who approved it, when one was asked.
      'authorized_by_user_id': ?(row[8] as int?),
      'occurred_at': (row.dateTime(7)).toUtc().toIso8601String(),
    };
    return _LifecycleEvent(
      request: request,
      send: () => api.recordCashMovement(request),
    );
  }

  /// One queued refund as §010's request — or the local reason it is not going
  /// on this pass.
  ///
  /// **A refund can never precede its sale.** §010 resolves `order_id` against
  /// the platform's own orders, so a refund sent while its sale is still in
  /// `pos_outbox` earns a 422 for a fact that is about to stop being true.
  /// It waits instead: the phase order in [run] already sends orders first, so
  /// the usual case is that the sale went out moments ago in the same pass, and
  /// the wait only bites when the sale is held or the pass ran out of room.
  Future<_Prepared> _refundEvent(
    int sourceId,
    String clientTransactionId,
  ) async {
    final rows = await _db.query(
      config,
      '''
      SELECT r.client_refund_id, o.client_transaction_id, reason.code, r.note,
             r.refunded_by, r.approved_by_id, shift.client_transaction_id,
             r.occurred_at, r.business_id,
             sale.id, sale.delivered_at, sale.quarantined_at, r.total_minor,
             o.id, o.branch_id, o.order_type, o.table_id, o.occurred_at
        FROM pos_refunds r
        JOIN pos_orders o ON o.id = r.order_id
        LEFT JOIN pos_shifts shift ON shift.id = r.shift_id
        LEFT JOIN pos_reason_codes reason ON reason.id = r.reason_id
        ${_db.dialect == SqlDialect.sqlite ? '''
        LEFT JOIN pos_outbox sale ON sale.id = (
          SELECT ob.id FROM pos_outbox ob
           WHERE ob.order_id = o.id
           ORDER BY ob.id
           LIMIT 1)''' : '''
        LEFT JOIN LATERAL (
          SELECT ob.id, ob.delivered_at, ob.quarantined_at
            FROM pos_outbox ob
           WHERE ob.order_id = o.id
           ORDER BY ob.id
           LIMIT 1
        ) sale ON true'''}
       WHERE r.id = @id
      ''',
      parameters: {'id': sourceId},
    );
    if (rows.isEmpty || rows.first[0]?.toString() != clientTransactionId) {
      return _sendableOrHeld('refund', null);
    }
    final row = rows.first;

    if (row[9] == null) {
      return const _Held(
        code: 'SALE_NEVER_QUEUED',
        message:
            'The sale this refund reverses was never queued for the platform, '
            'so the platform has no order for it to name. Held for a person: '
            'the refund is recorded in this database and the money did leave '
            'the drawer.',
      );
    }
    if (row[10] == null) {
      return _Waiting(
        row[11] == null
            ? 'Waiting for the sale this refund reverses to reach the '
                  'platform. Nothing was sent.'
            // Self-healing on purpose rather than quarantined alongside the
            // sale: whoever unsticks the sale should not then have to find
            // this row too.
            : 'The sale this refund reverses is held for a person. This '
                  'refund goes as soon as that sale does.',
      );
    }

    final lines = await _refundLinesFor(sourceId);
    // No lines is a refund by amount (XORD-109): sent as the refund's own
    // total, never as the sum of the tenders below — the platform checks that
    // the tenders add up to this, and a number derived from them would make
    // that check prove nothing.
    final byAmount = lines.isEmpty;

    final tenders = await _refundTendersFor(
      sourceId,
      businessId: row[8] as int,
    );
    if (tenders.stranded.isNotEmpty) {
      return _Held(
        code: tenderNotFromPlatform,
        message:
            'Not sent: handed back by ${tenders.stranded.join(', ')}, which '
            'the platform did not send this till. The platform would refuse '
            'it, or book it against a different payment method — and a card '
            'refund booked as cash is a drawer that is short. Held for a '
            'person.',
      );
    }

    final request = buildRefundRequest(
      clientTransactionId: clientTransactionId,
      orderClientId: row[1].toString(),
      // The coded reason, which is the axis the platform reports on. The free
      // note stays local: §010 has one `reason` string, and gluing the two
      // together would make every grouped refund report a list of one.
      reason: row[2] as String? ?? row[3] as String?,
      // The local staff id IS the platform's user id on a cloud till — the
      // bootstrap seeder writes `pos_users` under the platform's own ids, and
      // the order path already sends `served_by` on that basis.
      actingUserId: row[4] as int?,
      authorizedByUserId: row[5] as int?,
      shiftClientId: row[6]?.toString(),
      occurredAt: row.dateTime(7),
      lines: byAmount ? lines : spreadRefundTotal(lines, row[12] as int),
      amountMinor: byAmount ? row[12] as int : null,
      tenders: tenders.sendable,
    );

    // XORD-152, for sales already settled: a table's lines reach the platform
    // round by round, without this till's line keys, and the platform only
    // learns the keys from the sale's report. A sale reported before the
    // platform could take them stays unkeyed, so its line refund is "not on
    // that order". Reporting the sale again first lets the platform key it;
    // the platform answers a known sale as a replay and changes nothing else.
    final tableId = row[16] as int?;
    final relink = !byAmount && tableId != null
        ? tableSaleRelinkRequest(
            clientTransactionId: row[1].toString(),
            branchId: row[14] as int,
            orderType: row[15] as String,
            tableId: tableId,
            occurredAt: row.dateTime(17),
            lines: await _linesFor(row[13] as int),
          )
        : null;

    return _Sendable(
      _LifecycleEvent(
        request: request,
        send: () async {
          if (relink != null) {
            final linked = await api.submitOrder(relink);
            // A relink that never arrived, or a platform that could not
            // answer it, would leave the sale unkeyed and the refund refused
            // for good. Wait for the next pass instead; a refusal is let
            // through, and the refund's own reply says what it means.
            final status = linked.status;
            if (linked.offline) return const CloudReply.offline();
            if (status != null && (status >= 500 || status == 429)) {
              return linked;
            }
          }
          return api.submitRefund(request);
        },
        heldInstead: byAmount
            ? (reply) => refusesRefundByAmount(reply)
                  ? const _Held(
                      code: refundHasNoLines,
                      message:
                          'This refund was given as an amount off the bill, '
                          'and the platform this till talks to does not take '
                          'a refund by amount yet. Held, not dropped: it is '
                          'sent again on every sync and goes as soon as the '
                          'platform is updated.',
                    )
                  : null
            : null,
        // The platform's credit note number, kept exactly as the platform's
        // invoice number is kept on a sale: it is what an auditor asks for,
        // and it is drawn from the platform's own `CN-` sequence, so the till
        // cannot derive it.
        record: (tx, data) async {
          final number = data['credit_note_number'] as String?;
          if (number == null) return;
          await tx.execute(
            Sql.named(
              'UPDATE pos_refunds SET server_credit_note_number = @number '
              'WHERE id = @refund',
            ),
            parameters: {'refund': sourceId, 'number': number},
          );
        },
      ),
    );
  }

  /// The §010 `lines[]`, addressed by the local line id.
  Future<List<Map<String, Object?>>> _refundLinesFor(int refundId) async {
    final rows = await _db.query(
      config,
      'SELECT order_line_id, quantity, line_total_minor '
      'FROM pos_refund_lines WHERE refund_id = @refund ORDER BY id',
      parameters: {'refund': refundId},
    );
    return [
      for (final row in rows)
        refundLineJson(
          orderLineId: row[0] as int,
          quantity: row[1] as int,
          amountMinor: row[2] as int,
        ),
    ];
  }

  /// The §010 `tenders[]`, plus the ones that cannot be sent.
  ///
  /// Identical reasoning to [_paymentsFor], applied to money going the other
  /// way: `pos_refund_payments.tender_type_id` is the LOCAL row id, and only
  /// its `platform_id` means anything to the platform. One stranded tender
  /// holds the whole refund, because §010 requires the tenders to balance the
  /// lines — half of them would be refused anyway, and a refund recorded short
  /// would understate what a shift handed back.
  Future<({List<Map<String, Object?>> sendable, List<String> stranded})>
  _refundTendersFor(int refundId, {required int businessId}) async {
    final rows = await _db.query(
      config,
      'SELECT t.platform_id, p.amount_minor, p.tender_type_id, p.label '
      'FROM pos_refund_payments p '
      'LEFT JOIN pos_tender_types t '
      '  ON t.id = p.tender_type_id AND t.business_id = @restaurant '
      'WHERE p.refund_id = @refund ORDER BY p.id',
      parameters: {'refund': refundId, 'restaurant': businessId},
    );
    return (
      sendable: [
        for (final row in rows)
          if (row[0] case final int platformId)
            {'tender_type_id': platformId, 'amount_minor': row[1] as int},
      ],
      stranded: [
        for (final row in rows)
          if (row[0] == null) '${row[3]} (payment method ${row[2]} on this till)',
      ],
    );
  }

  Future<void> _quarantineLifecycle(
    int eventId, {
    required String code,
    required String message,
    bool incrementAttempt = false,
  }) => _db.query(
    config,
    '''
    UPDATE pos_sync_outbox
       SET quarantined_at = now(), quarantine_code = @code, last_error = @error
           ${incrementAttempt ? ', attempts = attempts + 1, last_attempt_at = now()' : ''}
     WHERE id = @id
    ''',
    parameters: {'id': eventId, 'code': code, 'error': message},
  );

  /// POS-BE-039: who allowed a discount or a price change the sale's own
  /// cashier may not make, as the platform is told it: a map to spread into
  /// the discount or the override. Empty when it was the cashier's own doing, or
  /// nobody was signed in (stored as 0).
  static Map<String, Object?> approverJson(int? staffId, int? cashierId) =>
      staffId == null || staffId <= 0 || staffId == cashierId
      ? const {}
      : {'approved_by_user_id': staffId};

  /// The person who answers for the discounts matching [where]: the supervisor
  /// who approved one, else whoever applied it (a manager can discount a ticket
  /// a cashier then closes). The wire has room for one per amount, so where
  /// several discounts were summed it is the latest approval; every row keeps
  /// its own names on the till.
  static String _discountApprover(String where) =>
      '''
             (SELECT coalesce(a.approved_by_id, a.applied_by)
                FROM pos_order_discounts a
               WHERE $where
               ORDER BY CASE WHEN a.approved_by_id IS NULL THEN 1 ELSE 0 END,
                        a.id DESC
               LIMIT 1)''';

  /// [namingApprovers] adds who allowed each discount and price change, unless
  /// it was [cashierId].
  Future<List<Map<String, Object?>>> _linesFor(
    int orderId, {
    bool namingApprovers = false,
    int? cashierId,
  }) async {
    Map<String, Object?> approver(Object? staffId) => namingApprovers
        ? approverJson(staffId as int?, cashierId)
        : const {};
    final rows = await _db.query(
      config,
      _db.dialect == SqlDialect.sqlite
          // No LATERAL on SQLite: the discount sums grouped per line, and the
          // latest price override joined by its id. Same columns, same order.
          ? '''
      SELECT l.menu_item_id, l.name_snapshot, l.modifier_ids, l.quantity,
             l.unit_price_minor, l.note,
             coalesce(discount.amount_minor, 0), discount.reason,
             ov.unit_price_after_minor, ov_reason.code, l.id,
             coalesce(ov.approved_by_id, ov.user_id),
${_discountApprover('a.order_line_id = l.id')}
        FROM pos_order_lines l
        LEFT JOIN (
          SELECT d.order_line_id, sum(d.amount_minor) AS amount_minor,
                 min(reason.code) AS reason
            FROM pos_order_discounts d
            LEFT JOIN pos_reason_codes reason ON reason.id = d.reason_id
           GROUP BY d.order_line_id
        ) discount ON discount.order_line_id = l.id
        LEFT JOIN pos_order_line_events ov ON ov.id = (
          SELECT e.id FROM pos_order_line_events e
           WHERE e.order_line_id = l.id AND e.event = 'price_overridden'
           ORDER BY e.occurred_at DESC, e.id DESC
           LIMIT 1)
        LEFT JOIN pos_reason_codes ov_reason ON ov_reason.id = ov.reason_id
       WHERE l.order_id = @order
       ORDER BY l.id
      '''
          : '''
      SELECT l.menu_item_id, l.name_snapshot, l.modifier_ids, l.quantity,
             l.unit_price_minor, l.note,
             coalesce(discount.amount_minor, 0)::bigint, discount.reason,
             override.unit_price_minor, override.reason, l.id,
             override.approver,
${_discountApprover('a.order_line_id = l.id')}
        FROM pos_order_lines l
        LEFT JOIN LATERAL (
          SELECT sum(d.amount_minor)::bigint AS amount_minor,
                 min(reason.code) AS reason
            FROM pos_order_discounts d
            LEFT JOIN pos_reason_codes reason ON reason.id = d.reason_id
           WHERE d.order_line_id = l.id
        ) discount ON true
        LEFT JOIN LATERAL (
          SELECT e.unit_price_after_minor AS unit_price_minor,
                 reason.code AS reason,
                 coalesce(e.approved_by_id, e.user_id) AS approver
            FROM pos_order_line_events e
            LEFT JOIN pos_reason_codes reason ON reason.id = e.reason_id
           WHERE e.order_line_id = l.id AND e.event = 'price_overridden'
           ORDER BY e.occurred_at DESC, e.id DESC
           LIMIT 1
        ) override ON true
       WHERE l.order_id = @order
       ORDER BY l.id
      ''',
      parameters: {'order': orderId},
    );
    return [
      for (final row in rows)
        lineJson(
          menuItemId: row[0] as int?,
          // What `pos_refund_lines.order_line_id` references, as a string, so
          // a refund of this line is a straight projection rather than a
          // lookup the till cannot do offline.
          clientLineId: '${row[10]}',
          nameSnapshot: row[1] as String,
          optionIds: [
            if (row.list(2) case final ids?)
              for (final id in ids)
                if (id is int) id,
          ],
          quantity: row[3] as int,
          unitPriceMinor: row[4] as int,
          note: row[5] as String?,
          discount: (row[6] as int) == 0
              ? null
              : {
                  'amount_minor': row[6] as int,
                  'reason': row[7] as String?,
                  ...approver(row[12]),
                },
          priceOverride: row[8] == null
              ? null
              : {
                  'unit_price_minor': row[8] as int,
                  'reason': row[9] as String?,
                  ...approver(row[11]),
                },
        ),
    ];
  }

  /// The platform's v1 envelope has one order-level discount object.  The
  /// local ledger can retain multiple component discounts (and their separate
  /// approvals), so their total is sent as the financial assertion while the
  /// component rows remain available locally for audit.
  Future<Map<String, Object?>?> _orderDiscountFor(
    int orderId, {
    int? cashierId,
  }) async {
    final rows = await _db.query(
      config,
      '''
      SELECT coalesce(sum(d.amount_minor), 0)::bigint, min(reason.code),
${_discountApprover('a.order_id = @order AND a.order_line_id IS NULL')}
        FROM pos_order_discounts d
        LEFT JOIN pos_reason_codes reason ON reason.id = d.reason_id
       WHERE d.order_id = @order AND d.order_line_id IS NULL
      ''',
      parameters: {'order': orderId},
    );
    final amount = rows.first[0] as int;
    if (amount == 0) return null;
    return {
      'amount_minor': amount,
      'reason': rows.first[1] as String?,
      ...approverJson(rows.first[2] as int?, cashierId),
    };
  }

  /// The order's free bill (XORD-107) as the wire wants it, or null.
  ///
  /// `reason` is what the supervisor typed, else the reason's English name:
  /// the platform keeps it as text, and the code alone reads as a key.
  Future<_FreeBillRow?> _freeBillFor(int orderId) async {
    final rows = await _db.query(
      config,
      '''
      SELECT f.approved_by, f.reason_code, f.note, r.name_en,
             f.recipient_kind, f.recipient_user_id, f.recipient_name,
             f.recipient_phone, f.platform_check_version, ob.quarantine_code
        FROM pos_order_free_bills f
        LEFT JOIN pos_reason_codes r ON r.id = f.reason_id
        LEFT JOIN pos_outbox ob ON ob.order_id = f.order_id
                               AND ob.delivered_at IS NULL
       WHERE f.order_id = @order
      ''',
      parameters: {'order': orderId},
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final kind = row[4] as String;
    return _FreeBillRow(
      json: freeBillJson(
        approvedByUserId: row[0] as int,
        reasonCode: row[1] as String,
        reason: (row[2] as String?) ?? (row[3] as String?),
        recipientKind: kind,
        staffUserId: row[5] as int?,
        name: row[6] as String?,
        phone: kind == 'customer' ? row[7] as String? : null,
      ),
      checkVersion: row[8] as int?,
      // The quarantine code is the usual sign; a refused version with no
      // code is the same bill from a till that died between recording the
      // sale and holding it (see [FreeBill.settleRefusedAtVersion]).
      heldSettle:
          row[9] == freeBillSettleHeld || (row[8] != null && row[9] == null),
    );
  }

  /// Ask the platform again to settle a free table bill it refused (see
  /// [freeBillSettleHeld]). Same request as the till's own, against the same
  /// check version, under the same idempotency key.
  Future<_SettleRetry> _retryFreeBillSettle({
    required int outboxId,
    required int? tableId,
    required String clientTransactionId,
    required int? actingUserId,
    required _FreeBillRow freeBill,
  }) async {
    final version = freeBill.checkVersion;
    if (tableId == null || version == null || actingUserId == null) {
      // Nothing to retry against: a person decides.
      await _db.query(
        config,
        '''
        UPDATE pos_outbox
           SET quarantine_code = @code, last_error = @error
         WHERE id = @id
        ''',
        parameters: {
          'id': outboxId,
          'code': freeBillCheckChanged,
          'error':
              'A held free table bill with no table, check version or '
              'cashier to settle it as. Held for a person.',
        },
      );
      return _SettleRetry.stillHeld;
    }
    // The discounts that make the table 0 on the platform, first. The
    // version they produce is written down before the settle is asked, so a
    // settle that fails now is asked again at that version, not at one the
    // discounts have already moved past.
    var settleAt = version;
    final landed = await landTableDiscounts?.call(tableId, version);
    if (landed != null && landed != version) {
      await _db.query(
        config,
        'UPDATE pos_order_free_bills SET platform_check_version = @version '
        'WHERE order_id = (SELECT order_id FROM pos_outbox WHERE id = @id)',
        parameters: {'id': outboxId, 'version': landed},
      );
      settleAt = landed;
    }
    final reply = await api.settleTable(tableId, {
      'check_version': settleAt,
      'client_transaction_id': clientTransactionId,
      'acting_user_id': actingUserId,
      'payments': const <Object?>[],
      'free_bill': freeBill.json,
    });
    if (reply.offline) return _SettleRetry.offline;
    if (reply.status == 429) return _SettleRetry.throttled;
    if (reply.ok && reply.parsed) {
      // The settle wrote the order; the create that follows is a replay.
      // The refused version goes too, or a create that fails this pass would
      // send the settle again on the next.
      await _db.query(
        config,
        '''
        UPDATE pos_outbox
           SET quarantined_at = NULL, quarantine_code = NULL,
               last_error = NULL
         WHERE id = @id
        ''',
        parameters: {'id': outboxId},
      );
      await _db.query(
        config,
        'UPDATE pos_order_free_bills SET platform_check_version = NULL '
        'WHERE order_id = (SELECT order_id FROM pos_outbox WHERE id = @id)',
        parameters: {'id': outboxId},
      );
      return _SettleRetry.settled;
    }
    final changed = reply.status == 409;
    await _db.query(
      config,
      '''
      UPDATE pos_outbox
         SET attempts = attempts + 1, last_attempt_at = now(),
             quarantine_code = @code, last_error = @error
       WHERE id = @id
      ''',
      parameters: {
        'id': outboxId,
        // Anything but a 409 keeps it on the retried hold: a refusal this
        // build does not know is still not a reason to lose the bill.
        'code': changed ? freeBillCheckChanged : freeBillSettleHeld,
        'error': changed
            ? 'The table changed on the platform after this free bill was '
                  'closed here. Not settled; held for a person.'
            : 'Free table bill still refused by the platform: '
                  '${reply.refusal}',
      },
    );
    return _SettleRetry.stillHeld;
  }

  /// The §006 `payments[]`, plus the ones that cannot be sent.
  ///
  /// `pos_order_payments.tender_type_id` is the LOCAL row id — it is what the
  /// payment screen had in hand — and on a cloud till it means nothing to the
  /// platform. What goes on the wire is that row's `platform_id`, which only
  /// the bootstrap seeder writes. A payment whose row has none (one of the
  /// till's own four, the compiled-in fallback, or a row that is gone) is
  /// [stranded], and the whole order is held: a sale sent with one of its
  /// payments missing is a sale the platform records as underpaid.
  Future<({List<Map<String, Object?>> sendable, List<String> stranded})>
  _paymentsFor(
    int orderId,
    String orderClientId, {
    required int businessId,
  }) async {
    final rows = await _db.query(
      config,
      'SELECT p.id, t.platform_id, p.amount_minor, p.reference, p.occurred_at, '
      '       p.tender_type_id, p.label '
      'FROM pos_order_payments p '
      'LEFT JOIN pos_tender_types t '
      '  ON t.id = p.tender_type_id AND t.business_id = @restaurant '
      'WHERE p.order_id = @order ORDER BY p.id',
      parameters: {'order': orderId, 'restaurant': businessId},
    );
    return (
      sendable: [
        for (final row in rows)
          if (row[1] case final int platformId)
            {
              'client_transaction_id': paymentClientId(
                orderClientId: orderClientId,
                paymentRowId: row[0] as int,
              ),
              'tender_type_id': platformId,
              'amount_minor': row[2] as int,
              'reference': row[3] as String?,
              'received_at': (row.dateTime(4)).toUtc().toIso8601String(),
            },
      ],
      stranded: [
        for (final row in rows)
          if (row[1] == null) '${row[6]} (payment method ${row[5]} on this till)',
      ],
    );
  }

  /// Quarantine an order before it is sent, saying which payment and why.
  ///
  /// `attempts` is left alone: it counts conversations with the platform, and
  /// this was not one. Nothing is deleted — money changed hands, and the row
  /// is what a person resolves it from.
  Future<void> _hold(int outboxId, List<String> stranded) async {
    await _db.query(
      config,
      '''
      UPDATE pos_outbox
      SET quarantined_at = now(), quarantine_code = @code, last_error = @error
      WHERE id = @id
      ''',
      parameters: {
        'id': outboxId,
        'code': tenderNotFromPlatform,
        'error':
            'Not sent: paid by ${stranded.join(', ')}, which the platform did '
            'not send this till. The platform would refuse it, or book it '
            'against a different payment method. Held for a person — do not '
            'resend it under a guessed method.',
      },
    );
  }
}

/// One order's free bill, read for the drain.
class _FreeBillRow {
  const _FreeBillRow({
    required this.json,
    required this.checkVersion,
    required this.heldSettle,
  });

  final Map<String, Object?> json;
  final int? checkVersion;

  /// Its outbox row is held under [OutboxDrain.freeBillSettleHeld].
  final bool heldSettle;
}

/// What asking again for a held free table bill came to. An enum, so the
/// drain's switch is exhaustive.
enum _SettleRetry { settled, stillHeld, offline, throttled }

class _LifecycleEvent {
  const _LifecycleEvent({
    required this.request,
    required this.send,
    this.record,
    this.acknowledges = OutboxDrain.acknowledgesRecord,
    this.heldInstead,
  });

  final Map<String, Object?> request;
  final Future<CloudReply> Function() send;

  /// Whether a 2xx reply proves this record landed — checked before
  /// `delivered_at` is written. Per record because what counts as proof is:
  /// any JSON object for a shift, the platform's id for a customer.
  final bool Function(CloudReply reply) acknowledges;

  /// What to write back out of a successful reply, in the same transaction
  /// that marks the row delivered. Null for the three records whose reply
  /// tells the till nothing it did not already know.
  final Future<void> Function(TxSession tx, Map<String, Object?> data)? record;

  /// A refusal this record reads for itself, before the shared [classify]:
  /// the hold to apply, or null to fall through. Only a refund by amount has
  /// one (XORD-109) — its refusal from an older platform is held under a code
  /// the drain retries, where [classify] would hold it for a person.
  final _Held? Function(CloudReply reply)? heldInstead;
}

/// What one queued lifecycle row turned into before anything was sent.
///
/// Three outcomes rather than a nullable event, because a refund brought a
/// third local answer: its sale may not have reached the platform yet, and
/// that is a wait — nobody has to do anything, and the next pass fixes it.
/// Modelled as a sealed type so the drain's `switch` is exhaustive and a
/// fourth outcome cannot be added without the compiler finding the gap.
sealed class _Prepared {
  const _Prepared();
}

class _Sendable extends _Prepared {
  const _Sendable(this.event);

  final _LifecycleEvent event;
}

/// Held for a person, before the platform was asked. Nothing is deleted:
/// money moved, and this row is what somebody resolves it from.
class _Held extends _Prepared {
  const _Held({required this.code, required this.message});

  final String code;
  final String message;
}

/// Left queued, with [why] on the row so the wait is legible.
class _Waiting extends _Prepared {
  const _Waiting(this.why);

  final String why;
}
