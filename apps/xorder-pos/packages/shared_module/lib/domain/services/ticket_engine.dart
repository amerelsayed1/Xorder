import 'package:collection/collection.dart';

import '../../core/money/money.dart';
import '../models/catalog.dart';
import '../models/combo.dart';
import '../models/discount.dart';
import '../models/permissions.dart';
import '../models/shift.dart';
import '../models/customer.dart';
import '../models/free_bill.dart';
import '../models/reason_code.dart';
import '../models/ticket.dart';
import 'authorization.dart';

/// Why an operation was refused. The UI turns these into toasts; keeping them
/// as data rather than strings means the engine stays testable and translatable.
sealed class TicketRefusal {
  const TicketRefusal();
}

class OutOfStock extends TicketRefusal {
  const OutOfStock(this.product);
  final Product product;
}

class RequiredGroupUnsatisfied extends TicketRefusal {
  const RequiredGroupUnsatisfied(this.group);
  final ModifierGroup group;
}

class TooManySelected extends TicketRefusal {
  const TooManySelected(this.group);
  final ModifierGroup group;
}

class NothingToTender extends TicketRefusal {
  const NothingToTender();
}

class ZeroTender extends TicketRefusal {
  const ZeroTender();
}

/// A tender that is not cash, for more than the bill still owes (XORD-102).
///
/// Only cash gives change: nobody hands a card holder the difference out of a
/// card machine, so "change" on a card overpayment comes out of the drawer.
/// Found live on 2026-12-14 — Card 1,000.00 on 778.85, change 221.15 printed,
/// the platform booking 778.85 and the shift closing 221.15 short with
/// nothing to say why. Owner decision the same day: cap at the amount due.
class NonCashAboveDue extends TicketRefusal {
  const NonCashAboveDue(this.due);

  /// The most this tender may be.
  final Money due;
}

/// A bill was closed with no payment while something is still owed on it
/// (XORD-107): only a bill that comes to nothing closes without a tender.
class AmountStillDue extends TicketRefusal {
  const AmountStillDue(this.due);

  final Money due;
}

/// A bill of 0.00 was closed without a supervisor's approval for it
/// (XORD-107). The payment screen asks for the PIN first, so reaching this is
/// a PIN that was wrong, for another ticket, or already used.
class FreeBillNeedsApproval extends TicketRefusal {
  const FreeBillNeedsApproval();
}

/// What a free bill is still missing. An enum the screen switches over, so a
/// new gap cannot reach the cashier unworded.
enum FreeBillProblem {
  reasonMissing,

  /// A reason from another list — a void's or a discount's.
  reasonNotForFreeBill,

  /// The reason is one that says nothing without a note.
  noteMissing,

  /// A staff meal names the member of staff who ate it.
  staffMealNeedsStaff,

  customerNeedsName,
  customerNeedsPhone,
}

/// A bill of 0.00 was closed with its free-bill details incomplete (XORD-107).
class FreeBillIncomplete extends TicketRefusal {
  const FreeBillIncomplete(this.problem);

  final FreeBillProblem problem;
}

/// A discount has grown past what was agreed for it, beyond what the person
/// taking the money may give on their own (XORD-103 follow-up, owner decision
/// 2026-12-14).
///
/// **Not a denial**, like [DiscountAboveLimit]: the payment screen turns it
/// into the supervisor prompt, and [TicketEngine.approveDiscount] records the
/// yes. Raised at payment rather than at the quantity change that caused it,
/// because payment is the one moment the bill stops moving — see
/// [AppliedDiscount.agreedAmount].
class DiscountNeedsApproval extends TicketRefusal {
  const DiscountNeedsApproval({
    required this.discount,
    required this.base,
    required this.limit,
  });

  /// The discount as it now stands: [AppliedDiscount.amount] is what it comes
  /// to, [AppliedDiscount.agreedAmount] what was agreed.
  final AppliedDiscount discount;

  /// What it comes off now.
  final Money base;

  /// The ceiling of the person taking the money, which it is over.
  final DiscountLimit limit;
}

/// The line is already voided. Voiding it twice is not a second act.
class AlreadyVoided extends TicketRefusal {
  const AlreadyVoided(this.lineKey);

  final String lineKey;
}

/// A cancel was aimed at a line the kitchen has already made, or a void at one
/// it has not.
///
/// The two acts are not interchangeable and the caller picked the wrong one —
/// which, on a screen, means the button offered the wrong thing.
class WrongStageForAct extends TicketRefusal {
  const WrongStageForAct(this.lineKey, this.stage);

  final String lineKey;
  final LineStage stage;
}

/// A combo group was not answered enough times.
class ComboGroupUnsatisfied extends TicketRefusal {
  const ComboGroupUnsatisfied(this.group);

  final ComboGroup group;
}

/// More was chosen from a combo group than it allows.
class ComboTooManyChosen extends TicketRefusal {
  const ComboTooManyChosen(this.group);

  final ComboGroup group;
}

/// A one-off charge with nothing written on it.
///
/// The name is what the customer reads on the receipt and what a manager sees
/// on the report; "Item" against 200.00 is a line nobody can account for later.
class OpenItemNeedsName extends TicketRefusal {
  const OpenItemNeedsName();
}

/// The price asked for is the price the line already carries.
///
/// Refused rather than accepted quietly: an override that changes nothing still
/// writes an audit row naming somebody, and a ledger full of no-ops is a ledger
/// nobody reads.
class PriceUnchanged extends TicketRefusal {
  const PriceUnchanged(this.lineKey);

  final String lineKey;
}

/// A negative unit price. Zero is legitimate — a comp — and below zero is a
/// refund wearing a disguise, which has its own flow and its own permission.
class PriceBelowZero extends TicketRefusal {
  const PriceBelowZero();
}

/// The reduction is past what this person may give away.
///
/// **A price override is a discount by another name.** Without this, a cashier
/// with `price.override` and a 10% discount ceiling could reprice a 50.00 dish
/// to 5.00 and take 90% off a line the discount sheet would have refused. The
/// same [DiscountLimit] therefore governs both, and the UI escalates to a
/// supervisor in the same way.
class PriceBelowLimit extends TicketRefusal {
  const PriceBelowLimit({
    required this.lineKey,
    required this.reduction,
    required this.base,
  });

  final String lineKey;

  /// What the whole line's price would drop by.
  final Money reduction;

  /// What the line would have cost at menu prices — the figure the percentage
  /// ceiling is measured against.
  final Money base;
}

/// There is nothing for a discount to come off.
class NothingToDiscount extends TicketRefusal {
  const NothingToDiscount();
}

/// The line a discount was aimed at is not on the ticket.
class LineNotOnTicket extends TicketRefusal {
  const LineNotOnTicket(this.lineKey);

  final String lineKey;
}

/// The discount is not being offered — inactive, outside its dates, its days or
/// its hours, or not applicable to this order type or this product.
class DiscountNotOffered extends TicketRefusal {
  const DiscountNotOffered(this.discount);

  final Discount discount;
}

/// The discount is configured to need a customer on the order, and there is
/// none. Loyalty and staff pricing both use this.
class DiscountRequiresCustomer extends TicketRefusal {
  const DiscountRequiresCustomer(this.discount);

  final Discount discount;
}

/// Something is already discounted, and stacking is not allowed.
///
/// One discount per line and one on the order, deliberately. Two discounts on
/// one line cannot be reported on individually once they are summed, and the
/// order in which they compound is a decision nobody at a till should be making
/// under time pressure.
class AlreadyDiscounted extends TicketRefusal {
  const AlreadyDiscounted(this.existing);

  final AppliedDiscount existing;
}

/// Somebody tried an act at the till they may not do, and nobody lent it.
///
/// Refused by the engine as well as by the screen, because the engine is what
/// the screen calls: a control that forgot to ask would otherwise still work.
class NotPermittedHere extends TicketRefusal {
  const NotPermittedHere(this.capability);

  final String capability;
}

/// The discount is larger than the person may give without approval.
///
/// **Not a denial.** The UI turns this into a manager-approval prompt, and the
/// same call succeeds when [DiscountLimit] is passed as null after a supervisor
/// has lent the permission — which is why the limit is a parameter rather than
/// something the engine looks up.
class DiscountAboveLimit extends TicketRefusal {
  const DiscountAboveLimit({
    required this.limit,
    required this.requested,
    required this.base,
  });

  final DiscountLimit limit;

  /// What the discount would come to.
  final Money requested;

  /// What it would come off, so the caller can state the percentage a cashier
  /// actually asked for rather than the one they typed.
  final Money base;
}

/// Result of a ticket operation: either the new ticket, or a refusal.
///
/// Deliberately not an exception — a cashier hitting a required-modifier rule
/// is normal operation, not an error condition.
class TicketResult {
  const TicketResult.ok(this.ticket) : refusal = null;
  const TicketResult.refused(this.refusal) : ticket = null;

  final Ticket? ticket;
  final TicketRefusal? refusal;

  bool get isOk => ticket != null;
}

/// All ticket mutations, as pure functions.
///
/// Nothing here touches Flutter, the network or the database. That is the whole
/// point: the money rules are unit-tested directly, and the same functions run
/// identically online and offline.
abstract final class TicketEngine {
  /// Validate a modifier selection against its groups.
  ///
  /// Returns null when the selection is addable. Required groups block the add;
  /// exceeding `maxSelect` blocks it too.
  static TicketRefusal? validateSelection(
    List<ModifierGroup> groups,
    List<Modifier> selected,
  ) {
    for (final group in groups) {
      final chosen = selected.where((m) => m.groupId == group.id).toList();

      // `effectiveMinimum` rather than `isRequired`, so "pick at least two"
      // blocks at one rather than only at none. A required group with no
      // explicit minimum still means one, which is the older statement of the
      // same rule.
      if (chosen.length < group.effectiveMinimum) {
        return RequiredGroupUnsatisfied(group);
      }
      if (chosen.length > group.maxSelect) {
        return TooManySelected(group);
      }
    }
    return null;
  }

  /// What the sheet has ticked before anybody touches it.
  ///
  /// The platform's menu rule, so a cashier and a diner see the same starting
  /// point: a pick-one group that is a size or is required opens on its first
  /// **available** option — the size the item is advertised at. Options the
  /// menu marks as defaults are ticked too, in groups that rule leaves alone.
  ///
  /// **A size group never follows a marked default.** The catalogue prices a
  /// sized item from its first available size, as the platform does, and a
  /// sheet opening on a different one would charge a figure the tile never
  /// showed.
  static List<Modifier> defaultSelection(List<ModifierGroup> groups) => [
    for (final group in groups)
      ...() {
        final available = group.modifiers.where((m) => m.isAvailable);
        if (group.isVariant) return available.take(1);
        final marked = available.where((m) => m.isDefault).take(group.maxSelect);
        if (marked.isNotEmpty) return marked;
        if (group.isSingleSelect && (group.isVariant || group.isRequired)) {
          return available.take(1);
        }
        return const <Modifier>[];
      }(),
  ];

  /// Apply a tap on a modifier, honouring the group's selection rule.
  ///
  /// Single-select groups replace; multi-select groups stop at `maxSelect`
  /// rather than silently dropping the oldest choice — a cashier who hits the
  /// cap should be told, not quietly corrected.
  static List<Modifier> toggleModifier(
    List<Modifier> current,
    ModifierGroup group,
    Modifier modifier,
  ) {
    final isSelected = current.any((m) => m.id == modifier.id);
    final others = current.where((m) => m.groupId != group.id).toList();
    final sameGroup = current.where((m) => m.groupId == group.id).toList();

    if (isSelected) {
      return [...others, ...sameGroup.where((m) => m.id != modifier.id)];
    }
    if (group.isSingleSelect) {
      return [...others, modifier];
    }
    if (sameGroup.length >= group.maxSelect) {
      return current; // at the cap — caller shows the toast
    }
    return [...others, ...sameGroup, modifier];
  }

  /// Add a product to the ticket, merging into an existing draft line when the
  /// product and its modifiers match exactly.
  ///
  /// Only **draft** lines merge. A line already fired to the kitchen must stay
  /// as it was sent, or the printed round and the bill stop agreeing.
  static TicketResult addLine(
    Ticket ticket,
    Product product, {
    List<Modifier> modifiers = const [],
    List<ModifierGroup> groups = const [],
    int quantity = 1,
    String? note,
  }) {
    if (!product.isAvailable) {
      return TicketResult.refused(OutOfStock(product));
    }

    final refusal = validateSelection(groups, modifiers);
    if (refusal != null) return TicketResult.refused(refusal);

    // What the groups' free allowances take off one unit. Computed once, here,
    // and carried on the line as a snapshot — see `TicketLine.includedAllowance`.
    var allowance = Money(
      0,
      currency: product.price.currency,
      exponent: product.price.exponent,
    );
    for (final group in groups) {
      // A size is the price, not an extra on it, so there is nothing to give
      // away: an allowance on a size group would make the item free.
      if (group.freeOptions <= 0 || group.isVariant) continue;
      final chosen = modifiers.where((m) => m.groupId == group.id).toList();
      final charged = group.chargeable(chosen);
      for (final modifier in chosen) {
        if (!charged.contains(modifier)) allowance += modifier.priceDelta;
      }
    }

    final key = TicketLine.keyFor(product, modifiers);
    final lines = [...ticket.lines];
    final index = lines.indexWhere(
      (l) => l.stage == LineStage.draft && l.key == key && l.note == note,
    );

    if (index >= 0) {
      lines[index] = lines[index].copyWith(
        quantity: lines[index].quantity + quantity,
      );
    } else {
      lines.add(
        TicketLine(
          product: product,
          quantity: quantity,
          modifiers: modifiers,
          includedAllowance: allowance,
          note: note,
        ),
      );
    }

    return TicketResult.ok(_repriced(ticket.copyWith(lines: lines)));
  }

  /// Change a draft line's quantity. Dropping to zero removes the line.
  ///
  /// Sent lines have no steppers in the design, and this enforces that rule at
  /// the engine level rather than trusting the UI to hide the buttons.
  ///
  /// [lineKey] is the line's id, or a key that names one draft (see
  /// `Ticket.lineFor`); anything else changes nothing.
  static Ticket changeQuantity(Ticket ticket, String lineKey, int delta) {
    final target = ticket.lineFor(lineKey, prefer: _isDraft);
    final lines = <TicketLine>[];

    for (final line in ticket.lines) {
      if (line.stage != LineStage.draft || line.id != target?.id) {
        lines.add(line);
        continue;
      }
      final next = line.quantity + delta;
      if (next > 0) lines.add(line.copyWith(quantity: next));
    }

    return _repriced(ticket.copyWith(lines: lines));
  }

  static Ticket removeLine(Ticket ticket, String lineKey) {
    final target = ticket.lineFor(lineKey, prefer: _isDraft);
    return _repriced(
      ticket.copyWith(
        lines: ticket.lines
            .where((l) => !(l.stage == LineStage.draft && l.id == target?.id))
            .toList(),
      ),
    );
  }

  static bool _isDraft(TicketLine l) => l.stage == LineStage.draft;

  static bool _isLiveSent(TicketLine l) =>
      l.stage == LineStage.sent && !l.isVoided;

  // ── Cancelling and voiding ────────────────────────────────────────────────
  //
  // **Two acts, and the schema, the permissions and the screens all keep them
  // apart.** Taking a line off before the kitchen has seen it is housekeeping:
  // nothing was made, nothing was wasted, and the line leaves the ticket. Once
  // it has been fired, removing it is waste with a cost — so the line *stays*,
  // struck through, with a reason and a name against it, and the customer can
  // be shown exactly what happened.
  //
  // A system that recorded both as "line gone" could never afterwards be asked
  // which occurred, and that question is the one a month-end review asks first.

  /// Take an unsent line off the ticket.
  ///
  /// Refuses a sent line rather than quietly voiding it: a caller that reached
  /// here with something already cooking has offered the wrong control, and
  /// silently upgrading the act would record waste as housekeeping.
  static TicketResult cancelLine(
    Ticket ticket,
    String lineKey, {
    required int by,
    required DateTime now,
    int? reasonId,
    String? note,
  }) {
    final line = ticket.lineFor(lineKey, prefer: _isDraft);
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
    if (line.stage != LineStage.draft) {
      return TicketResult.refused(WrongStageForAct(lineKey, line.stage));
    }

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        lines: ticket.lines.where((l) => l.id != line.id).toList(),
        // Any discount on it goes with it. A discount on a line nobody is
        // being charged for is money off nothing.
        discounts: ticket.discounts
            .where((d) => d.isOrderLevel || ticket.lineOf(d)?.id != line.id)
            .toList(),
        lineEvents: [
          ...ticket.lineEvents,
          TicketLineEvent(
            lineKey: line.key,
            lineId: line.id,
            event: TicketLineEventKind.removedBeforeSend,
            staffId: by,
            at: now,
            quantityBefore: line.quantity,
            quantityAfter: 0,
            reasonId: reasonId,
            note: note,
          ),
        ],
      )),
    );
  }

  /// Void a line the kitchen has already made.
  ///
  /// The line **stays on the ticket**, marked, and stops counting toward every
  /// total. Removing it would leave the cashier unable to show a customer what
  /// happened and what it cost, and would leave the kitchen's ticket and the
  /// bill describing different meals.
  static TicketResult voidLine(
    Ticket ticket,
    String lineKey, {
    required int by,
    required DateTime now,
    int? reasonId,
    String? note,
    int? approvedByStaffId,
    String? approvedByName,
  }) {
    final line = ticket.lineFor(lineKey, prefer: _isLiveSent);
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
    if (line.isVoided) return TicketResult.refused(AlreadyVoided(lineKey));
    if (line.stage != LineStage.sent) {
      return TicketResult.refused(WrongStageForAct(lineKey, line.stage));
    }

    final voided = LineVoid(
      byStaffId: by,
      at: now,
      reasonId: reasonId,
      note: note,
      approvedByStaffId: approvedByStaffId,
      approvedByName: approvedByName,
    );

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        lines: [
          for (final l in ticket.lines)
            if (l.id == line.id) l.copyWith(voided: voided) else l,
        ],
        lineEvents: [
          ...ticket.lineEvents,
          TicketLineEvent(
            lineKey: line.key,
            lineId: line.id,
            event: TicketLineEventKind.voidedAfterSend,
            staffId: by,
            at: now,
            quantityBefore: line.quantity,
            quantityAfter: 0,
            reasonId: reasonId,
            note: note,
            approvedByStaffId: approvedByStaffId,
          ),
        ],
      )),
    );
  }

  /// Fire the draft to the kitchen. Draft becomes sent; the table stays open.
  ///
  /// [now] stamps the round for the floor's "quiet for 25m" timer. Passed in,
  /// like every other clock in the engine, so the rule is testable; callers
  /// that do not care may leave it and the stamp is simply not taken.
  static Ticket sendRound(Ticket ticket, {DateTime? now}) {
    if (!ticket.hasDraft) return ticket;

    final round = ticket.roundsSent + 1;
    return ticket.copyWith(
      roundsSent: round,
      lastSentAt: now,
      lines: ticket.lines
          .map(
            (l) => l.stage == LineStage.draft
                ? l.copyWith(stage: LineStage.sent, roundNumber: round)
                : l,
          )
          .toList(),
    );
  }

  /// Switch order mode.
  ///
  /// Leaving dine-in detaches the table — a bill never follows a mode switch.
  /// This is a rule from the design sheet and it exists because the alternative
  /// silently moves a seated party's money onto a takeaway ticket.
  /// [seated] is whether the new type has tables, from the business's own
  /// configuration (§31).
  ///
  /// Passed in rather than compared against `OrderType.dineIn` here: the engine
  /// is pure and cannot read a table, and "is this dine-in" was never the
  /// question — "does this kind of order have a table" was. A business that
  /// seats a catering order could not previously say so.
  ///
  /// Defaults to false, which is the safe direction. A ticket that wrongly
  /// keeps a table sends a cashier to a floor plan that does not have it; one
  /// that wrongly drops a table asks them to pick it again.
  static Ticket setOrderType(
    Ticket ticket,
    OrderType type, {
    bool seated = false,
  }) {
    if (type == ticket.orderType) return ticket;

    return ticket.copyWith(orderType: type, clearTable: !seated);
  }

  /// Seat the ticket at a table.
  ///
  /// [now] becomes the seating time **only if the ticket has none** — moving a
  /// party from T4 to T9 is the same visit, and the floor's timer must not
  /// restart because a waiter shuffled them.
  static Ticket attachTable(
    Ticket ticket,
    int tableId,
    String label, {
    int? guests,
    DateTime? now,
  }) => ticket.copyWith(
    orderType: OrderType.dineIn,
    tableId: tableId,
    tableLabel: label,
    guestCount: guests,
    seatedAt: ticket.seatedAt ?? now,
  );

  /// Name who the food is for (POS-BE-014).
  ///
  /// Late rather than early: a cashier rings the food up first and is asked
  /// for a name at the moment they take the money, which is where a phone
  /// number gets given. Attaching one never changes what is owed — a customer
  /// is who, not what — so this is a plain copy and not a [TicketResult].
  static Ticket attachCustomer(Ticket ticket, PosCustomer customer) =>
      ticket.copyWith(customer: customer);

  /// Take the customer back off — the wrong person picked from the list.
  static Ticket detachCustomer(Ticket ticket) =>
      ticket.copyWith(clearCustomer: true);

  /// Take a tender.
  ///
  /// A null [amount] means "the whole remaining due", which is what an empty
  /// keypad entry means in the payment screen.
  ///
  /// [discountLimit] is the ceiling of the person taking the money: a
  /// discount that has grown past what was agreed and past it is refused as
  /// [DiscountNeedsApproval] before any money is taken. Null asks nothing —
  /// for a ticket nobody is paying, such as a sample receipt; the payment
  /// screen always passes one.
  static TicketResult addTender(
    Ticket ticket, {
    required int typeId,
    required String label,
    Money? amount,
    String? reference,
    bool countsAsCash = false,
    DiscountLimit? discountLimit,
  }) {
    if (ticket.isEmpty) return const TicketResult.refused(NothingToTender());
    if (discountLimit != null) {
      final grown = discountAwaitingApproval(ticket, limit: discountLimit);
      if (grown != null) return TicketResult.refused(grown);
    }

    final due = ticket.totals.due;
    final value = amount ?? due;

    if (value.isZero || value.isNegative) {
      return const TicketResult.refused(ZeroTender());
    }
    // Only cash gives change — see [NonCashAboveDue]. Asked of the method's
    // own flag rather than of its kind: a business may mark a voucher or an
    // "other" as cash, and then it is money in the drawer that can be handed
    // back. Rejected: clamping the card to the due quietly, which would book
    // a different amount from the one the cashier keyed into the terminal.
    if (!countsAsCash && value.minor > due.minor) {
      return TicketResult.refused(NonCashAboveDue(due));
    }

    return TicketResult.ok(
      ticket.copyWith(
        tenders: [
          ...ticket.tenders,
          Tender(
            typeId: typeId,
            label: label,
            amount: value,
            reference: reference,
            // Carried through the engine untouched. What counts as cash is a
            // property of the method the cashier chose, not something the
            // engine can work out — and snapshotting it here is what keeps a
            // past cash-up stable when the method is later edited.
            countsAsCash: countsAsCash,
          ),
        ],
      ),
    );
  }

  /// Close a bill that comes to nothing, with no tender (XORD-107).
  ///
  /// A comp or a 100% staff meal is a bill of 0.00, and [addTender] refuses a
  /// tender of nothing — rightly: a 0.00 card row is not a payment, and
  /// `pos_order_payments_amount_positive` would refuse it anyway. So such a
  /// bill could be neither paid nor closed. It is recorded as what it is: a
  /// sale with no payments, which `paymentStatusFromSums` already reads as
  /// PAID because nothing was owed.
  ///
  /// Rejected: a zero-amount tender row "to make the sale look paid", which
  /// the database refuses and every cash-up would count as a payment.
  ///
  /// **A free bill, always** (owner, 2026-12-14). Nothing about a 0.00 bill
  /// explains itself, so it closes only with [freeBill] complete — a reason
  /// from [ReasonScope.freeBill] and who ate it — and with [approval], a
  /// supervisor's `discount.apply` for THIS ticket. Always an approval, never
  /// the person's own permission: a supervisor ringing the bill up types
  /// their own PIN like anybody else, and even a discount that was already
  /// approved on its way to 0.00 does not stand in for it — that approval was
  /// for a price, this one is for giving the meal away. `discount.apply`
  /// rather than a capability of its own because it is the one the platform
  /// checks the approver against (`PosFreeBillService`), and a capability
  /// the platform did not know would leave nobody on a cloud till able to
  /// approve.
  ///
  /// The incomplete request is refused before the approval is looked at, so
  /// a cashier sent back for a phone number has not spent the PIN.
  ///
  /// Held to the same discount check as [addTender]: a comp is exactly the
  /// bill whose discount grows with every line added to it.
  static TicketResult closeWithNothingDue(
    Ticket ticket, {
    required FreeBillRequest? freeBill,
    required Approval? approval,
    DiscountLimit? discountLimit,
  }) {
    if (ticket.isEmpty) return const TicketResult.refused(NothingToTender());
    if (discountLimit != null) {
      final grown = discountAwaitingApproval(ticket, limit: discountLimit);
      if (grown != null) return TicketResult.refused(grown);
    }
    final due = ticket.totals.due;
    if (due.isPositive) return TicketResult.refused(AmountStillDue(due));

    final problem = freeBillProblem(freeBill);
    if (problem != null) return TicketResult.refused(FreeBillIncomplete(problem));

    // `by: null`, so only the approval can allow it — see above.
    final decision = Authorization.authorize(
      null,
      PosCapability.discountApply,
      approval: approval,
      subject: ticket.id,
    );
    if (decision is! Allowed || decision.approvedBy == null) {
      return const TicketResult.refused(FreeBillNeedsApproval());
    }

    final request = freeBill!;
    final reason = request.reason!;
    final note = request.note?.trim() ?? '';
    final approver = decision.approvedBy!;
    return TicketResult.ok(
      ticket.copyWith(
        freeBill: FreeBill(
          approvedByStaffId: approver.id,
          approvedByName: approver.name,
          reasonId: reason.id,
          reasonCode: reason.code,
          reasonNameEn: reason.nameEn,
          reasonNameAr: reason.nameAr,
          note: note.isEmpty ? null : note,
          recipient: switch (request.recipient!) {
            final StaffRecipient staff => staff,
            CustomerRecipient(:final name, :final phone) => CustomerRecipient(
              name: name.trim(),
              phone: PosCustomer.normalisePhone(phone),
            ),
          },
          value: freeBillValue(ticket),
        ),
      ),
    );
  }

  /// What a free bill gave away: the bill with its discounts taken back off,
  /// service and tax included — the figure the customer would have paid.
  ///
  /// Worked out by the same [Ticket.totals] that priced the bill, on a copy
  /// with no discounts, so the rounding is the one the till would have charged
  /// at (half-up, once per tax line). Rejected: summing the discounts, which
  /// leaves out the service and tax they took with them and reports a staff
  /// meal at less than it cost.
  static Money freeBillValue(Ticket ticket) =>
      ticket.copyWith(discounts: const []).totals.total;

  /// Why [request] cannot close a bill yet, or null when it can.
  ///
  /// Public so the payment screen can say what is missing as the cashier
  /// fills it in, from the same rule the engine closes on.
  static FreeBillProblem? freeBillProblem(FreeBillRequest? request) {
    final reason = request?.reason;
    if (request == null || reason == null) return FreeBillProblem.reasonMissing;
    if (reason.scope != ReasonScope.freeBill) {
      return FreeBillProblem.reasonNotForFreeBill;
    }
    if (reason.requiresNote && (request.note?.trim() ?? '').isEmpty) {
      return FreeBillProblem.noteMissing;
    }
    final recipient = request.recipient;
    final staffMeal = reason.code == staffMealReasonCode;
    return switch (recipient) {
      null => staffMeal
          ? FreeBillProblem.staffMealNeedsStaff
          : FreeBillProblem.customerNeedsName,
      StaffRecipient() =>
        // A staff member is who a staff meal is for, and only a staff meal: a
        // complaint comped to a colleague's name is a staff meal filed under
        // the wrong reason, and the report would count it twice wrong.
        staffMeal ? null : FreeBillProblem.customerNeedsName,
      CustomerRecipient(:final name, :final phone) => staffMeal
          ? FreeBillProblem.staffMealNeedsStaff
          : name.trim().isEmpty
          ? FreeBillProblem.customerNeedsName
          : !isUsablePhone(phone)
          ? FreeBillProblem.customerNeedsPhone
          : null,
    };
  }

  /// The first discount on [ticket] that has grown past what was agreed for
  /// it — in cash or as a share, see [AppliedDiscount.grewPastAgreed] — and
  /// past [limit], the ceiling of whoever is taking the money; or null when
  /// there is none.
  ///
  /// Both halves, on purpose. Grown but within [limit]: the person paying
  /// could have given it themselves, so asking a supervisor is ceremony.
  /// Over [limit] but not grown: somebody allowed to give it did, and a
  /// cashier settling a manager's table must not need the manager again.
  /// Asked of the discount as it stands now, so one that grew and shrank
  /// back before payment asks nothing.
  ///
  /// A voided line's discount is not asked about: it is not charged.
  static DiscountNeedsApproval? discountAwaitingApproval(
    Ticket ticket, {
    required DiscountLimit limit,
  }) {
    for (final d in ticket.discounts) {
      final base = _baseOf(ticket, d);
      if (base == null || !d.grewPastAgreed(base)) continue;
      if (limit.permits(base: base, amount: d.amount)) continue;
      return DiscountNeedsApproval(discount: d, base: base, limit: limit);
    }
    return null;
  }

  /// A supervisor's yes to [discount] at what it now comes to — the answer to
  /// [DiscountNeedsApproval].
  ///
  /// [limit] is the **approver's** ceiling, as when a discount is first put
  /// on (`discount_sheet.dart`): a supervisor capped at 20% does not approve
  /// 50% by standing beside a cashier. Null only when the caller has no
  /// ceiling to hold them to.
  static TicketResult approveDiscount(
    Ticket ticket,
    AppliedDiscount discount, {
    required String approvedByName,
    required int? approvedByStaffId,
    DiscountLimit? limit,
  }) {
    final current = ticket.discounts.firstWhereOrNull(
      (d) => discount.isOrderLevel
          ? d.isOrderLevel
          : !d.isOrderLevel &&
                ticket.lineOf(d)?.id == ticket.lineOf(discount)?.id,
    );
    if (current == null) return TicketResult.ok(ticket);
    final base = _baseOf(ticket, current);
    if (base != null &&
        limit != null &&
        !limit.permits(base: base, amount: current.amount)) {
      return TicketResult.refused(
        DiscountAboveLimit(limit: limit, requested: current.amount, base: base),
      );
    }
    return TicketResult.ok(
      ticket.copyWith(
        discounts: [
          for (final d in ticket.discounts)
            identical(d, current)
                ? d.approvedAtCurrentAmount(
                    approvedByName: approvedByName,
                    approvedByStaffId: approvedByStaffId,
                    base: base,
                  )
                : d,
        ],
      ),
    );
  }

  /// What [discount] comes off on [ticket] now, or null when its line is not
  /// being charged for (voided, or gone).
  static Money? _baseOf(Ticket ticket, AppliedDiscount discount) {
    if (discount.isOrderLevel) return _orderDiscountBase(ticket);
    final line = ticket.lineOf(discount);
    return line == null || line.isVoided ? null : line.lineTotal;
  }

  /// Take a payment back off a bill that has not been settled.
  ///
  /// Asked here, not only on the payment screen. Tender by card, take it off,
  /// keep the cash is the whole of a card-for-cash swap, and it had no check
  /// at all. [by] may do it on their own with `payment.remove`; anybody else
  /// needs [approval] — a supervisor's, for this ticket, spent by this.
  static TicketResult removeTenderAt(
    Ticket ticket,
    int index, {
    required PosStaff? by,
    Approval? approval,
  }) {
    if (index < 0 || index >= ticket.tenders.length) {
      return TicketResult.ok(ticket);
    }
    final decision = Authorization.authorize(
      by,
      PosCapability.paymentRemove,
      approval: approval,
      subject: ticket.id,
    );
    if (!decision.isAllowed) {
      return const TicketResult.refused(
        NotPermittedHere(PosCapability.paymentRemove),
      );
    }

    final tenders = [...ticket.tenders]..removeAt(index);
    return TicketResult.ok(ticket.copyWith(tenders: tenders));
  }

  // ── Discounts ─────────────────────────────────────────────────────────────
  //
  // Two rules shape all of it.
  //
  // **One discount per line, one on the order.** Stacking is refused rather
  // than compounded: two discounts summed onto one line cannot afterwards be
  // reported on separately, and the order in which they compound is a decision
  // nobody at a till should be making with a queue in front of them.
  //
  // **An order discount comes off what is left after the line discounts.**
  // Otherwise "20% off the order" plus "50% off one line" can between them
  // exceed the goods, and the total the database refuses to hold is the one the
  // customer was shown.

  /// Take a configured discount off one line.
  /// Ring up a meal.
  ///
  /// [chosen] is one entry per group the cashier answered. The selection is
  /// snapshotted onto the line — the combo's price, its name and its components
  /// as they are *now* — because a combo repriced next week must not reprice a
  /// table still sitting there.
  ///
  /// The line's product is synthetic, as an open-price line's is, and for the
  /// same reason: everything downstream is written in terms of a product, and
  /// the id keeps two different meals on one ticket from merging into `2×`.
  static TicketResult addComboLine(
    Ticket ticket,
    Combo combo, {
    required List<ComboOption> chosen,
    int quantity = 1,
    String? note,
  }) {
    if (!combo.isAvailable) {
      return TicketResult.refused(
        OutOfStock(
          Product(
            id: combo.id,
            categoryId: combo.categoryId,
            nameEn: combo.nameEn,
            nameAr: combo.nameAr,
            price: combo.price,
          ),
        ),
      );
    }
    if (quantity <= 0) return TicketResult.refused(const NothingToTender());

    // Every group answered within its own bounds. Checked here rather than
    // trusted from the sheet, because the engine is what the tests drive and
    // what a future caller will reach for.
    for (final group in combo.groups) {
      final picked = chosen.where(
        (o) => group.options.any((g) => g.id == o.id),
      );
      if (picked.length < group.minSelect) {
        return TicketResult.refused(ComboGroupUnsatisfied(group));
      }
      if (picked.length > group.maxSelect) {
        return TicketResult.refused(ComboTooManyChosen(group));
      }
    }

    final selection = ComboSelection(
      comboId: combo.id,
      nameEn: combo.nameEn,
      nameAr: combo.nameAr,
      price: combo.price,
      taxGroupId: combo.taxGroupId,
      items: [
        for (final option in chosen)
          ComboItem(
            menuItemId: option.product.id,
            nameEn: option.product.nameEn,
            nameAr: option.product.nameAr,
            priceDelta: option.priceDelta,
          ),
      ],
    );

    // Negative and unique, so two different meals stay two lines. Combos and
    // open-price items share the negative space and the same allocator, which
    // is why this walks the whole ticket rather than only its combos.
    final lowest = ticket.lines
        .map((l) => l.product.id)
        .fold(0, (min, id) => id < min ? id : min);

    final product = Product(
      id: lowest - 1,
      categoryId: combo.categoryId,
      nameEn: combo.nameEn,
      nameAr: combo.nameAr,
      // The combo's price rides on the selection, not here. This is the
      // fallback nothing reads while `combo` is set.
      price: combo.price,
      taxGroupId: combo.taxGroupId,
      isOpenPrice: true,
    );

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        lines: [
          ...ticket.lines,
          TicketLine(
            product: product,
            quantity: quantity,
            note: note,
            combo: selection,
          ),
        ],
      )),
    );
  }

  /// Charge for something that is not on the menu (§17).
  ///
  /// A delivery fee, a birthday cake somebody brought in, a corkage. It becomes
  /// an ordinary line — it is discounted, voided, taxed and printed like any
  /// other — because the only thing unusual about it is that no menu item is
  /// behind it.
  ///
  /// **The id is allocated from the ticket, and is negative.** `TicketLine`
  /// merges on the product id, so two one-off charges sharing an id would
  /// become one line reading `2×` at whichever price was typed first. Negative
  /// keeps them clear of every real menu item; per-ticket uniqueness is all
  /// that is needed, because the key never leaves the ticket.
  static TicketResult addOpenPriceLine(
    Ticket ticket, {
    required String name,
    required Money price,
    int quantity = 1,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return TicketResult.refused(const OpenItemNeedsName());
    if (price.minor < 0) return TicketResult.refused(const PriceBelowZero());
    if (quantity <= 0) return TicketResult.refused(const NothingToTender());

    // One below the lowest already here, so re-adding after a removal cannot
    // reuse an id a discount or a void is still pointing at.
    final lowest = ticket.lines
        .map((l) => l.product.id)
        .fold(0, (min, id) => id < min ? id : min);

    return addLine(
      ticket,
      Product.openPrice(id: lowest - 1, name: trimmed, price: price),
      quantity: quantity,
    );
  }

  /// Set or clear what the kitchen is told about one line.
  ///
  /// An empty note clears it — an empty string in the `note` column reads as
  /// "somebody typed something" when nobody did.
  ///
  /// Refused for a line not on the ticket or already sent, and deliberately
  /// no event row. A note changes nothing about what anybody is charged, and an audit ledger
  /// that recorded every typo in "no onions" would bury the rows that matter.
  ///
  /// Draft lines only (XORD-067): a sent line's note is what the kitchen was
  /// told, and changing it afterwards would make the bill and the kitchen
  /// ticket describe different meals. A sent line of the same item in an
  /// earlier round is left alone.
  static TicketResult setLineNote(Ticket ticket, String lineKey, String note) {
    final line = ticket.lineFor(lineKey, prefer: _isDraft);
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
    if (line.stage != LineStage.draft) {
      return TicketResult.refused(WrongStageForAct(lineKey, line.stage));
    }

    final trimmed = note.trim();
    return TicketResult.ok(
      ticket.copyWith(
        lines: [
          for (final l in ticket.lines)
            if (l.id == line.id)
              TicketLine(
                // The same line with another note (XORD-065).
                id: l.id,
                product: l.product,
                quantity: l.quantity,
                modifiers: l.modifiers,
                // Passed positionally through the constructor rather than
                // `copyWith`, because `copyWith`'s null means "leave it alone"
                // and clearing a note has to be possible.
                note: trimmed.isEmpty ? null : trimmed,
                stage: l.stage,
                roundNumber: l.roundNumber,
                voided: l.voided,
                priceOverride: l.priceOverride,
                // Every other field carried over: leaving one out charges
                // the free options and strips the combo (XORD-067).
                includedAllowance: l.includedAllowance,
                combo: l.combo,
              )
            else
              l,
        ],
      ),
    );
  }

  /// Sell one line at a price somebody set by hand.
  ///
  /// [price] is the **whole unit price**, modifiers included — what the
  /// customer pays for one of these. Anything else forces the cashier to do
  /// arithmetic in their head about extras, at a counter, which is where
  /// mistakes come from.
  ///
  /// Allowed at either stage. Repricing food the kitchen has already made is a
  /// money decision, not a kitchen one, and it is exactly the case a manager
  /// reaches for when a customer complains about a dish they have eaten half of.
  ///
  /// [limit] closes the discount bypass — see [PriceBelowLimit]. Pass null when
  /// a supervisor has already approved this specific reduction, exactly as the
  /// discount sheet does.
  static TicketResult overridePrice(
    Ticket ticket,
    String lineKey,
    Money price, {
    required int by,
    required DateTime now,
    DiscountLimit? limit,
    int? reasonId,
    String? note,
    String? approvedByName,
    int? approvedByStaffId,
  }) {
    final line = ticket.lineFor(lineKey, prefer: (l) => !l.isVoided);
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
    if (line.isVoided) return TicketResult.refused(AlreadyVoided(lineKey));
    if (price.minor < 0) return TicketResult.refused(const PriceBelowZero());
    if (price.minor == line.unitPrice.minor) {
      return TicketResult.refused(PriceUnchanged(lineKey));
    }

    // Measured against the **menu** price, not the current one. Otherwise two
    // overrides in a row each look small while together they clear the ceiling.
    final base = line.menuUnitPrice * line.quantity;
    final reduction = base - (price * line.quantity);

    // Only a reduction is limited. Charging *more* than the menu price gives
    // nothing away, so there is no ceiling to breach — it is still recorded,
    // still reasoned, and still shows on the receipt.
    if (limit != null &&
        reduction.minor > 0 &&
        !limit.permits(base: base, amount: reduction)) {
      return TicketResult.refused(
        PriceBelowLimit(lineKey: lineKey, reduction: reduction, base: base),
      );
    }

    final override = PriceOverride(
      price: price,
      // The menu price, not whatever a previous override left behind. "Was
      // 50.00" has to mean the menu, or a second override quotes the first
      // one's discount as if it were the list price.
      original: line.menuUnitPrice,
      byStaffId: by,
      at: now,
      reasonId: reasonId,
      note: note,
      approvedByStaffId: approvedByStaffId,
      approvedByName: approvedByName,
    );

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        lines: [
          for (final l in ticket.lines)
            if (l.id == line.id) l.copyWith(priceOverride: override) else l,
        ],
        lineEvents: [
          ...ticket.lineEvents,
          TicketLineEvent(
            lineKey: line.key,
            lineId: line.id,
            event: TicketLineEventKind.priceOverridden,
            staffId: by,
            at: now,
            unitPriceBefore: line.unitPrice.minor,
            unitPriceAfter: price.minor,
            reasonId: reasonId,
            note: note,
            approvedByStaffId: approvedByStaffId,
          ),
        ],
      )),
    );
  }

  /// Put a repriced line back on the menu price.
  ///
  /// Recorded as another `price_overridden` event rather than by deleting the
  /// first. The ledger says what happened, in order; a correction that erased
  /// its predecessor would let somebody reprice, sell, and tidy up after.
  ///
  /// [approvedByStaffId] is who allowed it when [by] may not reprice: this is
  /// the last word on the line's price, so it is the event the platform is sent.
  static TicketResult clearPriceOverride(
    Ticket ticket,
    String lineKey, {
    required int by,
    required DateTime now,
    int? approvedByStaffId,
  }) {
    final line = ticket.lineFor(lineKey, prefer: (l) => l.isRepriced);
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
    if (!line.isRepriced) return TicketResult.refused(PriceUnchanged(lineKey));

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        lines: [
          for (final l in ticket.lines)
            if (l.id == line.id)
              l.copyWith(clearPriceOverride: true)
            else
              l,
        ],
        lineEvents: [
          ...ticket.lineEvents,
          TicketLineEvent(
            lineKey: line.key,
            lineId: line.id,
            event: TicketLineEventKind.priceOverridden,
            staffId: by,
            at: now,
            unitPriceBefore: line.unitPrice.minor,
            unitPriceAfter: line.menuUnitPrice.minor,
            approvedByStaffId: approvedByStaffId,
          ),
        ],
      )),
    );
  }

  static TicketResult applyLineDiscount(
    Ticket ticket,
    String lineKey,
    Discount discount, {
    required DateTime now,
    required int appliedBy,
    DiscountLimit? limit,
    bool hasCustomer = false,
    int? reasonId,
    String? note,
    String? approvedByName,
    int? approvedByStaffId,
  }) {
    final line = ticket.lineFor(
      lineKey,
      prefer: (l) => !l.isVoided && ticket.discountOn(l) == null,
    );
    if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));

    final existing = ticket.discountOn(line);
    if (existing != null) return TicketResult.refused(AlreadyDiscounted(existing));

    final refusal = _offered(
      discount,
      ticket: ticket,
      now: now,
      hasCustomer: hasCustomer,
      base: line.lineTotal,
      productId: line.product.id,
      categoryId: line.product.categoryId,
    );
    if (refusal != null) return TicketResult.refused(refusal);

    return _apply(
      ticket,
      base: line.lineTotal,
      amount: discount.amountOn(line.lineTotal),
      line: line,
      discount: discount,
      appliedBy: appliedBy,
      limit: limit,
      reasonId: reasonId,
      note: note,
      approvedByName: approvedByName,
      approvedByStaffId: approvedByStaffId,
    );
  }

  /// Take a configured discount off the whole bill.
  static TicketResult applyOrderDiscount(
    Ticket ticket,
    Discount discount, {
    required DateTime now,
    required int appliedBy,
    DiscountLimit? limit,
    bool hasCustomer = false,
    int? reasonId,
    String? note,
    String? approvedByName,
    int? approvedByStaffId,
  }) {
    final existing = ticket.orderDiscounts.firstOrNull;
    if (existing != null) return TicketResult.refused(AlreadyDiscounted(existing));

    final base = _orderDiscountBase(ticket);
    final refusal = _offered(
      discount,
      ticket: ticket,
      now: now,
      hasCustomer: hasCustomer,
      base: base,
    );
    if (refusal != null) return TicketResult.refused(refusal);

    return _apply(
      ticket,
      base: base,
      amount: discount.amountOn(base),
      line: null,
      discount: discount,
      appliedBy: appliedBy,
      limit: limit,
      reasonId: reasonId,
      note: note,
      approvedByName: approvedByName,
      approvedByStaffId: approvedByStaffId,
    );
  }

  /// A discount a person typed rather than one the business configured.
  ///
  /// SRS §16 `DISCOUNT.CUSTOM_VALUE`. It carries no `discountId` — there is no
  /// configuration behind it — and everything about it therefore has to be
  /// snapshotted, which the applied record does anyway.
  static TicketResult applyCustomDiscount(
    Ticket ticket, {
    required String name,
    required DiscountKind kind,
    required int appliedBy,
    int? valueBp,
    Money? valueMinor,
    String? lineKey,
    DiscountLimit? limit,
    int? reasonId,
    String? note,
    String? approvedByName,
    int? approvedByStaffId,
  }) {
    final Money base;
    TicketLine? line;
    if (lineKey == null) {
      final existing = ticket.orderDiscounts.firstOrNull;
      if (existing != null) {
        return TicketResult.refused(AlreadyDiscounted(existing));
      }
      base = _orderDiscountBase(ticket);
    } else {
      line = ticket.lineFor(
        lineKey,
        prefer: (l) => !l.isVoided && ticket.discountOn(l) == null,
      );
      if (line == null) return TicketResult.refused(LineNotOnTicket(lineKey));
      final existing = ticket.discountOn(line);
      if (existing != null) {
        return TicketResult.refused(AlreadyDiscounted(existing));
      }
      base = line.lineTotal;
    }

    if (base.isZero) return const TicketResult.refused(NothingToDiscount());

    // Priced through the same path a configured discount takes, so a typed 15%
    // and a configured 15% cannot round differently.
    final raw = switch (kind) {
      DiscountKind.percentage => base.percentBp(valueBp ?? 0),
      DiscountKind.fixed => valueMinor ?? base.copyWith(minor: 0),
    };
    final amount = raw.minor > base.minor ? base : raw;

    return _apply(
      ticket,
      base: base,
      amount: amount,
      line: line,
      nameSnapshot: name,
      kind: kind,
      valueBp: valueBp,
      valueMinor: valueMinor,
      appliedBy: appliedBy,
      limit: limit,
      reasonId: reasonId,
      note: note,
      approvedByName: approvedByName,
      approvedByStaffId: approvedByStaffId,
    );
  }

  /// [ticket] with every discount priced against what it now comes off — the
  /// same funnel every mutation here ends in, for a ticket assembled outside
  /// the engine (a cloud table rebuilt from the platform with the discounts
  /// this till has not yet got onto it laid back on top).
  ///
  /// Public rather than re-implemented by the caller, because a second copy
  /// of the percentage-and-ceiling arithmetic is a second place for 10% to
  /// round differently.
  static Ticket repriceDiscounts(Ticket ticket) => _repriced(ticket);

  /// Take a discount back off. [lineKey] null removes the order-level one.
  ///
  /// [lineKey] is the line's id, or a key that names one line.
  static Ticket removeDiscount(Ticket ticket, {String? lineKey}) {
    final line = lineKey == null ? null : ticket.lineFor(lineKey);
    return _repriced(
      ticket.copyWith(
        discounts: ticket.discounts.where((d) {
          if (lineKey == null) return !d.isOrderLevel;
          if (d.isOrderLevel) return true;
          if (line == null) return d.lineKey != lineKey;
          return ticket.lineOf(d)?.id != line.id;
        }).toList(),
      ),
    );
  }

  /// What an order-level discount comes off: the goods still being charged
  /// for, less anything already taken off those lines.
  ///
  /// Chargeable lines only, as [Ticket.totals] counts them. This summed every
  /// line, voided ones included, so "10% off the bill" on a table with a
  /// voided main came to 10% of food the customer was no longer paying for.
  static Money _orderDiscountBase(Ticket ticket) {
    final zero = Money(0, currency: ticket.currency, exponent: ticket.exponent);
    final chargeable = ticket.chargeableLines;
    final subtotal = chargeable.fold(zero, (sum, line) => sum + line.lineTotal);
    final lineDiscounts = ticket.lineDiscounts
        .where((d) => ticket.lineOf(d)?.isVoided == false)
        .fold(zero, (sum, d) => sum + d.amount);
    return (subtotal - lineDiscounts).clampToZero();
  }

  /// Every discount on [ticket], priced against what it now comes off
  /// (XORD-103).
  ///
  /// An applied discount used to keep the amount it came to on the day it was
  /// applied. Found live on 2026-12-14: 50% off ten sandwiches at 105.00 is
  /// 525.00, and with the quantity cut to one the line was 105.00, the
  /// discount still 525.00 and the bill 0.00. So every mutation that moves
  /// what a discount comes off ends here:
  ///
  /// - a **percentage** is its rate of the current base, held to the
  ///   configured ceiling it was applied under;
  /// - a **fixed** amount is its configured value, held to the base — from the
  ///   value each time, not the last amount, or one clamped by a smaller bill
  ///   would never come back when the bill grew again;
  /// - **line discounts first**, then the order's, which comes off what they
  ///   leave;
  /// - a discount whose line has left the ticket goes with it, as
  ///   [cancelLine] always did — left behind, it reattached itself to the
  ///   next line of the same dish;
  /// - one that re-prices to nothing is taken off, because
  ///   `pos_order_discounts.amount_minor > 0` and a sale the database refuses
  ///   is found with the customer at the counter.
  ///
  /// A voided line's discount is left as it was: the line stays as a record,
  /// [Ticket.totals] already leaves both out, and its amount is what the
  /// voided record says was given.
  ///
  /// Rejected: re-pricing inside [Ticket.totals] instead, which would have
  /// needed no funnel. The amount on [AppliedDiscount] is what is written to
  /// `pos_order_discounts`, sent to the platform as `discount.amount_minor`
  /// and printed on the slip; a total computed one way and a stored amount
  /// another is the mismatch this fixes, moved somewhere harder to see.
  static Ticket _repriced(Ticket ticket) {
    if (ticket.discounts.isEmpty) return ticket;
    final lineDone = <AppliedDiscount>[];
    for (final d in ticket.discounts) {
      if (d.isOrderLevel) {
        lineDone.add(d);
        continue;
      }
      // The line it came off (XORD-065: by id, not by the first line of the
      // same dish). Gone: the discount goes too. Voided: kept as the record.
      final line = ticket.lineOf(d);
      if (line == null) continue;
      if (line.isVoided) {
        lineDone.add(d);
        continue;
      }
      final amount = _pricedOn(d, line.lineTotal);
      if (amount.minor > 0) lineDone.add(d.withAmount(amount));
    }

    final base = _orderDiscountBase(ticket.copyWith(discounts: lineDone));
    final discounts = <AppliedDiscount>[];
    for (final d in lineDone) {
      if (!d.isOrderLevel) {
        discounts.add(d);
        continue;
      }
      final amount = _pricedOn(d, base);
      if (amount.minor > 0) discounts.add(d.withAmount(amount));
    }
    return ticket.copyWith(discounts: discounts);
  }

  /// What [discount] comes to on [base]. The same arithmetic as
  /// [Discount.amountOn], from the snapshot rather than the configuration —
  /// the configuration may have changed since, and the customer was quoted
  /// this one.
  static Money _pricedOn(AppliedDiscount discount, Money base) {
    final raw = switch (discount.kind) {
      // No rate is a payload from an older build that kept only the amount.
      // Re-pricing it from "0%" would erase it; it is held to its base instead.
      DiscountKind.percentage => switch (discount.valueBp) {
        final bp? => base.percentBp(bp),
        null => discount.amount,
      },
      DiscountKind.fixed => discount.valueMinor ?? discount.amount,
    };
    final ceiling = discount.ceiling;
    final capped = ceiling != null && raw.minor > ceiling.minor
        ? base.copyWith(minor: ceiling.minor)
        : raw;
    return capped.minor > base.minor ? base : capped;
  }

  /// Why this discount is not on offer here, or null if it is.
  static TicketRefusal? _offered(
    Discount discount, {
    required Ticket ticket,
    required DateTime now,
    required bool hasCustomer,
    required Money base,
    int? productId,
    int? categoryId,
  }) {
    if (base.isZero) return const NothingToDiscount();
    if (!discount.isLiveAt(now)) return DiscountNotOffered(discount);
    if (!discount.targets.allowsOrderType(ticket.orderType)) {
      return DiscountNotOffered(discount);
    }
    if (productId != null &&
        categoryId != null &&
        !discount.targets.allowsProduct(
          productId: productId,
          categoryId: categoryId,
        )) {
      return DiscountNotOffered(discount);
    }
    final minimum = discount.minOrder;
    if (minimum != null && base.minor < minimum.minor) {
      return DiscountNotOffered(discount);
    }
    if (discount.requiresCustomer && !hasCustomer) {
      return DiscountRequiresCustomer(discount);
    }
    return null;
  }

  /// The last step every path shares: check the ceiling, then record it.
  static TicketResult _apply(
    Ticket ticket, {
    required Money base,
    required Money amount,
    required TicketLine? line,
    required int appliedBy,
    Discount? discount,
    String? nameSnapshot,
    DiscountKind? kind,
    int? valueBp,
    Money? valueMinor,
    DiscountLimit? limit,
    int? reasonId,
    String? note,
    String? approvedByName,
    int? approvedByStaffId,
  }) {
    if (amount.isZero) return const TicketResult.refused(NothingToDiscount());

    // Skipped entirely once a supervisor has approved: the caller passes no
    // limit on the second attempt, which is what "lent for this one action"
    // means.
    if (limit != null && !limit.permits(base: base, amount: amount)) {
      return TicketResult.refused(
        DiscountAboveLimit(limit: limit, requested: amount, base: base),
      );
    }

    return TicketResult.ok(
      _repriced(ticket.copyWith(
        discounts: [
          ...ticket.discounts,
          AppliedDiscount(
            discountId: discount?.id,
            lineKey: line?.key,
            lineId: line?.id,
            nameSnapshot: nameSnapshot ?? discount!.nameEn,
            kind: kind ?? discount!.kind,
            valueBp: valueBp ?? discount?.valueBp,
            valueMinor: valueMinor ?? discount?.valueMinor,
            amount: amount,
            appliedByStaffId: appliedBy,
            reasonId: reasonId,
            note: note,
            approvedByName: approvedByName,
            approvedByStaffId: approvedByStaffId,
            ceiling: discount?.maxDiscount,
            // What it comes to now is what was agreed: by [limit] above, or
            // by the supervisor named beside it.
            agreedAmount: amount,
            agreedBase: base,
          ),
        ],
      )),
    );
  }

  /// Discard everything. Used by "Void ticket" and by starting a new sale.
  static Ticket clear(Ticket ticket, {required String newId}) => Ticket(
    id: newId,
    orderType: ticket.orderType,
    taxConfig: ticket.taxConfig,
    currency: ticket.currency,
    exponent: ticket.exponent,
  );

  /// What [tickets] come to together — each one's total, as it would be
  /// charged, added up.
  ///
  /// For the close-shift dialog, which has to say how much is still sitting
  /// on tables and on hold before somebody counts the drawer (S3-5): the
  /// audit watched a shift closed with an 80.00 ticket parked and no mention
  /// of it. Here rather than in the widget because it is money, and money is
  /// added up in one place. Zero for no tickets.
  static Money totalOf(Iterable<Ticket> tickets) => tickets.fold(
    Money.zero,
    (sum, ticket) => sum + ticket.totals.total,
  );
}
