import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'customer_dialog.dart';
import '../../core/config/deployment.dart';
import '../../core/money/money.dart';
import '../../core/text/digits.dart';
import '../../app/labels.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/fold_digits_formatter.dart';
import '../../core/ui/widgets/pos_widgets.dart';
import '../../domain/models/permissions.dart';
import '../../domain/models/tender_method.dart';
import '../../domain/models/ticket.dart';
import '../../domain/repositories/repositories.dart'
    show
        CheckChangedElsewhere,
        SubmitOrderResult,
        TableAlreadyPaid,
        TableHasPendingOrders;
import '../../domain/services/authorization.dart';
import '../../domain/models/discount.dart';
import '../../domain/services/ticket_engine.dart';
import '../admin_mode/supervisor_override.dart';
import '../../domain/models/reason_code.dart';
import '../../domain/models/shift.dart' show PosStaff;
import 'free_bill_dialog.dart';

/// A payment method offered at the till.
///
/// In production these come from `tender_types` via `GET /api/pos/config`
/// (POS-BE-013, still PROPOSED) — as data, so v1 can record a card taken on a
/// standalone bank terminal without pretending to be a processor.
/// The keypad's clear key, by identity rather than by caption.
const _clearKey = 'CLR';

/// The tender types this till offers — now read from the business, not from
/// this file.
///
/// It was a constant here, then a constant in [TenderMethod], and since §40 it
/// is `pos_tender_types`. Money going back has to offer the same methods money
/// came in on, so settlement and refunds read the same provider: two lists of
/// tender types is how a till ends up refunding to a method it cannot take
/// payment on.

/// Take one or many tenders until the balance clears.
/// What a completed settlement hands back to the sale screen.
class SettledSale {
  const SettledSale({required this.ticket, required this.result});

  final Ticket ticket;
  final SubmitOrderResult result;
}

class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key});

  static Future<SettledSale?> show(BuildContext context) =>
      showDialog<SettledSale?>(
        context: context,
        barrierColor: context.pos.scrim,
        builder: (_) => const PaymentScreen(),
      );

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  int _methodId = 1;
  String _entry = '';
  final _reference = TextEditingController();
  bool _busy = false;
  String? _message;

  /// The sale as recorded, once it is (XORD-148). The live ticket is cleared
  /// the moment the order is recorded, and this is what the screen shows for
  /// the last frames before it closes.
  Ticket? _recorded;

  /// Holds the idle lock off while money is part-way through this screen.
  /// Read once: [dispose] must release it without asking a [ref] that is
  /// going away.
  late final IdleLockGuard _idleGuard = ref.read(idleLockGuardProvider);

  @override
  void dispose() {
    _idleGuard.release(this);
    _reference.dispose();
    super.dispose();
  }

  Money? _parsedEntry(Ticket ticket) => _entry.isEmpty
      ? null // empty entry means "the whole remaining due"
      : Money.tryParse(
          _entry,
          currency: ticket.currency,
          exponent: ticket.exponent,
        );

  void _digit(String value) => setState(() {
    _entry += value;
    _message = null;
  });
  void _clear() => setState(() {
    _entry = '';
    _message = null;
  });

  void _quickCash(int major, Ticket ticket) => setState(() {
    _entry = Money(major * 100, currency: ticket.currency).format();
    _message = null;
  });

  /// Cloud tenders carry platform ids and cannot safely be guessed.  Offline
  /// tills retain their bootstrap fallback while the local query starts.
  List<TenderMethod> get _methods {
    final configured = ref.read(tenderTypesProvider).valueOrNull;
    final source = configured ??
        (ref.read(deploymentProvider).mode == DeploymentMode.cloud
            ? const <TenderMethod>[]
            : TenderMethod.seeded);
    // Customer receivables are not modelled yet. Recording this as an ordinary
    // tender closes the sale as paid and loses the debt, so fail closed.
    return source.where((method) => method.kind != TenderKind.account).toList();
  }

  bool get _cloudMethodsLoading =>
      ref.read(deploymentProvider).mode == DeploymentMode.cloud &&
      ref.read(tenderTypesProvider).isLoading;

  TenderMethod? get _method {
    final methods = _methods;
    for (final method in methods) {
      if (method.id == _methodId) return method;
    }
    return methods.firstOrNull;
  }

  /// Whether a press is part-way through [_takeOnce] — reading the payer's
  /// discount limit, or a supervisor at the prompt. Not [_busy], which greys
  /// the screen for a settlement in flight: this only keeps a second Enter
  /// from tendering twice while the first is still asking.
  bool _taking = false;

  Future<void> _take(Ticket ticket) async {
    if (_busy || _taking) return;
    _taking = true;
    try {
      await _takeOnce(ticket);
    } finally {
      _taking = false;
    }
  }

  /// The ceiling of whoever is taking the money, for a discount that grew
  /// since it was agreed (XORD-103). One that cannot be read is no ceiling
  /// at all rather than an unlimited one: a grown discount then goes to a
  /// supervisor, which costs a PIN, where reading it as unlimited would cost
  /// the discount.
  Future<DiscountLimit> _payerDiscountLimit() async {
    try {
      return await ref.read(discountLimitProvider.future);
    } on Object {
      return const DiscountLimit(maxBp: 0);
    }
  }

  /// [ticket] has nothing to pay and no payment on it (XORD-107).
  bool _nothingDue(Ticket ticket) =>
      !ticket.isEmpty &&
      ticket.tenders.isEmpty &&
      !ticket.totals.due.isPositive;

  /// Another device changed what this bill comes to while it was open
  /// (XORD-180). The amount never moves under the payment window: nothing is
  /// taken, and the bill is brought up to date behind it, where the cashier
  /// and the customer can see what changed. Not once a payment is on it that
  /// only waits to be saved — the refusal then says a card may be charged.
  bool _outOfDate(Ticket ticket) {
    if (_busy || _recorded != null || _awaitingSave(ticket)) return false;
    final change = ref.read(openTicketsProvider.notifier).changeTo(ticket);
    return change != null && !change.isSameSale(ticket);
  }

  Future<void> _takeOnce(Ticket ticket) async {
    if (_busy || _outOfDate(ticket)) return;
    final strings = context.strings;
    final controller = ref.read(ticketProvider.notifier);
    final discountLimit = await _payerDiscountLimit();
    if (!mounted || _outOfDate(ticket)) return;

    if (_awaitingSave(ticket)) return _saveAgain(ticket, discountLimit);

    final bool ok;
    if (_nothingDue(ticket)) {
      // No method, no amount and no reference: there is no money to take,
      // only the bill to close — as a free bill (XORD-107). A discount that
      // grew on its way to 0.00 is settled first, as for any payment, so the
      // supervisor below is asked about giving the meal away and nothing else.
      final grown = TicketEngine.discountAwaitingApproval(
        ticket,
        limit: discountLimit,
      );
      if (grown != null) {
        if (await _approveGrowth(grown) && mounted) {
          return _takeOnce(ref.read(ticketProvider));
        }
        return;
      }
      final closed = await _closeAsFreeBill(ticket, discountLimit);
      if (closed == null) return;
      ok = closed;
    } else {
      if (_cloudMethodsLoading) {
        setState(() => _message = strings.paymentMethodsLoading);
        return;
      }
      final method = _method;
      if (method == null) {
        setState(() => _message = strings.paymentMethodsLoading);
        return;
      }
      if (method.kind == TenderKind.account) {
        setState(() => _message = strings.paymentOnAccountUnavailable);
        return;
      }
      final reference = _reference.text.trim();
      if (method.requiresReference && reference.isEmpty) {
        setState(() => _message = strings.paymentReferenceRequired);
        return;
      }
      ok = controller.addTender(
        typeId: method.id,
        label: method.wireLabel,
        // Snapshotted with the money, not resolved at cash-up. See
        // [Tender.countsAsCash].
        countsAsCash: method.countsAsCash,
        amount: _parsedEntry(ticket),
        reference: reference.isEmpty ? null : reference,
        discountLimit: discountLimit,
      );
    }

    if (!ok) {
      // On the screen, not a toast, and in its own words: a cashier told
      // "enter an amount above zero" over a perfectly good 1000 goes looking
      // for a typo instead of for the cash drawer.
      switch (controller.lastRefusal) {
        case NonCashAboveDue(:final due):
          setState(
            () => _message = strings.nonCashAboveDue(
              due.shownIn(strings),
            ),
          );
          return;
        case FreeBillIncomplete(:final problem):
          setState(() => _message = freeBillProblemText(strings, problem));
          return;
        case FreeBillNeedsApproval():
          setState(() => _message = strings.freeBillNotApproved);
          return;
        case final DiscountNeedsApproval grown:
          // The supervisor prompt, then the same press again: the bill is
          // what it was, with the discount now approved at what it comes to.
          if (await _approveGrowth(grown) && mounted) {
            return _takeOnce(ref.read(ticketProvider));
          }
          return;
        default:
          posToast(context, strings.enterAmountAboveZero);
          return;
      }
    }

    setState(() {
      _entry = '';
      _reference.clear();
      _message = null;
    });

    final updated = ref.read(ticketProvider);
    if (!updated.totals.isSettled) return;
    await _record(updated, before: ticket);
  }

  /// Fully paid and still here: the payment is taken, the sale did not save
  /// (XORD-158). Read from the ticket, not remembered by this screen, so it
  /// still says so when the screen is closed and opened again.
  bool _awaitingSave(Ticket ticket) =>
      _recorded == null &&
      ticket.tenders.isNotEmpty &&
      ticket.totals.isSettled;

  /// Money the till cannot take back by itself: a card or wallet charged
  /// outside it.
  static List<Tender> _outside(Ticket ticket) => [
    for (final tender in ticket.tenders)
      if (!tender.countsAsCash) tender,
  ];

  /// Save the sale with the payments already on it; nothing new is taken.
  ///
  /// The bill may have been edited since, so what [TicketEngine.addTender]
  /// asks of a payment is asked again.
  Future<void> _saveAgain(Ticket ticket, DiscountLimit limit) async {
    final grown = TicketEngine.discountAwaitingApproval(ticket, limit: limit);
    if (grown != null) {
      if (await _approveGrowth(grown) && mounted) {
        return _takeOnce(ref.read(ticketProvider));
      }
      return;
    }
    final total = ticket.totals.total;
    final outside = _outside(ticket).fold<int>(0, (s, t) => s + t.amount.minor);
    if (outside > total.minor) {
      final strings = context.strings;
      setState(
        () => _message = strings.nonCashAboveDue(total.shownIn(strings)),
      );
      return;
    }
    setState(() => _message = null);
    // Refused, the cash stays on the bill: it is in the drawer. A card or
    // wallet comes off it, and is said aloud ([_tellMayBeCharged]).
    await _record(
      ticket,
      before: ticket.copyWith(
        tenders: [
          for (final tender in ticket.tenders)
            if (tender.countsAsCash) tender,
        ],
      ),
    );
  }

  /// Something about money the cashier must read before going on.
  Future<void> _tell(String title, String body) => showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      key: const Key('payment-notice'),
      backgroundColor: context.pos.surface,
      shape: RoundedRectangleBorder(
        side: context.pos.emphasis,
        borderRadius: PosBorders.radius,
      ),
      title: Text(
        title,
        style: PosText.ui(
          size: 17,
          weight: FontWeight.w800,
          color: context.pos.ink,
        ),
      ),
      content: SizedBox(
        width: 420,
        child: Text(
          body,
          style: PosText.ui(size: 14, color: context.pos.inkWarm, height: 1.5),
        ),
      ),
      actions: [
        PosButton(
          key: const Key('payment-notice-ok'),
          label: context.strings.done,
          background: context.pos.ink,
          foreground: context.pos.onInk,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );

  /// The bill cannot keep the payment (its table changed), so a card or
  /// wallet that may be charged is said aloud before it leaves the screen.
  Future<void> _tellMayBeCharged(Ticket updated) async {
    final outside = _outside(updated);
    if (outside.isEmpty || !mounted) return;
    final strings = context.strings;
    await _tell(
      strings.paymentMayBeChargedTitle,
      strings.paymentMayBeChargedBody(tendersInWords(strings, outside)),
    );
  }

  /// Record [updated], a settled ticket. [before] is the bill without the
  /// payment, put back when the payment cannot stay on it.
  Future<void> _record(Ticket updated, {required Ticket before}) async {
    final strings = context.strings;
    final controller = ref.read(ticketProvider.notifier);

    // Settled — record it, free the table, and hand the outcome back to the
    // sale screen, which owns what happens next (the receipt, and for a
    // seated ticket the walk back to the floor).
    setState(() => _busy = true);
    SubmitOrderResult result;
    try {
      result = await ref
          .read(ordersRepositoryProvider)
          // Read here rather than baked into the repository: the sale belongs to
          // whoever took the money, and on a seated table that is routinely not
          // the person who opened the ticket.
          .submit(
            updated,
            servedBy: ref.read(signedInStaffProvider),
            // The check this till is paying from, so a copy another till has
            // changed since is refused rather than charged short (XORD-045).
            parkedVersion: ref
                .read(openTicketsProvider.notifier)
                .versionToPay(updated),
          );
    } on CheckChangedElsewhere catch (changed) {
      // Nothing was recorded. Put the ticket back as it was before the tender
      // and catch the floor up, so the cashier reopens the table's current
      // check and charges that.
      controller.applyEdit(before);
      if (changed.itemsSaved) {
        ref.read(openTicketsProvider.notifier).paymentUnsure(updated);
      }
      unawaited(ref.read(openTicketsProvider.notifier).refresh());
      if (mounted) {
        setState(() {
          _busy = false;
          _message = strings.paymentCheckChanged(before.tableLabel);
        });
      }
      await _tellMayBeCharged(updated);
      return;
    } on TableAlreadyPaid catch (already) {
      // The platform was paid on an earlier try and the bill was edited
      // since: which of the two is right is for a person (XORD-157).
      controller.applyEdit(before);
      unawaited(ref.read(openTicketsProvider.notifier).refresh());
      final body = strings.tableAlreadyPaidChanged(
        tendersInWords(strings, already.paid),
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _message = body;
        });
        await _tell(strings.tableAlreadyPaidTitle, body);
      }
      return;
    } on TableHasPendingOrders catch (refused) {
      // Nothing was recorded and the table stays open; the cashier is told
      // what to do about it rather than to retry a payment the platform will
      // refuse again until the waiting order is accepted or rejected. The
      // items went on the table ahead of the payment and stay there.
      controller.applyEdit(before);
      ref.read(openTicketsProvider.notifier).paymentUnsure(updated);
      unawaited(ref.read(openTicketsProvider.notifier).refresh());
      if (mounted) {
        setState(() {
          _busy = false;
          _message = strings.paymentTablePendingOrders(refused.count);
        });
      }
      await _tellMayBeCharged(updated);
      return;
    } on Object {
      // Not saved, or not known to be. Cash is in the cashier's hand, so the
      // ticket goes back to before the tender and they simply try again. A
      // card or wallet was charged outside this till, which cannot tell
      // whether it went through: it stays on the bill with its approval
      // number, and only [PosCapability.paymentRemove] takes it off
      // (XORD-158).
      final kept = _outside(updated).isNotEmpty;
      if (!kept) controller.applyEdit(before);
      // The items may be on the table by now although the payment is not.
      ref.read(openTicketsProvider.notifier).paymentUnsure(updated);
      unawaited(ref.read(openTicketsProvider.notifier).refresh());
      if (mounted) {
        setState(() {
          _busy = false;
          _message = kept ? null : strings.paymentCouldNotBeRecorded;
        });
      }
      return;
    }

    // XORD-148: recorded, so the live ticket gives up this sale's id now,
    // whatever happens to this screen or the receipt after it. Before the
    // mounted check on purpose: a screen closed by the lock must not leave a
    // paid ticket live under an id the platform already holds.
    final settledAs = result.settledAs;
    final sale = settledAs == null
        ? updated
        : updated.copyWith(tenders: settledAs);
    _recorded = sale;
    controller.resetIfStill(updated.id);
    if (!mounted) return;

    // Re-read the backlog rather than adding one to a running total. The count
    // is whatever the outbox says it is — a submit that replayed onto an
    // existing order enqueued nothing, and incrementing here would have
    // reported a sale as unsent twice.
    ref.invalidate(pendingSyncCountProvider);

    // The table's money is in the drawer — its seat is free again.
    await ref.read(openTicketsProvider.notifier).settle(sale);

    if (!mounted) return;
    if (settledAs != null) {
      await _tell(
        strings.tableAlreadyPaidTitle,
        strings.tableAlreadyPaidBody(tendersInWords(strings, settledAs)),
      );
      if (!mounted) return;
    }
    Navigator.of(context).pop(SettledSale(ticket: sale, result: result));
  }

  /// The physical keyboard, which the screen ignored: the amount could only be
  /// built from the on-screen keypad, so a cashier with hands on the keys had to
  /// reach for the mouse (`docs/pos/12-design-brief.md`: keyboard-first, Enter
  /// confirms).
  ///
  /// 0-9 and the numpad add a digit, `.` and the numpad's decimal key add one
  /// point, Backspace takes the last character off, Delete clears (the keypad's
  /// CLR) and Enter collects exactly as the green button does — `_take` refuses
  /// while a settlement is in flight, so a second Enter is harmless.
  ///
  /// **Not while a text field has the keys.** The reference box takes printable
  /// keys through the text-input channel AND lets the key event bubble up to
  /// here, so without this check every digit of an authorisation code would also
  /// land in the amount.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (_busy) return KeyEventResult.ignored;
    final typing =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
    if (typing) return KeyEventResult.ignored;

    // Cmd/Ctrl/Alt chords are somebody's shortcut, not an amount.
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    // **The character, then the key.** With an Arabic layout on, the digit row
    // reports the Arabic digit's own logical key rather than `digit5`, so a map
    // of keys alone ignored exactly the cashier who types in Arabic. What the
    // key typed is folded to ASCII (as the reference box does) and the key map
    // stays as the fall-back for an event that carries no character.
    final typed = event.character == null ? null : foldDigits(event.character!);
    final digit = amountDigitFor(event.character, key);
    if (digit != null) {
      _digit(digit);
      return KeyEventResult.handled;
    }
    if (typed == '.' ||
        key == LogicalKeyboardKey.period ||
        key == LogicalKeyboardKey.numpadDecimal) {
      if (!_entry.contains('.')) _digit(_entry.isEmpty ? '0.' : '.');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      if (_entry.isNotEmpty) {
        setState(() {
          _entry = _entry.substring(0, _entry.length - 1);
          _message = null;
        });
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete) {
      _clear();
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      _take(ref.read(ticketProvider));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild the dialog when configured tenders arrive; event handlers use
    // `read` so they never subscribe outside the build phase.
    ref.watch(tenderTypesProvider);
    final live = ref.watch(ticketProvider);
    ref.watch(openTicketsProvider);
    final ticket = _recorded ?? live;
    final totals = ticket.totals;
    final strings = context.strings;

    // **No idle lock while money is in flight**: a settlement waiting on the
    // database, or a ticket part-paid with the balance still to take. Locking
    // closes every dialog, and closing this one mid-settlement leaves an order
    // committed with nobody to print it, free its table or clear the screen.
    // Merely open, with nothing taken, it is only a view of the bill — the
    // lock closes it as Back would, and the ticket is untouched. The cost is
    // that a cashier who walks off half-way through a split payment leaves the
    // till unlocked until they come back. Chosen over locking a part-paid bill
    // because the tenders already taken would then sit on a ticket behind a
    // lock screen, for whoever signs in next to find; whether that trade is
    // right is open (ADR-006), and this is the one line to change if not.
    if (_busy || ticket.tenders.isNotEmpty) {
      _idleGuard.hold(this);
    } else {
      _idleGuard.release(this);
    }

    final dialog = Dialog(
      backgroundColor: context.pos.surface,
      insetPadding: const EdgeInsets.all(PosSpace.s24),
      shape: RoundedRectangleBorder(
        side: context.pos.emphasis,
        borderRadius: PosBorders.radius,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900, maxHeight: 660),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(strings, ticket),
            Expanded(
              // The keypad column is 400 wide where there is room (every
              // desktop and tablet used landscape or wide) and shares the
              // dialog half and half where there is not — a tablet held upright
              // at 600 leaves the amounts 152 px otherwise
              // (tablet-cloud-onboarding, AC-10).
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _left(strings, ticket, totals)),
                    SizedBox(
                      width: box.maxWidth >= 700 ? 400 : box.maxWidth * 0.5,
                      child: _right(strings, ticket, totals),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Focus(autofocus: true, onKeyEvent: _onKey, child: dialog);
  }

  Widget _header(AppStrings strings, Ticket ticket) => Container(
    height: PosSize.secondaryAction,
    color: context.pos.ink,
    padding: const EdgeInsets.symmetric(horizontal: PosSpace.md),
    child: Row(
      children: [
        PosButton(
          label: strings.backToTicket,
          height: 36,
          background: context.pos.shellCard,
          foreground: context.pos.shellText,
          fontSize: 12.5,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: PosSpace.md),
        Text(
          strings.payment,
          style: PosText.ui(
            size: 15,
            weight: FontWeight.w800,
            color: context.pos.onInk,
          ),
        ),
        const Spacer(),
        // Who the food is for (POS-BE-014). On the payment header rather than
        // on the sale screen because this is where a phone number is given:
        // the cashier asks for it while they are taking the money, not while
        // they are ringing the food up.
        PosButton(
          label: ticket.customer?.name ?? strings.walkInCustomer,
          height: 36,
          background: context.pos.shellCard,
          foreground: context.pos.shellText,
          fontSize: 12.5,
          onPressed: _chooseCustomer,
        ),
        const SizedBox(width: PosSpace.md),
        Text(
          [
            ticket.orderType.label(strings),
            if (ticket.tableLabel != null) ticket.tableLabel!,
            strings.lineCount(ticket.lines.length),
          ].join(' · '),
          style: PosText.mono(size: 11.5, color: context.pos.shellMuted),
        ),
      ],
    ),
  );

  /// Attach, replace or remove the customer on this ticket.
  ///
  /// Nothing here touches the money: a customer is who, not what, and the
  /// totals are the same either way. So this never refuses and never has to
  /// be undone if the cashier picked the wrong person — they open it again.
  Future<void> _chooseCustomer() => chooseCustomerForTicket(context, ref);

  Widget _left(AppStrings strings, Ticket ticket, TicketTotals totals) =>
      Container(
        color: context.pos.page,
        padding: const EdgeInsets.all(PosSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dueCard(strings, ticket, totals),
            const SizedBox(height: PosSpace.s14),
            Expanded(child: _tendersCard(strings, ticket)),
          ],
        ),
      );

  Widget _dueCard(AppStrings strings, Ticket ticket, TicketTotals totals) =>
      PosSurface(
        border: Border.fromBorderSide(context.pos.emphasis),
        padding: const EdgeInsets.all(PosSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                MicroLabel(
                  ticket.tenders.isEmpty
                      ? strings.amountDue
                      : strings.remainingDue,
                ),
                const Spacer(),
                Text(
                  strings.totalIs(totals.total.shownIn(strings)),
                  style: PosText.mono(size: 12, color: context.pos.muted),
                ),
              ],
            ),
            const SizedBox(height: PosSpace.sm),
            Text(totals.due.shownIn(strings), style: PosText.bigNumeric(color: context.pos.ink)),
            if (_afterEntry(ticket, totals) case final after?) ...[
              const SizedBox(height: PosSpace.sm),
              _afterEntryLine(strings, after),
            ],
            const SizedBox(height: PosSpace.md),
            _progress(totals),
            const SizedBox(height: PosSpace.sm),
            Text(
              strings.paidOfTotal(
                totals.paid.shownIn(strings),
                totals.total.shownIn(strings),
                ticket.tenders.length,
              ),
              style: PosText.ui(size: 12, color: context.pos.muted),
            ),
          ],
        ),
      );

  /// What the typed amount leaves: positive is still owed, negative is
  /// change to hand back. Null while nothing (or nothing readable) is typed and
  /// when it is exactly the due, where there is nothing to say.
  ///
  /// Display only — the engine still takes the tender and works out `change`
  /// itself, and the receipt prints the same figure. This is the cashier seeing
  /// it BEFORE pressing Collect rather than on the receipt after the sale.
  ///
  /// No change for a method that is not cash: the engine refuses that tender
  /// (XORD-102), and previewing "CHANGE DUE" for a card over-entry told the
  /// cashier to hand back money from the drawer the moment before refusing.
  /// Asked of [TenderMethod.countsAsCash], as the engine asks it.
  Money? _afterEntry(Ticket ticket, TicketTotals totals) {
    final entered = _parsedEntry(ticket);
    if (entered == null || !entered.isPositive) return null;
    final after = totals.due - entered;
    if (after.isNegative && !(_method?.countsAsCash ?? false)) return null;
    return after.isZero ? null : after;
  }

  Widget _afterEntryLine(AppStrings strings, Money after) {
    final change = after.isNegative;
    return Row(
      key: const Key('payment-after-entry'),
      children: [
        MicroLabel(change ? strings.changeDue : strings.remainingDue),
        const Spacer(),
        Text(
          (change ? -after : after).shownIn(strings),
          key: const Key('payment-after-entry-amount'),
          style: PosText.mono(
            size: 20,
            weight: FontWeight.w700,
            color: change ? context.pos.ok : context.pos.ink,
          ),
        ),
      ],
    );
  }

  Widget _progress(TicketTotals totals) {
    final ratio = totals.total.isZero
        ? 0.0
        : (totals.paid.minor / totals.total.minor).clamp(0.0, 1.0);

    return SizedBox(
      height: 8,
      child: Row(
        children: [
          Expanded(
            flex: (ratio * 1000).round(),
            child: ColoredBox(color: context.pos.ok),
          ),
          Expanded(
            flex: 1000 - (ratio * 1000).round(),
            child: ColoredBox(color: context.pos.line),
          ),
        ],
      ),
    );
  }

  Widget _tendersCard(AppStrings strings, Ticket ticket) => PosSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(PosSpace.md),
          child: MicroLabel(strings.tendersHeading),
        ),
        if (ticket.tenders.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PosSpace.lg),
            child: Text(
              strings.noTenderYet,
              style: PosText.ui(
                size: 12.5,
                color: context.pos.muted,
                height: 1.5,
              ),
            ),
          )
        else ...[
          if (!_busy && _awaitingSave(ticket)) _notSavedNotice(strings),
          Expanded(
            child: ListView.builder(
              itemCount: ticket.tenders.length,
              itemBuilder: (context, index) =>
                  _tenderRow(strings, ticket, index),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _notSavedNotice(AppStrings strings) => Container(
    key: const Key('payment-not-saved'),
    margin: const EdgeInsets.fromLTRB(
      PosSpace.md,
      0,
      PosSpace.md,
      PosSpace.md,
    ),
    padding: const EdgeInsets.all(PosSpace.md),
    decoration: BoxDecoration(
      border: Border.all(color: context.pos.danger, width: 2),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.paymentNotSavedTitle,
          style: PosText.ui(
            size: 14,
            weight: FontWeight.w800,
            color: context.pos.danger,
          ),
        ),
        const SizedBox(height: PosSpace.sm),
        Text(
          strings.paymentNotSavedBody,
          style: PosText.ui(size: 12.5, color: context.pos.inkWarm, height: 1.4),
        ),
      ],
    ),
  );

  /// A bill of 0.00, closed as a free bill (XORD-107): the reason and who
  /// received it from the cashier, then a supervisor's PIN — always, whoever
  /// is signed in — then the engine. Null when the cashier backed out or
  /// nothing could be asked (no reasons set up); otherwise what the engine
  /// said, with its refusal left on the controller as for any tender.
  ///
  /// In that order on purpose: the PIN is the last thing asked, so an
  /// approval is never put on the ledger for a close the cashier then
  /// abandoned at the phone number.
  Future<bool?> _closeAsFreeBill(
    Ticket ticket,
    DiscountLimit discountLimit,
  ) async {
    final strings = context.strings;
    List<ReasonCode> reasons;
    try {
      reasons = await ref.read(
        reasonCodesProvider(ReasonScope.freeBill).future,
      );
    } on Object {
      reasons = const [];
    }
    if (!mounted) return null;
    if (reasons.isEmpty) {
      setState(() => _message = strings.freeBillNoReasons);
      return null;
    }
    List<PosStaff> staff;
    try {
      staff = [
        for (final person in await ref.read(staffDirectoryProvider.future))
          if (person.isActive) person,
      ];
    } on Object {
      // A staff meal then says there is nobody to pick; every other reason
      // still closes. Not a reason to refuse the bill.
      staff = const [];
    }
    if (!mounted) return null;

    final value = TicketEngine.freeBillValue(ticket);
    final request = await FreeBillDialog.show(
      context,
      value: value,
      reasons: reasons,
      staff: staff,
      customer: ticket.customer,
    );
    if (request == null || !mounted) return null;

    final outcome = await SupervisorOverrideDialog.show(
      context,
      capability: PosCapability.discountApply,
      action: strings.freeBillApproveAct(value.shownIn(strings)),
      requestedBy: ref.read(signedInStaffProvider)?.name,
      subjectLabel: strings.freeBillRecipientHeading,
      subject: [
        request.reason!.displayName(strings.languageCode),
        if (request.recipient case final recipient?) recipient.displayName,
      ].join(' · '),
      approveLabel: strings.freeBillApproveAction,
    );
    if (outcome == null || !mounted) return null;

    final approved = Authorization.approve(
      approver: outcome.approver,
      capability: PosCapability.discountApply,
      subject: ticket.id,
    );
    if (approved is! Allowed || approved.approval == null) {
      setState(() => _message = strings.freeBillNotApproved);
      return null;
    }
    // On the ledger before the close, as every lent permission is: a free bill
    // whose approval was not recorded is the one outcome this exists to
    // prevent. Its own `for`, so a year of overrides can tell a meal given
    // away from a discount above a limit.
    await recordApproval(
      ref,
      approver: outcome.approver,
      capability: PosCapability.discountApply,
      auditAction: 'order.free_bill',
      entityId: ticket.id,
      reason: ReasonSelection(
        reason: request.reason,
        note: (request.note?.trim().isEmpty ?? true) ? null : request.note!.trim(),
      ),
    );
    if (!mounted) return null;

    return ref
        .read(ticketProvider.notifier)
        .closeWithNothingDue(
          freeBill: request,
          approval: approved.approval,
          discountLimit: discountLimit,
        );
  }

  /// A discount that grew past what was agreed, put to a supervisor before
  /// any money is taken (XORD-103 follow-up). The discount sheet's own
  /// approval, in the same order: the prompt, the row on the ledger, then the
  /// yes held to the **approver's** ceiling. True when it was approved.
  Future<bool> _approveGrowth(DiscountNeedsApproval grown) async {
    final strings = context.strings;
    final discount = grown.discount;
    final agreed = discount.agreedAmount ?? discount.amount;
    final outcome = await SupervisorOverrideDialog.show(
      context,
      capability: PosCapability.discountApply,
      action: strings.discountGrewAct(
        discount.nameSnapshot,
        discount.amount.shownIn(strings),
      ),
      requestedBy: ref.read(signedInStaffProvider)?.name,
      limitNote: strings.discountGrewNote(
        agreed.shownIn(strings),
        discount.amount.shownIn(strings),
      ),
      approveLabel: strings.discountApplyAction,
    );
    if (outcome == null || !mounted) return false;

    final ticket = ref.read(ticketProvider);
    // The same audit action as a discount first put on above the limit: it
    // is the same act, a supervisor lending `discount.apply` for an amount.
    await recordApproval(
      ref,
      approver: outcome.approver,
      capability: PosCapability.discountApply,
      auditAction: 'discount.above_limit',
      entityId: ticket.id,
      reason: outcome.reason,
    );
    final approverLimit = await ref
        .read(discountsRepositoryProvider)
        .limitFor(outcome.approver);
    if (!mounted) return false;

    final result = TicketEngine.approveDiscount(
      ticket,
      discount,
      approvedByName: outcome.approver.name,
      approvedByStaffId: outcome.approver.id,
      limit: approverLimit,
    );
    if (!result.isOk) {
      setState(() => _message = strings.discountGrewAboveApprover);
      return false;
    }
    ref.read(ticketProvider.notifier).applyEdit(result.ticket!);
    return true;
  }

  /// Take a payment back off, on the person's own permission or a
  /// supervisor's. It used to be a tap with no question behind it.
  Future<void> _removeTender(Ticket ticket, int index) async {
    final strings = context.strings;
    final tender = ticket.tenders[index];

    final decision = await requestPermission(
      context,
      ref,
      PosCapability.paymentRemove,
      action: strings.removePaymentTitle(
        '${tenderName(tender.typeId, tender.label, strings)} · '
        '${tender.amount.shownIn(strings)}',
      ),
      auditAction: 'payment.removed',
      entityId: ticket.id,
      approveLabel: strings.removePaymentAction,
    );
    if (!mounted || decision is! Allowed) return;

    final refused = ref
        .read(ticketProvider.notifier)
        .removeTenderAt(
          index,
          by: ref.read(signedInStaffProvider),
          approval: decision.approval,
        );
    if (refused != null && mounted) {
      posToast(context, strings.removePaymentRefused);
    }
  }

  Widget _tenderRow(AppStrings strings, Ticket ticket, int index) {
    final tender = ticket.tenders[index];

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PosSpace.lg,
        vertical: PosSpace.md,
      ),
      decoration: BoxDecoration(border: Border(top: context.pos.hairline)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                tenderName(tender.typeId, tender.label, strings),
                if (tender.reference case final reference?)
                  strings.paymentReferenceShown(reference),
              ].join(' · '),
              style: PosText.ui(color: context.pos.inkWarm, size: 13, weight: FontWeight.w600),
            ),
          ),
          Text(tender.amount.shownIn(strings), style: PosText.mono(color: context.pos.inkWarm, size: 15)),
          const SizedBox(width: PosSpace.md),
          InkWell(
            onTap: () => _removeTender(ticket, index),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.fromBorderSide(context.pos.hairline),
              ),
              child: Text(
                '×',
                style: PosText.ui(size: 16, color: context.pos.danger),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _right(AppStrings strings, Ticket ticket, TicketTotals totals) =>
      Container(
        decoration: BoxDecoration(
          color: context.pos.surface,
          // Directional, so the rule stays between the two panels rather than
          // running down the outside edge of the window in Arabic.
          border: BorderDirectional(start: context.pos.emphasis),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _methodGrid(strings),
            _amountBlock(strings, ticket, totals),
            if ((_method?.requiresReference ?? false))
              _referenceField(strings),
            if (_outOfDate(ticket) || _message != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  PosSpace.md,
                  PosSpace.sm,
                  PosSpace.md,
                  0,
                ),
                child: Text(
                  _outOfDate(ticket)
                      ? strings.paymentBillOutOfDate(ticket.tableLabel)
                      : _message!,
                  key: const Key('payment-message'),
                  style: PosText.ui(size: 12, color: context.pos.danger),
                ),
              ),
            Expanded(child: _keypad(strings)),
            PosButton(
              key: const Key('payment-take'),
              label: _nothingDue(ticket)
                  ? strings.closeWithNothingDue
                  : _awaitingSave(ticket)
                  ? strings.savePaymentAgain
                  : strings.takePayment,
              height: 72,
              alignLeft: true,
              background: !_canTake(ticket)
                  ? context.pos.ctaDisabled
                  : context.pos.ok,
              foreground: context.pos.onOk,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              padding: const EdgeInsets.symmetric(horizontal: PosSpace.lg),
              trailing: Text(
                (_awaitingSave(ticket)
                        ? totals.total
                        : _parsedEntry(ticket) ?? totals.due)
                    .shownIn(strings),
                style: PosText.mono(
                  size: 16,
                  weight: FontWeight.w600,
                  color: context.pos.onOk,
                ),
              ),
              onPressed: !_canTake(ticket) ? null : () => _take(ticket),
            ),
          ],
        ),
      );

  /// A bill that comes to nothing closes without a method, so the methods
  /// still loading do not hold it up.
  bool _canTake(Ticket ticket) =>
      !_busy &&
      (_nothingDue(ticket) ||
          _awaitingSave(ticket) ||
          (!_cloudMethodsLoading && _method != null));

  Widget _methodGrid(AppStrings strings) => Container(
    color: context.pos.lineStrong,
    child: GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 1,
      crossAxisSpacing: 1,
      childAspectRatio: 200 / 64,
      children: [
        for (final method in _methods)
          Material(
            color: method.id == _method?.id
                ? context.pos.ink
                : context.pos.surface,
            child: InkWell(
              onTap: _busy
                  ? null
                  : () => setState(() {
                      _methodId = method.id;
                      _message = null;
                    }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: PosSpace.s14),
                child: Align(
                  // Directional: this label sits at the START of its tile, which
                  // is the right-hand edge in Arabic. `centerLeft` pinned it to
                  // the far side, so every method read as though it belonged to
                  // the tile beside it.
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    method.label(strings),
                    style: PosText.ui(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: method.id == _method?.id
                          ? context.pos.onInk
                          : context.pos.inkWarm,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _amountBlock(AppStrings strings, Ticket ticket, TicketTotals totals) =>
      Container(
        padding: const EdgeInsets.all(PosSpace.md),
        decoration: BoxDecoration(
          border: Border(top: context.pos.emphasis, bottom: context.pos.hairline),
        ),
        child: Column(
          children: [
            Row(
              children: [
                MicroLabel(strings.amount),
                const Spacer(),
                Text(
                  _entry.isEmpty ? totals.due.shownIn(strings) : strings.amountShown(_entry, totals.total.currency),
                  style: PosText.mono(
                    size: 22,
                    color: _entry.isEmpty ? context.pos.muted : context.pos.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: PosSpace.md),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: PosSpace.sm,
              crossAxisSpacing: PosSpace.sm,
              childAspectRatio: 120 / PosSize.minTouchTarget,
              children: [
                for (final amount in [50, 100, 200, 500, 1000])
                  PosButton(
                    label: '$amount',
                    background: context.pos.page,
                    border: Border.fromBorderSide(context.pos.resting),
                    onPressed: () => _quickCash(amount, ticket),
                  ),
                PosButton(
                  label: strings.exact,
                  background: context.pos.page,
                  border: Border.fromBorderSide(context.pos.resting),
                  onPressed: () => setState(() => _entry = totals.due.format()),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _referenceField(AppStrings strings) => Padding(
    padding: const EdgeInsets.fromLTRB(
      PosSpace.md,
      PosSpace.sm,
      PosSpace.md,
      0,
    ),
    child: TextField(
      controller: _reference,
      enabled: !_busy,
      maxLength: 80,
      // An approval code or a receipt number, searched for later by typing it
      // in again: ASCII whatever the keyboard produced (XORD-004).
      inputFormatters: const [FoldDigitsFormatter()],
      onChanged: (_) => setState(() => _message = null),
      onSubmitted: (_) => _take(ref.read(ticketProvider)),
      decoration: InputDecoration(
        labelText: strings.paymentReferenceLabel,
        counterText: '',
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: context.pos.resting,
        ),
      ),
    ),
  );

  /// The keypad fills the remaining height as a flex grid rather than a
  /// GridView. A GridView scrolls, and a scrolled keypad silently hides a key —
  /// which is how a cashier ends up unable to find CLR mid-transaction.
  Widget _keypad(AppStrings strings) {
    // 'CLR' is the key's IDENTITY, not its caption — [_key] translates it on
    // the way to the screen. The digits are captions and identities at once,
    // and stay Western in both languages: this pad feeds an amount that is
    // read back off a receipt and counted into a drawer.
    const rows = [
      ['7', '8', '9'],
      ['4', '5', '6'],
      ['1', '2', '3'],
      ['0', '00', _clearKey],
    ];

    return Container(
      color: context.pos.line,
      padding: const EdgeInsets.only(top: 1),
      child: Column(
        children: [
          for (final row in rows)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 1),
                child: Row(
                  // Left to right in both languages, as the PIN pad is
                  // (XORD-117): 7-8-9, where a cashier's fingers expect it.
                  textDirection: TextDirection.ltr,
                  children: [
                    for (final key in row) ...[
                      Expanded(child: _key(strings, key)),
                      if (key != row.last) const SizedBox(width: 1),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _key(AppStrings strings, String key) {
    final isClear = key == _clearKey;

    return Material(
      color: isClear ? context.pos.page : context.pos.surface,
      child: InkWell(
        onTap: () => isClear ? _clear() : _digit(key),
        child: Center(
          child: Text(
            isClear ? strings.clear : key,
            style: isClear
                ? PosText.ui(size: 13, color: context.pos.chipText)
                : PosText.mono(color: context.pos.inkWarm, size: 20, weight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

/// The ASCII digit a key press means for the amount, or null: the typed
/// [character] first (folded, so `٥` is `5`), the [key] when it carries none.
@visibleForTesting
String? amountDigitFor(String? character, LogicalKeyboardKey key) {
  if (character != null) {
    final typed = foldDigits(character);
    if (typed.length == 1 &&
        typed.codeUnitAt(0) >= 0x30 &&
        typed.codeUnitAt(0) <= 0x39) {
      return typed;
    }
  }
  return _digitForKey(key);
}

String? _digitForKey(LogicalKeyboardKey key) {
  const digits = {
    '0': [LogicalKeyboardKey.digit0, LogicalKeyboardKey.numpad0],
    '1': [LogicalKeyboardKey.digit1, LogicalKeyboardKey.numpad1],
    '2': [LogicalKeyboardKey.digit2, LogicalKeyboardKey.numpad2],
    '3': [LogicalKeyboardKey.digit3, LogicalKeyboardKey.numpad3],
    '4': [LogicalKeyboardKey.digit4, LogicalKeyboardKey.numpad4],
    '5': [LogicalKeyboardKey.digit5, LogicalKeyboardKey.numpad5],
    '6': [LogicalKeyboardKey.digit6, LogicalKeyboardKey.numpad6],
    '7': [LogicalKeyboardKey.digit7, LogicalKeyboardKey.numpad7],
    '8': [LogicalKeyboardKey.digit8, LogicalKeyboardKey.numpad8],
    '9': [LogicalKeyboardKey.digit9, LogicalKeyboardKey.numpad9],
  };
  for (final entry in digits.entries) {
    if (entry.value.contains(key)) return entry.key;
  }
  return null;
}
