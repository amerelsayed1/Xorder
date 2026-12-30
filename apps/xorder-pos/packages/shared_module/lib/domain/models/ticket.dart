import 'dart:math';

import 'customer.dart';
import 'package:collection/collection.dart';

import '../../core/money/money.dart';
import '../../core/money/rounding.dart';
import 'service_charge.dart';
import 'tax.dart';
import 'catalog.dart';
import 'combo.dart';
import 'discount.dart';
import 'free_bill.dart';

/// The order types the till can sell. Which of these are *offered* comes from
/// `branch.supported_order_types` (POS-BE-005) — never hardcoded on screen.
enum OrderType {
  dineIn('dine_in'),
  takeaway('takeaway'),
  delivery('delivery'),
  driveThru('drive_thru');

  /// No display label here on purpose: the ticket is pure domain, and the words
  /// for these belong to whichever language the till speaks. See
  /// `app/labels.dart`.
  const OrderType(this.wire);

  final String wire;

  /// Wire values that mean one of these by another name.
  ///
  /// The platform has two vocabularies for the same idea: the onboarding
  /// wizard and the plan features say `pickup`, the POS says `takeaway`.
  /// They are the same act — a customer collecting food — and a branch
  /// onboarded through the wizard must not lose its takeaway tab because two
  /// screens disagree about a word. Same tolerance `DeploymentMode.fromWire`
  /// already applies to its own legacy names.
  static const _synonyms = <String, OrderType>{
    'pickup': OrderType.takeaway,
    'take_away': OrderType.takeaway,
    'dinein': OrderType.dineIn,
    'drivethru': OrderType.driveThru,
    'drive_through': OrderType.driveThru,
  };

  static OrderType? fromWire(String value) =>
      OrderType.values.firstWhereOrNull((t) => t.wire == value) ??
      _synonyms[value];
}

/// Whether a line has been fired to the kitchen yet.
enum LineStage { draft, sent }

/// A line that was thrown away after the kitchen had already made it.
///
/// **Only ever set on a sent line.** Removing something before it is fired is
/// housekeeping and leaves no trace on the bill; voiding one after it is cooked
/// is waste with a cost attached, and the two must not be recorded as the same
/// act — that distinction is the whole reason this type exists rather than a
/// boolean.
class LineVoid {
  const LineVoid({
    required this.byStaffId,
    required this.at,
    this.reasonId,
    this.note,
    this.approvedByStaffId,
    this.approvedByName,
  });

  final int byStaffId;
  final DateTime at;
  final int? reasonId;
  final String? note;

  /// Set when the person doing it needed a supervisor to lend the permission.
  final int? approvedByStaffId;
  final String? approvedByName;
}

/// What happened to a line, for the record.
///
/// Accumulated on the ticket and written to `pos_order_line_events` at
/// settlement. It has to ride the ticket rather than be written as it happens,
/// because a line cancelled before the first round is sent belongs to an order
/// row that does not exist yet — which is exactly why the table keys on
/// `line_key` rather than a line id.
/// A line sold at a price that is not the menu price.
///
/// A snapshot, like [LineVoid] — it carries the price that was replaced as well
/// as the one that replaced it, because "was 50.00, now 40.00" is the sentence
/// a receipt and an audit both need, and the menu price will have moved on by
/// the time anybody asks.
///
/// It overrides the **whole unit price**, modifiers folded in. That is what a
/// cashier means by "make it 40": the customer pays 40 for that item, not 40
/// plus whatever the extras came to.
class PriceOverride {
  const PriceOverride({
    required this.price,
    required this.original,
    required this.byStaffId,
    required this.at,
    this.reasonId,
    this.note,
    this.approvedByStaffId,
    this.approvedByName,
  });

  /// What the customer pays per unit now.
  final Money price;

  /// What they would have paid. Kept so the cart can strike it through and the
  /// ledger can say what the change was worth.
  final Money original;

  final int byStaffId;
  final DateTime at;
  final int? reasonId;
  final String? note;

  /// Set when the reduction was past the person's limit and a supervisor lent
  /// the permission. Both names on the record, as everywhere else.
  final int? approvedByStaffId;
  final String? approvedByName;

  /// What the business gave up, per unit. Negative when the price went *up*,
  /// which is legitimate and rare.
  Money get reduction => original - price;
}

class TicketLineEvent {
  const TicketLineEvent({
    required this.lineKey,
    required this.event,
    required this.staffId,
    required this.at,
    this.lineId,
    this.quantityBefore,
    this.quantityAfter,
    this.unitPriceBefore,
    this.unitPriceAfter,
    this.reasonId,
    this.note,
    this.approvedByStaffId,
  });

  final String lineKey;

  /// [TicketLine.id] of the line this happened to (XORD-065). The key is not
  /// enough: two rounds of one dish share it. Null on an event read from a
  /// payload an older build wrote, which then falls back to the key.
  final String? lineId;

  /// One of the values `pos_order_line_events.event` allows. A string this
  /// build invents that the CHECK constraint does not know would fail the whole
  /// settlement transaction, which is why it is only ever set from
  /// [TicketLineEventKind].
  final String event;

  final int staffId;
  final DateTime at;
  final int? quantityBefore;
  final int? quantityAfter;

  /// Minor units, and only on a `price_overridden` event. Migration 9
  /// provisioned both columns for exactly this.
  final int? unitPriceBefore;
  final int? unitPriceAfter;

  final int? reasonId;
  final String? note;
  final int? approvedByStaffId;
}

/// The events this build writes. Mirrors migration 9's CHECK constraint.
abstract final class TicketLineEventKind {
  static const removedBeforeSend = 'removed_before_send';
  static const voidedAfterSend = 'voided_after_send';
  static const priceOverridden = 'price_overridden';
}

/// One line on a ticket.
///
/// The line *key* — product id plus sorted modifier ids — is what merges
/// quantities. Two "Mixed Grill, medium, extra bread" become `2×`; the same
/// product with different modifiers stays a separate line.
///
/// The key is **not** the line's address (XORD-065): the same burger sent in
/// round 1 and again in round 2 is two lines with one key. [id] is the
/// address — every act on one line (void, cancel, note, price, discount)
/// names it.
class TicketLine {
  TicketLine({
    String? id,
    required this.product,
    required this.quantity,
    this.modifiers = const [],
    this.note,
    this.stage = LineStage.draft,
    this.roundNumber,
    this.voided,
    this.priceOverride,
    this.includedAllowance = Money.zero,
    this.combo,
  }) : id = id ?? newLineId();

  /// This line's identity on the ticket. Made once when the line is created
  /// and carried through every `copyWith`, so a quantity change, a note, a
  /// send or a void is still the same line.
  ///
  /// Local to the ticket: it is not written to `pos_order_lines` (the row's
  /// own id is) and not sent to the platform, which keeps the key.
  final String id;

  static final String _session = Random.secure()
      .nextInt(1 << 32)
      .toRadixString(36);
  static int _next = 0;

  /// A fresh line id: unique in this run, and — through a random per-run
  /// prefix — unlikely to meet an id a parked ticket brought back from
  /// another one.
  static String newLineId() => 'l$_session-${_next++}';

  final Product product;
  final int quantity;
  final List<Modifier> modifiers;
  final String? note;
  final LineStage stage;
  final int? roundNumber;

  /// Non-null once this line has been voided. The line **stays on the ticket**
  /// — see `Ticket.totals` for what that costs, and the cart panel for why.
  final LineVoid? voided;

  /// Non-null when this line is being sold at a price somebody set by hand.
  final PriceOverride? priceOverride;

  /// Non-null when this line is a meal rather than an item.
  ///
  /// [product] still stands beside it, carrying the combo's name and its
  /// merge key, because every path on the ticket — voids, discounts, price
  /// overrides, the cart, the receipt — is written in terms of one and giving
  /// them all a second shape to handle would be a far larger change than a
  /// combo is worth. What the combo adds is the price and the components.
  final ComboSelection? combo;

  bool get isCombo => combo != null;

  /// Which rate this line attracts.
  ///
  /// A combo's own, when it is one: a meal is taxed as a meal, not as whichever
  /// of its components the merge key happens to name.
  int? get taxGroupId => combo?.taxGroupId ?? product.taxGroupId;

  /// What the modifier groups' free allowances took off this unit.
  ///
  /// A **snapshot**, computed when the line was added, for the same reason
  /// every other price on a ticket is one: a group edited from "two free" to
  /// "one free" tomorrow must not reprice a table that is still sitting there.
  ///
  /// It lives here rather than being recomputed from the modifiers because the
  /// line does not carry its groups — and giving it them so that a *price*
  /// could be re-derived is precisely the coupling snapshots exist to avoid.
  final Money includedAllowance;

  bool get isVoided => voided != null;
  bool get isRepriced => priceOverride != null;

  /// Merge key. Sorted so selection order never splits a line.
  static String keyFor(Product product, List<Modifier> modifiers) {
    return '${product.id}:${_menuIds(modifiers).join(",")}';
  }

  static List<int> _menuIds(List<Modifier> modifiers) => [
    for (final m in modifiers)
      if (m.isOnMenu) m.id,
  ]..sort();

  /// The menu ids of this line's options, sorted: what is stored and sent.
  /// An option known only by name ([Modifier.named]) has none.
  List<int> get modifierIds => _menuIds(modifiers);

  String get key => keyFor(product, modifiers);

  /// Price of one unit including its modifiers. Exact integer arithmetic.
  ///
  /// An override replaces the whole figure rather than adjusting it, so adding
  /// a modifier to a repriced line does not quietly walk the price back up
  /// past what was agreed.
  Money get unitPrice => priceOverride?.price ?? menuUnitPrice;

  /// What this line would cost at menu prices. Struck through in the cart when
  /// [priceOverride] is set, and the base a limit is measured against.
  ///
  /// The free allowance comes off here rather than at the point the modifiers
  /// were chosen, so the line keeps **every** modifier for the kitchen and the
  /// receipt while charging for only the ones past the allowance.
  Money get menuUnitPrice {
    // A combo's price is its own, never the sum of its parts — that is the
    // entire point of one. Modifiers do not apply: the components are real
    // items, and a modifier belongs to an item rather than to a meal.
    final selection = combo;
    if (selection != null) return selection.unitPrice;

    final gross = priceWithOptions(product, modifiers);
    // Guarded on zero rather than subtracted unconditionally. `Money.zero` is
    // EGP, and taking it off a Kuwaiti price trips the currency assertion —
    // which is the assertion doing its job: an allowance of nothing has no
    // currency, and pretending it has one is how a three-decimal ticket dies.
    if (includedAllowance.minor == 0) return gross;
    return (gross - includedAllowance).clampToZero();
  }

  Money get lineTotal => unitPrice * quantity;

  String modifierSummary(String locale) =>
      modifiers.map((m) => m.displayName(locale)).join(' · ');

  /// What this line is called on a receipt and a kitchen docket.
  String displayName(String locale) =>
      combo?.displayName(locale) ?? product.displayName(locale);

  TicketLine copyWith({
    int? quantity,
    LineStage? stage,
    int? roundNumber,
    String? note,
    LineVoid? voided,
    PriceOverride? priceOverride,
    Money? includedAllowance,
    ComboSelection? combo,
    /// Put the line back on the menu price. Needed as a flag because null in
    /// [priceOverride] already means "leave it alone", and every other
    /// `copyWith` here reads the same way.
    bool clearPriceOverride = false,
  }) => TicketLine(
    id: id,
    product: product,
    quantity: quantity ?? this.quantity,
    modifiers: modifiers,
    note: note ?? this.note,
    stage: stage ?? this.stage,
    roundNumber: roundNumber ?? this.roundNumber,
    voided: voided ?? this.voided,
    priceOverride: clearPriceOverride
        ? null
        : (priceOverride ?? this.priceOverride),
    includedAllowance: includedAllowance ?? this.includedAllowance,
    combo: combo ?? this.combo,
  );
}

/// A tender taken against a ticket. Split payment is n of these.
class Tender {
  const Tender({
    required this.typeId,
    required this.label,
    required this.amount,
    this.reference,
    this.countsAsCash = false,
  });

  final int typeId;
  final String label;
  final Money amount;

  /// Whether this put notes in the drawer, **as the tender type said at the
  /// moment it was taken**.
  ///
  /// Snapshotted rather than looked up, for the same reason the label is. A
  /// business that decides on Thursday its wallet counts as cash must not
  /// change what Tuesday's cash-up said the drawer should have held — the
  /// manager investigating Tuesday's variance needs the number Tuesday was
  /// judged against.
  final bool countsAsCash;

  /// Card auth code for a payment taken on a standalone bank terminal. The POS
  /// is not a payment processor and stores no card data.
  final String? reference;
}

/// Tax and service configuration.
///
/// **This is read-only device config until POS-BE-013 is `READY`.** The server
/// must become the author of tax; a till that invents its own tax rate produces
/// numbers nobody can audit. Every receipt printed from device config says so.
/// Whether menu prices already contain the tax (§37, §85).
///
/// **A business is one or the other, not a mixture.** Egypt prices
/// exclusive; much of the Gulf and the UK price inclusive. Per-tax
/// inclusivity — which the plan's §37 sketched — would let a business say
/// "food is inclusive, the levy is not", which is a receipt no customer can
/// check and an arithmetic nobody can explain at the counter.
enum TaxMode {
  /// The rate is added on top. What every ticket written before this was.
  exclusive('exclusive'),

  /// The rate is already inside the price and is extracted for the filing.
  inclusive('inclusive');

  const TaxMode(this.wire);

  final String wire;

  /// Unknown values fall back to [exclusive] — the mode every existing
  /// business is on, so a row this build cannot read changes nobody's bill.
  static TaxMode fromWire(String? value) {
    for (final mode in values) {
      if (mode.wire == value) return mode;
    }
    return exclusive;
  }
}

class TaxConfig {
  const TaxConfig({
    this.serviceBp = 1200,
    this.vatBp = 1400,
    this.serviceDineInOnly = true,
    this.source = TaxSource.deviceConfig,
    this.taxGroups = const [],
    this.serviceCharges = const [],
    this.taxMode = TaxMode.exclusive,
  });

  /// The rates this business charges (§17, ETA).
  ///
  /// Empty is the normal case and means "one rate for everything, at
  /// [vatBp]" — which is what every ticket written before this existed was
  /// charged, and what a business that has configured nothing still gets.
  final List<TaxGroup> taxGroups;

  /// The rate a product falls back to when it names no group.
  TaxGroup get defaultTaxGroup {
    for (final group in taxGroups) {
      if (group.isDefault) return group;
    }
    // Built from `vatBp` rather than from `TaxGroup.standard`, so a branch
    // configured at 15% keeps charging 15% instead of silently reverting to
    // Egypt's headline rate.
    return TaxGroup(
      id: 0,
      nameEn: TaxGroup.standard.nameEn,
      nameAr: TaxGroup.standard.nameAr,
      rateBp: vatBp,
      isDefault: true,
    );
  }

  /// The group [id] names, or the default when it names none this build knows.
  TaxGroup groupFor(int? id) {
    if (id == null) return defaultTaxGroup;
    for (final group in taxGroups) {
      if (group.id == id) return group;
    }
    // A product pointing at a group this terminal has not synced yet. The
    // default is the safe answer: under-charging tax is a debt the business
    // owes, over-charging it is money taken from a customer.
    return defaultTaxGroup;
  }

  /// Service charge in basis points — 1200 = 12%.
  final int serviceBp;

  /// VAT in basis points — 1400 = 14%. Applied to subtotal + service.
  final int vatBp;
  final bool serviceDineInOnly;
  final TaxSource source;

  /// What the business adds on top of the food (§38).
  ///
  /// Empty is the normal case and means "one charge, at [serviceBp], on the
  /// order types [serviceDineInOnly] allows" — which is what every ticket
  /// written before this existed was charged. The same fallback shape
  /// [defaultTaxGroup] uses, and for the same reason: a business that has
  /// configured nothing keeps being charged what it was.
  final List<ServiceCharge> serviceCharges;

  /// Whether the prices on the menu already contain the tax.
  ///
  /// Defaults to [TaxMode.exclusive], which is what every ticket written
  /// before this existed was priced as — so a business that has not been
  /// asked the question keeps being charged exactly what it was.
  final TaxMode taxMode;

  bool get isInclusive => taxMode == TaxMode.inclusive;

  bool appliesServiceTo(OrderType type) =>
      !serviceDineInOnly || type == OrderType.dineIn;

  /// The same config with §38's charges attached.
  TaxConfig withServiceCharges(List<ServiceCharge> charges) => TaxConfig(
    serviceBp: serviceBp,
    vatBp: vatBp,
    serviceDineInOnly: serviceDineInOnly,
    source: source,
    taxGroups: taxGroups,
    serviceCharges: charges,
    taxMode: taxMode,
  );

  /// The same object with the business's named rates folded in.
  ///
  /// **Nothing populated [taxGroups] until this existed.** Products have carried
  /// `tax_group_id` since Wave M and `pos_tax_groups` has been seeded since the
  /// installer wrote it, but the list arrived empty on every till — so
  /// [defaultTaxGroup] answered every lookup and a product a business had
  /// marked zero-rated was charged the standard rate anyway. An empty list still
  /// leaves everything untouched, which is why a business that has configured
  /// nothing is charged exactly what it was.
  TaxConfig withTaxGroups(List<TaxGroup> groups) => TaxConfig(
    serviceBp: serviceBp,
    vatBp: vatBp,
    serviceDineInOnly: serviceDineInOnly,
    source: source,
    taxGroups: groups,
    serviceCharges: serviceCharges,
    taxMode: taxMode,
  );

  /// What an order of [type] is charged on top of [base], split by whether VAT
  /// applies to it.
  ///
  /// Falls back to the single configured rate when no charges are set up, so
  /// this is arithmetically identical to what it replaced on a business that
  /// has not touched the new screen. Every automatic charge that applies is
  /// summed; each rounds once, because two charges are two lines a customer
  /// can check rather than one number split in half.
  ServiceTotal serviceFor(OrderType type, {required Money base}) {
    if (serviceCharges.isEmpty) {
      final legacy = appliesServiceTo(type)
          ? base.percentBp(serviceBp)
          : Money(0, currency: base.currency, exponent: base.exponent);
      return ServiceTotal(
        taxable: legacy,
        untaxed: Money(0, currency: base.currency, exponent: base.exponent),
      );
    }

    var taxable = Money(0, currency: base.currency, exponent: base.exponent);
    var untaxed = taxable;
    for (final charge in serviceCharges) {
      if (!charge.appliesTo(type)) continue;
      final amount = charge.on(base);
      if (charge.isTaxable) {
        taxable += amount;
      } else {
        untaxed += amount;
      }
    }
    return ServiceTotal(taxable: taxable, untaxed: untaxed);
  }

  /// Value equality, because callers compare configurations to decide whether
  /// anything actually changed — and an identity comparison there would
  /// rewrite a live ticket on every sync pass.
  ///
  /// **Every field that moves a total is in here.** It once compared only the
  /// four scalars, so `TicketController`'s `previous == next` guard read a
  /// business switching to inclusive prices, or its tax groups arriving a
  /// beat after its rates, as "nothing changed" — and the live ticket kept
  /// pricing with the old rules. The lists compare element-wise through
  /// [TaxGroup] and [ServiceCharge]'s own equality, so what counts as the same
  /// rate or charge is decided once, there, rather than a second time here.
  @override
  bool operator ==(Object other) =>
      other is TaxConfig &&
      other.serviceBp == serviceBp &&
      other.vatBp == vatBp &&
      other.serviceDineInOnly == serviceDineInOnly &&
      other.source == source &&
      other.taxMode == taxMode &&
      const ListEquality<TaxGroup>().equals(other.taxGroups, taxGroups) &&
      const ListEquality<ServiceCharge>().equals(
        other.serviceCharges,
        serviceCharges,
      );

  @override
  int get hashCode => Object.hash(
    serviceBp,
    vatBp,
    serviceDineInOnly,
    source,
    taxMode,
    Object.hashAll(taxGroups),
    Object.hashAll(serviceCharges),
  );
}

enum TaxSource {
  /// Local, read-only, provisional. Receipts must disclose this.
  deviceConfig,

  /// Authored by the server via `GET /api/pos/config` (POS-BE-013).
  server,
}

/// Computed money for a ticket. Pure data — no widget builds this itself.
class TicketTotals {
  const TicketTotals({
    required this.subtotal,
    required this.service,
    required this.vat,
    required this.total,
    required this.paid,
    required this.due,
    required this.change,
    this.discount = const Money(0),
    this.taxLines = const [],
  });

  final Money subtotal;

  /// [vat], broken down by rate — the `tax_lines[]` a filing needs.
  ///
  /// Their amounts sum to [vat] exactly, because [vat] is built from them
  /// rather than the other way round.
  final List<TaxLine> taxLines;

  /// Everything taken off, line discounts and order discounts together.
  ///
  /// Always positive, never a negative subtotal: a discount is its own line on
  /// a receipt and folding it into the goods would make it unauditable.
  final Money discount;

  /// [subtotal] less [discount] — what the food actually came to.
  ///
  /// **This, not [subtotal], is what service and tax are charged on.** See
  /// `Ticket.totals` for why.
  Money get net => subtotal - discount;

  final Money service;
  final Money vat;
  final Money total;
  final Money paid;

  /// What is still owed. Never negative — overpayment is `change`.
  final Money due;
  final Money change;

  bool get isSettled => due.isZero || due.isNegative;
}

/// A diner's table-QR round the platform flagged "needs a check" (POS-BE-038):
/// it was accepted and sent as any round, but something suggests the diner may
/// not be at the table. Staff look, then clear it. Nothing about money depends
/// on it.
class RoundToCheck {
  const RoundToCheck({required this.round, this.reasons = const [], this.placedAt});

  /// The round's sequence, the same number as [TicketLine.roundNumber].
  final int round;

  /// Platform reason codes, strongest first: `off_site`, `off_network`,
  /// `new_customer`, `no_phone`. Unknown codes are kept and shown generically.
  final List<String> reasons;
  final DateTime? placedAt;

  /// Reads `rounds_to_check` from a platform check. Missing, malformed or
  /// empty is "nothing to check" — an older platform sends none.
  static List<RoundToCheck> listFrom(Object? raw) => [
    if (raw is List)
      for (final r in raw)
        if (r is Map && r['round'] is int)
          RoundToCheck(
            round: r['round'] as int,
            reasons: [
              for (final c in (r['reasons'] is List ? r['reasons'] as List : const []))
                if (c is String) c,
            ],
            placedAt: r['placed_at'] is String
                ? DateTime.tryParse(r['placed_at'] as String)?.toUtc()
                : null,
          ),
  ];
}

/// The whole ticket. Immutable; every mutation returns a new instance, which is
/// what makes the engine testable without a widget tree.
class Ticket {
  Ticket({
    required this.id,
    required this.orderType,
    this.tableId,
    this.tableLabel,
    this.guestCount,
    this.lines = const [],
    this.tenders = const [],
    this.discounts = const [],
    this.lineEvents = const [],
    this.taxConfig = const TaxConfig(),
    this.currency = 'EGP',
    this.exponent = 2,
    this.roundsSent = 0,
    this.customer,
    this.seatedAt,
    this.lastSentAt,
    this.freeBill,
    this.roundsToCheck = const [],
  });

  /// Client-generated. This is the `client_transaction_id` the server will
  /// deduplicate on (POS-BE-007) — generated at commit time, not sync time, so
  /// a retry after a timeout carries the same key.
  final String id;
  final OrderType orderType;
  final int? tableId;
  final String? tableLabel;
  final int? guestCount;
  final List<TicketLine> lines;
  final List<Tender> tenders;

  /// Who the food is for (POS-BE-014), when anybody said.
  ///
  /// Null on almost every ticket, and that is the normal case: somebody buys a
  /// coffee and nobody asks their name. It is required in practice only where
  /// `pos_order_types.requires_customer` says so — a delivery has to reach
  /// somebody — and that rule is enforced where order types are, not here.
  final PosCustomer? customer;

  /// What has been taken off, each one a snapshot of the discount as applied.
  ///
  /// One list rather than a field on [TicketLine], because an order-level
  /// discount belongs to no line and putting it on one would be a lie about
  /// what it came off. [AppliedDiscount.lineKey] carries the association.
  final List<AppliedDiscount> discounts;

  /// What has happened to the lines, in order, for `pos_order_line_events`.
  ///
  /// Append-only in practice: nothing removes an event, because the record of a
  /// line being cancelled is not itself cancellable.
  final List<TicketLineEvent> lineEvents;

  final TaxConfig taxConfig;
  final String currency;
  final int exponent;
  final int roundsSent;

  /// When the party sat down — set the first time a table is attached and
  /// kept across a move to another table, because the guests did not arrive
  /// again when the waiter moved them. Cleared with the table.
  ///
  /// The floor reads it for the "seated 42m" timer; nothing about money
  /// depends on it.
  final DateTime? seatedAt;

  /// When the last round went to the kitchen. Null until something is fired.
  final DateTime? lastSentAt;

  /// Who allowed this bill to close at 0.00, why, and who ate it (XORD-107).
  /// Set only by [TicketEngine.closeWithNothingDue], at the moment of closing;
  /// null on every bill that took money.
  ///
  /// On the ticket rather than passed beside it to `OrdersRepository.submit`,
  /// so both submit paths — the till's own and a platform table's settle —
  /// receive it without the interface growing a parameter only one sale in a
  /// thousand uses.
  final FreeBill? freeBill;

  /// Diner rounds on a platform table still waiting for a staff check
  /// (POS-BE-038). Always empty on a till-only ticket.
  final List<RoundToCheck> roundsToCheck;

  Money get _zero => Money(0, currency: currency, exponent: exponent);

  List<TicketLine> get draftLines =>
      lines.where((l) => l.stage == LineStage.draft).toList();

  List<TicketLine> get sentLines =>
      lines.where((l) => l.stage == LineStage.sent).toList();

  /// The lines that are actually being charged for.
  ///
  /// A voided line stays on the ticket so the cashier can show a customer what
  /// happened to it, and is excluded from every total — those two facts
  /// together are the whole point of voiding rather than deleting.
  List<TicketLine> get chargeableLines =>
      lines.where((l) => !l.isVoided).toList();

  bool get isEmpty => lines.isEmpty;

  /// Nothing left that anybody owes for. A ticket of nothing but voided lines
  /// is not an empty ticket — it is a record — but there is nothing to charge.
  bool get hasNothingToCharge => chargeableLines.isEmpty;

  bool get hasDraft => draftLines.any((l) => !l.isVoided);

  /// A seated table shows "Close table"; everything else shows "Charge".
  bool get isSeated => orderType == OrderType.dineIn && tableId != null;

  /// Totals over **every** line, sent and draft alike — the bill is the whole
  /// visit, not the current round.
  ///
  /// **Service and tax are charged on the discounted goods, not the gross.**
  /// That is the one judgement in this method and it is worth stating: if
  /// service were taken on `subtotal`, a fully comped meal would still charge
  /// 12% service and VAT on top of it, and the customer would be handed a bill
  /// for food the business gave away. Discounting the food discounts what is
  /// charged on the food.
  ///
  /// Rounding is still applied **once per charge line** — service and VAT —
  /// which is what keeps the parts footing to the whole.
  TicketTotals get totals {
    final chargeable = chargeableLines;
    final subtotal = chargeable.fold(_zero, (sum, line) => sum + line.lineTotal);

    // A discount on a line that was later voided comes off with it. Leaving it
    // in would credit the customer for something they are no longer being
    // charged for — money off nothing.
    final discount = discounts
        .where((d) => d.isOrderLevel || lineOf(d)?.isVoided == false)
        .fold(_zero, (sum, d) => sum + d.amount);

    // Clamped, not trusted. Nothing in the engine can build a ticket whose
    // discounts exceed its goods, but a ticket rebuilt from a parked payload
    // written by an older build could, and a negative net would propagate into
    // a negative tax and a receipt nobody can read.
    final net = (subtotal - discount).clampToZero();

    // Split by whether VAT applies: the taxable part joins the tax base below,
    // the rest is added to the total and left out of it. A delivery fee
    // collected for an aggregator is not the business's revenue to tax.
    final serviceTotal = taxConfig.serviceFor(orderType, base: net);
    final service = serviceTotal.total;

    // ── Tax, by rate ──────────────────────────────────────────────────────
    //
    // Each line's share of the discount comes off before it is taxed, and the
    // service charge is taxed at the default rate. Bases are accumulated per
    // rate and rounded **once per rate**, never per line: three lines of 33.33
    // at 14% round to 4.67 apiece and sum to 14.01, where the same 99.99 taxed
    // once gives 14.00. Filing is by rate, so per-rate is both what ETA needs
    // and — on a menu where everything shares one rate — arithmetically
    // identical to the single-rate calculation this replaces.
    final bases = <TaxGroup, Money>{};
    void addBase(TaxGroup group, Money amount) {
      if (amount.minor == 0) return;
      bases[group] = (bases[group] ?? _zero) + amount;
    }

    if (subtotal.minor <= 0 || discount.minor <= 0) {
      // Nothing to apportion. The common case, and it avoids a division.
      for (final line in chargeable) {
        addBase(taxConfig.groupFor(line.taxGroupId), line.lineTotal);
      }
    } else {
      // Apportioned by value, with the **last line taking the remainder** so
      // the bases sum to the net exactly. Rounding each share independently
      // would leave a piastre of net untaxed or taxed twice, and a receipt
      // whose parts do not add to its total is one a customer argues with.
      var apportioned = _zero;
      final lines = chargeable.toList();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final share = i == lines.length - 1
            ? net - apportioned
            : line.lineTotal -
                  discount.copyWith(
                    minor: roundHalfUp(
                      discount.minor * line.lineTotal.minor,
                      subtotal.minor,
                    ),
                  );
        apportioned += share;
        addBase(taxConfig.groupFor(line.taxGroupId), share);
      }
    }

    // Service is taxed at the default rate. It is the business's charge for
    // service, not a product, so it does not inherit a zero-rated bottle of
    // water's treatment.
    addBase(taxConfig.defaultTaxGroup, serviceTotal.taxable);

    final taxLines = TaxEngine.linesFor(
      bases,
      inclusive: taxConfig.isInclusive,
    );
    final vat = TaxEngine.totalOf(taxLines, zero: _zero);

    // **Inclusive prices are not added to.** The tax is already inside `net`
    // and `service`, so adding `vat` again would charge it twice — the single
    // most expensive mistake available in this file. What changes is where the
    // number is *reported*, not what the customer pays.
    final total = taxConfig.isInclusive ? net + service : net + service + vat;
    final paid = tenders.fold(_zero, (sum, tender) => sum + tender.amount);
    final balance = total - paid;

    return TicketTotals(
      subtotal: subtotal,
      discount: subtotal.minor < discount.minor ? subtotal : discount,
      service: service,
      vat: vat,
      taxLines: taxLines,
      total: total,
      paid: paid,
      due: balance.clampToZero(),
      change: balance.isNegative ? -balance : _zero,
    );
  }

  /// Discounts already on this ticket, line-level and order-level together.
  List<AppliedDiscount> get lineDiscounts =>
      discounts.where((d) => !d.isOrderLevel).toList();

  List<AppliedDiscount> get orderDiscounts =>
      discounts.where((d) => d.isOrderLevel).toList();

  /// The discount sitting on the line [ref] names (see [lineFor]), if any.
  AppliedDiscount? discountOnLine(String ref) {
    final line = lineFor(ref);
    return line == null ? null : discountOn(line);
  }

  /// The discount sitting on [line], if any.
  AppliedDiscount? discountOn(TicketLine line) => discounts.firstWhereOrNull(
    (d) => !d.isOrderLevel && lineOf(d)?.id == line.id,
  );

  /// The line a line discount came off, or null for an order discount or a
  /// line that has left the ticket.
  ///
  /// By [AppliedDiscount.lineId] (XORD-065). A discount without one was read
  /// from a payload an older build wrote; it goes on the first line with its
  /// key that is still charged for, else the first with its key — which is
  /// what every older build assumed.
  TicketLine? lineOf(AppliedDiscount d) {
    if (d.isOrderLevel) return null;
    final id = d.lineId;
    if (id != null) return lines.firstWhereOrNull((l) => l.id == id);
    return lines.firstWhereOrNull((l) => !l.isVoided && l.key == d.lineKey) ??
        lines.firstWhereOrNull((l) => l.key == d.lineKey);
  }

  /// The line [ref] names: its [TicketLine.id], or — for a caller that still
  /// speaks in keys (an older waiter handheld, a stored record) — its key,
  /// when that key names exactly one line.
  ///
  /// When several lines share the key, [prefer] picks among them (the lines
  /// an act could apply to): one preferred line is the answer; none means the
  /// first line with the key, so the act's own stage check explains the
  /// refusal; more than one is **ambiguous and answers null** — refusing is
  /// safer than voiding, pricing or discounting a guessed line.
  TicketLine? lineFor(String ref, {bool Function(TicketLine)? prefer}) {
    final byId = lines.firstWhereOrNull((l) => l.id == ref);
    if (byId != null) return byId;
    final byKey = lines.where((l) => l.key == ref).toList();
    if (byKey.length <= 1) return byKey.firstOrNull;
    if (prefer == null) return null;
    final preferred = byKey.where(prefer).toList();
    if (preferred.length == 1) return preferred.single;
    if (preferred.isEmpty) return byKey.first;
    return null;
  }

  Ticket copyWith({
    OrderType? orderType,
    int? tableId,
    String? tableLabel,
    int? guestCount,
    List<TicketLine>? lines,
    List<Tender>? tenders,
    List<AppliedDiscount>? discounts,
    List<TicketLineEvent>? lineEvents,
    TaxConfig? taxConfig,
    int? roundsSent,
    bool clearTable = false,
    PosCustomer? customer,
    /// Taking the customer back off, which `customer: null` cannot say.
    bool clearCustomer = false,
    DateTime? seatedAt,
    DateTime? lastSentAt,
    FreeBill? freeBill,
    List<RoundToCheck>? roundsToCheck,
  }) => Ticket(
    id: id,
    orderType: orderType ?? this.orderType,
    tableId: clearTable ? null : (tableId ?? this.tableId),
    tableLabel: clearTable ? null : (tableLabel ?? this.tableLabel),
    guestCount: clearTable ? null : (guestCount ?? this.guestCount),
    lines: lines ?? this.lines,
    tenders: tenders ?? this.tenders,
    discounts: discounts ?? this.discounts,
    lineEvents: lineEvents ?? this.lineEvents,
    taxConfig: taxConfig ?? this.taxConfig,
    currency: currency,
    exponent: exponent,
    roundsSent: roundsSent ?? this.roundsSent,
    customer: clearCustomer ? null : (customer ?? this.customer),
    seatedAt: clearTable ? null : (seatedAt ?? this.seatedAt),
    lastSentAt: lastSentAt ?? this.lastSentAt,
    freeBill: freeBill ?? this.freeBill,
    roundsToCheck: clearTable ? const [] : (roundsToCheck ?? this.roundsToCheck),
  );
}
