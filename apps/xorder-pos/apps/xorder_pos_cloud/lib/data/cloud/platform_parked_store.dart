import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:uuid/uuid.dart';

/// The four calls of POS-BE-034, as the store needs them. An interface so the
/// store is tested without a socket; [PosCloudTableChecks] is the real one.
abstract interface class TableChecksApi {
  Future<CloudReply> floor({String? etag});
  Future<CloudReply> check(int tableId);
  Future<CloudReply> ops(int tableId, Map<String, Object?> request);
}

class PosCloudTableChecks implements TableChecksApi {
  const PosCloudTableChecks(this._api);
  final PosCloudApi _api;

  @override
  Future<CloudReply> floor({String? etag}) => _api.tableFloor(etag: etag);

  @override
  Future<CloudReply> check(int tableId) => _api.tableCheck(tableId);

  @override
  Future<CloudReply> ops(int tableId, Map<String, Object?> request) =>
      _api.tableOps(tableId, request);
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
class PlatformParkedStore implements ParkedStore {
  PlatformParkedStore({
    required TableChecksApi api,
    required ParkedStore local,
    required TaxConfig Function() taxConfig,
    required int? Function() actingUserId,
    required String currency,
    required int exponent,
    Uuid? uuid,
  }) : _api = api,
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

  String? _etag;
  ParkedFloor? _lastTables;

  /// Table id → the platform check as last read or written.
  final Map<int, Map<String, Object?>> _known = {};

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

  /// This till has paid the table: forget the visit.
  void forget(int tableId) {
    _ids.remove(tableId);
    _known.remove(tableId);
    _etag = null;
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
    final local = await _local.refresh(catalog);
    final reply = await _api.floor(etag: _etag);

    if (reply.status == 304 && _lastTables != null) {
      return _merge(_lastTables!, local);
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
      if ((t['state'] ?? 'free') == 'free') {
        _known.remove(id);
        _ids.remove(id);
        continue;
      }
      final version = (t['version'] as int?) ?? 0;
      var check = _known[id];
      if (check == null || (check['version'] as int?) != version) {
        final fetched = await _api.check(id);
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
    return _merge(floor, local);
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
    final actor = _actingUserId();
    if (actor == null) throw StateError('no signed-in staff to act as');

    // A ticket this till started carries its own id; it stays the visit's id.
    _ids.putIfAbsent(tableId, () => ticket.id);
    final known = _known[tableId];
    final ops = _diff(ticket, known);
    if (ops.isEmpty) return expectedVersion ?? (known?['version'] as int?) ?? 0;

    final reply = await _api.ops(tableId, {
      'base_version': expectedVersion ?? (known?['version'] as int?) ?? 0,
      'acting_user_id': actor,
      'ops': [
        for (final op in ops) {'client_op_id': _uuid.v4(), ...op},
      ],
    });
    if (reply.status == 409 && reply.body['code'] == 'CHECK_CHANGED') {
      final current = reply.body['check'];
      if (current is Map) _known[tableId] = current.cast<String, Object?>();
      throw ParkedTicketChanged(tableId);
    }
    if (!reply.ok || !reply.parsed) {
      throw StateError('ops refused (${reply.status} ${reply.code})');
    }
    _known[tableId] = reply.body;
    _etag = null; // the floor changed under us; re-read it next tick
    return (reply.body['version'] as int?) ?? 0;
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
      'base_version': expectedVersion ?? (known?['version'] as int?) ?? 0,
      'acting_user_id': actor,
      'ops': [
        for (final l in drafts)
          {'client_op_id': _uuid.v4(), 'op': 'remove', 'line': l['key']},
      ],
    });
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
    // line is: product, options and note.
    String sig(int productId, Iterable<int> mods, String? note) =>
        '$productId|${(mods.toList()..sort()).join(',')}|${note ?? ''}';

    final have = <String, Map<String, Object?>>{
      for (final d in platformDrafts)
        sig(
          d['product_id'] as int,
          ((d['modifier_ids'] as List?) ?? const []).cast<int>(),
          d['note'] as String?,
        ): d,
    };
    final wanted = <String, int>{};
    for (final l in targetDrafts) {
      final s = sig(l.product.id, l.modifiers.map((m) => m.id), l.note);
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
      'product_id': l.product.id,
      'modifier_ids': [for (final m in l.modifiers) m.id],
      if (l.note != null) 'note': l.note,
      'qty': qty,
    });
    for (final l in targetDrafts) {
      final s = sig(l.product.id, l.modifiers.map((m) => m.id), l.note);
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

  // -------------------------------------------------------------- reading

  List<Map<String, Object?>> _lines(Map<String, Object?>? check) => [
    for (final l in (check?['lines'] as List? ?? const []))
      if (l is Map) l.cast<String, Object?>(),
  ];

  Ticket? _ticketFrom(Map<String, Object?> check, Catalog catalog) {
    final tableId = check['table_id'];
    if (tableId is! int) return null;
    final lines = <TicketLine>[];
    for (final raw in _lines(check)) {
      final line = _lineFrom(raw, catalog);
      if (line != null) lines.add(line);
    }
    if (lines.isEmpty) return null;

    return Ticket(
      id: _ids.putIfAbsent(tableId, _uuid.v4),
      orderType: OrderType.dineIn,
      tableId: tableId,
      tableLabel: check['table_label'] as String?,
      guestCount: check['guests'] as int?,
      lines: lines,
      taxConfig: _taxConfig(),
      currency: _currency,
      exponent: _exponent,
      roundsSent: (check['rounds_sent'] as int?) ?? 0,
    );
  }

  TicketLine? _lineFrom(Map<String, Object?> raw, Catalog catalog) {
    final productId = raw['product_id'];
    final qty = raw['qty'];
    if (productId is! int || qty is! int || qty <= 0) return null;
    final sent = raw['stage'] == 'sent';
    final names = raw['name'] as Map? ?? const {};
    Money money(int? minor) =>
        Money(minor ?? 0, currency: _currency, exponent: _exponent);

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
    if (!sent && live != null && catalogMods.length == mods.length) {
      return TicketLine(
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
      product: snapshot,
      quantity: qty,
      note: raw['note'] as String?,
      stage: sent ? LineStage.sent : LineStage.draft,
      roundNumber: raw['round'] as int?,
    );
  }
}
