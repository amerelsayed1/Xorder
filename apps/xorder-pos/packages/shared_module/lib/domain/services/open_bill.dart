import 'dart:math' show max, min;

import 'package:collection/collection.dart';

import '../models/ticket.dart';
import 'ticket_engine.dart';

/// The bill on the sale screen is a copy of what its table held when it was
/// opened. These are the rules for when another device changes the table
/// underneath it (XORD-180). Pure, so they are tested without a screen.

/// What another device did to the open bill.
class OpenBillChange {
  const OpenBillChange({
    required this.base,
    required this.latest,
    required this.hasOwnEdits,
    this.maybeSaved = false,
  });

  /// The bill as this till opened or last saved it.
  final Ticket base;

  /// The bill as the table holds it now.
  final Ticket latest;

  /// The cashier has changed the copy since, so it may not be replaced
  /// without them saying so.
  final bool hasOwnEdits;

  /// A payment of the copy did not get through, and may have put its new items
  /// on the platform's table before it failed.
  final bool maybeSaved;

  /// Whether [live] and [latest] are the same items for the same money, and
  /// not by chance: a cashier and a waiter who each added a cola make two
  /// equal bills, and one cola too few.
  bool isSameSale(Ticket live) =>
      sameMoney(live, latest) &&
      (!hasOwnEdits || maybeSaved || sameMoney(live, base));
}

/// Whether [a] and [b] are the same bill: the same items, quantities, options,
/// notes, stages and discounts.
///
/// Content rather than version, because a version also moves when this till's
/// own queued edits land, and a false "somebody changed it" would stand
/// between a cashier and a payment. Prices are left out for the same reason: a
/// draft is priced from the live menu on every read.
bool sameBill(Ticket a, Ticket b) {
  const equal = MapEquality<String, int>();
  if (!const SetEquality<String>().equals(_discounts(a), _discounts(b))) {
    return false;
  }
  if (equal.equals(_content(a), _content(b))) return true;
  // A platform check holds neither a single-line void (XORD-143) nor a price
  // set by hand: such a line reads back whole, at its menu price. A line sent
  // reads back with its options' names as the platform holds them, not as this
  // menu does, and can no longer change them. That is this till's own act, not somebody else's change.
  return _fromPlatform(b) &&
      equal.equals(
        _content(a, asPlatform: true),
        _content(b, asPlatform: true),
      );
}

/// Every line was read from the platform, whose keys make the line ids.
bool _fromPlatform(Ticket ticket) =>
    ticket.lines.isNotEmpty && ticket.lines.every((l) => l.id.startsWith('p:'));

/// Whether [live] has a line voided or a price set by hand that [latest], read
/// from the platform, cannot hold: following it would undo what a supervisor
/// approved, without a word.
bool holdsMore(Ticket live, Ticket latest) =>
    _fromPlatform(latest) &&
    live.lines.any((l) => l.isVoided || l.priceOverride != null);

/// Whether the cashier changed [live] since it was [base].
bool hasOwnEdits(Ticket live, Ticket base) =>
    live.tenders.isNotEmpty ||
    live.orderType != base.orderType ||
    live.tableId != base.tableId ||
    !sameBill(live, base);

/// [change]'s latest bill, with the items this cashier added to [live] since
/// they opened it put back on, unsent.
///
/// Only additions: a new line, or more of one already there. An edit to a line
/// the other device may have sent or removed has nothing certain to apply to,
/// so quantities taken down, notes and discounts are not carried over.
/// Payments already taken stay: that money is in the drawer or on a card.
///
/// After a payment that did not get through ([OpenBillChange.maybeSaved]), an
/// item that is new on the table and new here is taken to be the same one: the
/// platform's lines do not say which till added them, and charging a guest
/// twice is the worse mistake of the two.
Ticket withOwnAdditions(Ticket live, OpenBillChange change) {
  final before = {for (final l in change.base.lines) l.id: l.quantity};
  final there = <String, int>{
    if (change.maybeSaved)
      for (final MapEntry(:key, :value) in _atMenuPrice(change.latest).entries)
        key: value - (_atMenuPrice(change.base)[key] ?? 0),
  };
  int missing(TicketLine l) {
    final more = l.quantity - (before[l.id] ?? 0);
    if (l.isVoided || more <= 0) return 0;
    final item = _onPlatform(l);
    final landed = max(0, min(more, there[item] ?? 0));
    there[item] = (there[item] ?? 0) - landed;
    return more - landed;
  }

  final added = [
    for (final l in live.lines)
      if (missing(l) case final quantity when quantity > 0)
        TicketLine(
          product: l.product,
          quantity: quantity,
          modifiers: l.modifiers,
          note: l.note,
          priceOverride: l.priceOverride,
          includedAllowance: l.includedAllowance,
          combo: l.combo,
        ),
  ];
  final next = carryOver(live, change.latest);
  if (added.isEmpty) return next;
  return TicketEngine.repriceDiscounts(
    next.copyWith(lines: [...next.lines, ...added]),
  );
}

/// [latest] with what only this till knows about the sale.
Ticket carryOver(Ticket live, Ticket latest) => latest.copyWith(
  taxConfig: live.taxConfig,
  tenders: live.tenders,
  customer: latest.customer ?? live.customer,
  guestCount: latest.guestCount ?? live.guestCount,
  seatedAt: latest.seatedAt ?? live.seatedAt,
  lastSentAt: latest.lastSentAt ?? live.lastSentAt,
);

/// One item that came onto or off the bill, for telling the cashier.
class BillDifference {
  const BillDifference(this.line, this.quantity);

  /// Names the item.
  final TicketLine line;

  /// Above zero when added, below when taken off.
  final int quantity;
}

/// What is on [after] that was not on [before], and the reverse, by item.
/// A round that was only sent is no difference: the bill is the same money.
List<BillDifference> billDifferences(Ticket before, Ticket after) {
  // By price instead of by options where the platform is on one side: a line
  // it has sent names its options in its own words, or not at all.
  final byPrice = _fromPlatform(before) || _fromPlatform(after);
  final lines = <String, TicketLine>{};
  final change = <String, int>{};
  void count(Ticket ticket, int sign) {
    for (final l in ticket.chargeableLines) {
      final what = byPrice ? _priced(l) : _what(l);
      lines.putIfAbsent(what, () => l);
      change[what] = (change[what] ?? 0) + sign * l.quantity;
    }
  }

  count(after, 1);
  count(before, -1);
  return [
    for (final MapEntry(:key, :value) in change.entries)
      if (value != 0) BillDifference(lines[key]!, value),
  ];
}

/// Whether [a] and [b] ask the customer for the same items and the same money.
///
/// Looser than [sameBill]: which items were sent is left out. A payment sends
/// the unsent ones first, and when it then does not get through, the table
/// holds this till's own items as sent while the screen has them unsent.
bool sameMoney(Ticket a, Ticket b) =>
    billDifferences(a, b).isEmpty &&
    a.totals.total == b.copyWith(taxConfig: a.taxConfig).totals.total;

/// Options by name: a sent platform line has names and no ids (XORD-181).
/// An open-price line's id is only this till's, so it is known by its name.
String _what(TicketLine line, {bool options = true}) {
  final names = [
    if (options)
      for (final m in line.modifiers) m.nameEn,
  ]..sort();
  final note = line.note?.trim() ?? '';
  final item = line.combo != null
      ? 'combo:${line.combo!.comboId}'
      : line.product.isOpenPrice
      ? 'open:${line.product.nameEn}:${line.unitPrice.minor}'
      : '${line.product.id}';
  return '$item|${names.join(',')}|$note';
}

Map<String, int> _content(Ticket ticket, {bool asPlatform = false}) {
  final out = <String, int>{};
  for (final l in ticket.lines) {
    final key =
        '${_what(l, options: !asPlatform || l.stage == LineStage.draft)}|'
        '${l.stage.name}|'
        '${asPlatform ? '' : '${l.isVoided}|${l.priceOverride?.price.minor}'}';
    out[key] = (out[key] ?? 0) + l.quantity;
  }
  return out;
}

/// The rule of each discount, not what it comes to: that follows the lines.
Set<String> _discounts(Ticket ticket) => {
  for (final d in ticket.discounts)
    '${d.isOrderLevel ? 'bill' : _whatOf(ticket, d.lineId)}|${d.kind.name}|'
        '${d.valueBp}|${d.valueMinor?.minor}',
};

/// An item by what it costs instead of by its options' names.
String _priced(TicketLine line) =>
    '${_what(line, options: false)}|${line.unitPrice.minor}';

/// An item as the platform's table holds it: at its menu price, whatever was
/// set by hand here.
String _onPlatform(TicketLine line) =>
    '${_what(line, options: false)}|${line.menuUnitPrice.minor}';

Map<String, int> _atMenuPrice(Ticket ticket) {
  final out = <String, int>{};
  for (final l in ticket.chargeableLines) {
    out[_onPlatform(l)] = (out[_onPlatform(l)] ?? 0) + l.quantity;
  }
  return out;
}

String _whatOf(Ticket ticket, String? lineId) {
  final line = ticket.lines.firstWhereOrNull((l) => l.id == lineId);
  return line == null ? 'line' : _what(line);
}
