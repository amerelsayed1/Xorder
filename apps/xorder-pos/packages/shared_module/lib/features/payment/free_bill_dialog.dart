import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/money/money.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/fold_digits_formatter.dart';
import '../../core/ui/widgets/pos_widgets.dart';
import '../../core/ui/widgets/reason_picker.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/free_bill.dart';
import '../../domain/models/reason_code.dart';
import '../../domain/models/shift.dart';
import '../../domain/services/ticket_engine.dart';

/// Why, and who received it — the half of a free bill the cashier answers
/// before a supervisor is called over (XORD-107).
///
/// **The PIN comes after this, never before.** A supervisor who approves and
/// then watches the cashier fail to find a phone number has approved a close
/// that did not happen, and the ledger would say otherwise. So this returns a
/// complete [FreeBillRequest] — checked by [TicketEngine.freeBillProblem], the
/// rule the engine closes on — and only then does the payment screen ask.
///
/// The recipient follows the reason: a staff meal (code `staff_meal`, see
/// [staffMealReasonCode]) names a member of staff from the till's own list;
/// any other reason names a customer, by name and phone, both required.
class FreeBillDialog extends StatefulWidget {
  const FreeBillDialog({
    super.key,
    required this.value,
    required this.reasons,
    required this.staff,
    this.customer,
  });

  /// What is being given away, shown so nobody approves a number they did
  /// not see.
  final Money value;
  final List<ReasonCode> reasons;
  final List<PosStaff> staff;

  /// The customer already on the ticket, if anybody — offered as the
  /// recipient so a regular's comp is not typed twice.
  final PosCustomer? customer;

  /// Null when the cashier backed out.
  static Future<FreeBillRequest?> show(
    BuildContext context, {
    required Money value,
    required List<ReasonCode> reasons,
    required List<PosStaff> staff,
    PosCustomer? customer,
  }) => showDialog<FreeBillRequest>(
    context: context,
    barrierColor: context.pos.scrimHeavy,
    barrierDismissible: false,
    builder: (_) => FreeBillDialog(
      value: value,
      reasons: reasons,
      staff: staff,
      customer: customer,
    ),
  );

  @override
  State<FreeBillDialog> createState() => _FreeBillDialogState();
}

class _FreeBillDialogState extends State<FreeBillDialog> {
  ReasonCode? _reason;
  String _note = '';
  PosStaff? _staff;
  late final _name = TextEditingController(text: widget.customer?.name ?? '');
  late final _phone = TextEditingController(
    text: widget.customer?.phone ?? '',
  );
  String? _error;

  bool get _staffMeal => _reason?.code == staffMealReasonCode;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  FreeBillRequest get _request => FreeBillRequest(
    reason: _reason,
    note: _note,
    recipient: _staffMeal
        ? switch (_staff) {
            final PosStaff s => StaffRecipient(staffId: s.id, name: s.name),
            null => null,
          }
        : CustomerRecipient(name: _name.text, phone: _phone.text),
  );

  /// Set once the dialog has answered. Enter reaches [_continue] both from a
  /// text field's submit and from the dialog's own binding; a second answer
  /// would pop the payment screen underneath.
  bool _answered = false;

  void _continue() {
    if (_answered) return;
    final request = _request;
    final problem = TicketEngine.freeBillProblem(request);
    if (problem != null) {
      setState(() => _error = freeBillProblemText(context.strings, problem));
      return;
    }
    _answered = true;
    Navigator.of(context).pop(request);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final palette = context.pos;

    return Dialog(
      backgroundColor: palette.surface,
      shape: RoundedRectangleBorder(
        side: palette.emphasis,
        borderRadius: PosBorders.radius,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
            const SingleActivator(LogicalKeyboardKey.enter): _continue,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): _continue,
          },
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PosSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.freeBillTitle,
                  style: PosText.ui(
                    size: 18,
                    weight: FontWeight.w800,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: PosSpace.sm),
                Text(
                  s.freeBillIntro(widget.value.format(withCurrency: true)),
                  style: PosText.ui(
                    size: 13,
                    color: palette.body,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: PosSpace.md),
                MicroLabel(s.freeBillReasonHeading),
                const SizedBox(height: PosSpace.sm),
                ReasonPicker(
                  reasons: widget.reasons,
                  requirement: SystemReasons.defaultRequirement(
                    ReasonScope.freeBill,
                  ),
                  selected: _reason,
                  note: _note,
                  compact: true,
                  onChanged: (reason, note) => setState(() {
                    _reason = reason;
                    _note = note;
                    _error = null;
                  }),
                ),
                const SizedBox(height: PosSpace.md),
                MicroLabel(s.freeBillRecipientHeading),
                const SizedBox(height: PosSpace.sm),
                if (_staffMeal) ..._staffRows(s) else ..._customerFields(s),
                if (_error case final error?) ...[
                  const SizedBox(height: PosSpace.sm),
                  Text(
                    error,
                    key: const Key('free-bill-error'),
                    style: PosText.ui(size: 12.5, color: palette.danger),
                  ),
                ],
                const SizedBox(height: PosSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: PosButton(
                        label: s.cancel,
                        border: Border.fromBorderSide(palette.resting),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    const SizedBox(width: PosSpace.sm),
                    Expanded(
                      flex: 2,
                      child: PosButton(
                        key: const Key('free-bill-continue'),
                        label: s.freeBillContinue,
                        background: palette.ok,
                        foreground: palette.onOk,
                        fontWeight: FontWeight.w800,
                        trailing: const KeyChip('↵'),
                        onPressed: _continue,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The till's staff, one row each. Selection is a border, as everywhere.
  List<Widget> _staffRows(AppStrings s) {
    final palette = context.pos;
    if (widget.staff.isEmpty) {
      return [
        Text(
          s.freeBillNoStaff,
          style: PosText.ui(size: 12.5, color: palette.warn, height: 1.5),
        ),
      ];
    }
    return [
      Text(
        s.freeBillPickStaff,
        style: PosText.ui(size: 12.5, color: palette.muted),
      ),
      const SizedBox(height: PosSpace.sm),
      for (final person in widget.staff) ...[
        PosButton(
          key: Key('free-bill-staff-${person.id}'),
          label: person.name,
          alignLeft: true,
          border: Border.fromBorderSide(
            person.id == _staff?.id ? palette.emphasis : palette.resting,
          ),
          fontWeight: person.id == _staff?.id
              ? FontWeight.w800
              : FontWeight.w600,
          onPressed: () => setState(() {
            _staff = person;
            _error = null;
          }),
        ),
        const SizedBox(height: PosSpace.xs),
      ],
    ];
  }

  List<Widget> _customerFields(AppStrings s) => [
    _field(
      key: const Key('free-bill-name'),
      controller: _name,
      hint: s.customerName,
    ),
    const SizedBox(height: PosSpace.sm),
    _field(
      key: const Key('free-bill-phone'),
      controller: _phone,
      hint: s.customerPhone,
      keyboardType: TextInputType.phone,
      // Arabic digits become ASCII as they are typed (XORD-004), and the
      // number stays left-to-right in either language.
      foldDigits: true,
    ),
  ];

  Widget _field({
    required Key key,
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    bool foldDigits = false,
  }) {
    final palette = context.pos;
    return TextField(
      key: key,
      controller: controller,
      keyboardType: keyboardType,
      textDirection: foldDigits ? TextDirection.ltr : null,
      inputFormatters: foldDigits ? const [FoldDigitsFormatter()] : null,
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _continue(),
      style: foldDigits
          ? PosText.mono(size: 14, color: palette.ink)
          : PosText.ui(size: 14, color: palette.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: PosText.ui(size: 14, color: palette.muted),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: palette.resting,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: palette.resting,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: palette.accentBorder,
        ),
      ),
    );
  }
}

/// What is missing from a free bill, in a sentence that says what to do.
/// Enum-keyed, so a new [FreeBillProblem] cannot reach the cashier unworded.
String freeBillProblemText(AppStrings s, FreeBillProblem problem) =>
    switch (problem) {
      FreeBillProblem.reasonMissing => s.freeBillNeedsReason,
      FreeBillProblem.reasonNotForFreeBill => s.freeBillReasonWrongList,
      FreeBillProblem.noteMissing => s.freeBillNeedsNote,
      FreeBillProblem.staffMealNeedsStaff => s.freeBillNeedsStaff,
      FreeBillProblem.customerNeedsName => s.freeBillNeedsName,
      FreeBillProblem.customerNeedsPhone => s.freeBillNeedsPhone,
    };
