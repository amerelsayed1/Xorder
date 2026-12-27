import 'package:flutter/material.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/money/money.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/tokens.dart';
import '../../../core/ui/widgets/pos_widgets.dart';
import '../../../domain/models/catalog.dart';
import '../../../domain/services/ticket_engine.dart';

/// What the sheet returns when the cashier confirms.
class ModifierSelection {
  const ModifierSelection(this.modifiers, this.quantity);

  final List<Modifier> modifiers;
  final int quantity;
}

/// Required and optional modifier groups, shown before the line is added.
///
/// Centred modal, 620 wide, on the theme's `surface` with a 2px `lineStrong`
/// border. Header and footer stay put while the groups scroll. A group that
/// takes one option shows radio buttons, a group that takes several shows
/// checkboxes — decided by its `maxSelect`, never by its name. Add stays
/// disabled, with the missing groups named above it, until every required
/// group has what it needs.
class ModifierSheet extends StatefulWidget {
  const ModifierSheet({super.key, required this.product, required this.groups});

  final Product product;
  final List<ModifierGroup> groups;

  static Future<ModifierSelection?> show(
    BuildContext context, {
    required Product product,
    required List<ModifierGroup> groups,
  }) => showDialog<ModifierSelection>(
    context: context,
    barrierColor: context.pos.scrim,
    builder: (_) => ModifierSheet(product: product, groups: groups),
  );

  @override
  State<ModifierSheet> createState() => _ModifierSheetState();
}

class _ModifierSheetState extends State<ModifierSheet> {
  // Opens on the size the item is advertised at, as the platform's menu does.
  late List<Modifier> _selected = TicketEngine.defaultSelection(widget.groups);
  int _quantity = 1;

  Money get _unitPrice => priceWithOptions(widget.product, _selected);

  /// The header's figure: the running price once sizes decide it, the item's
  /// own otherwise — the same choice the platform's item modal makes.
  Money get _headerPrice => widget.groups.any((g) => g.isVariant)
      ? _unitPrice
      : widget.product.effectivePrice;

  int _count(ModifierGroup group) =>
      _selected.where((m) => m.groupId == group.id).length;

  bool _isSelected(Modifier modifier) =>
      _selected.any((m) => m.id == modifier.id);

  /// Groups that still stop the line from being added.
  List<ModifierGroup> get _unsatisfied => [
    for (final group in widget.groups)
      if (_count(group) < group.effectiveMinimum) group,
  ];

  void _toggle(ModifierGroup group, Modifier modifier) {
    // A required one-of group is a radio set: tapping the chosen option keeps
    // it rather than leaving the group empty. An optional one can be cleared.
    if (group.isSingleSelect && group.isRequired && _isSelected(modifier)) {
      return;
    }
    final next = TicketEngine.toggleModifier(_selected, group, modifier);
    if (identical(next, _selected))
      return; // at the cap: the option is disabled
    setState(() => _selected = next);
  }

  void _confirm() {
    final refusal = TicketEngine.validateSelection(widget.groups, _selected);

    if (refusal case RequiredGroupUnsatisfied(:final group)) {
      posToast(
        context,
        context.strings.pickGroupFirst(
          group.displayName(context.strings.languageCode),
        ),
      );
      return;
    }
    Navigator.of(context).pop(ModifierSelection(_selected, _quantity));
  }

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: context.pos.surface,
    insetPadding: const EdgeInsets.all(PosSpace.s24),
    shape: RoundedRectangleBorder(
      side: BorderSide(color: context.pos.lineStrong, width: 2),
      borderRadius: PosBorders.radius,
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 620,
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: PosSpace.lg),
              children: [for (final group in widget.groups) _group(group)],
            ),
          ),
          _footer(),
        ],
      ),
    ),
  );

  Widget _header() {
    final language = context.strings.languageCode;
    final alternate = language == 'ar'
        ? widget.product.nameEn
        : widget.product.nameAr;
    final subtitle = [
      alternate,
      widget.product.sku,
    ].whereType<String>().join(' · ');

    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(
        PosSpace.xl,
        PosSpace.lg,
        PosSpace.lg,
        PosSpace.lg,
      ),
      decoration: BoxDecoration(
        color: context.pos.surface,
        border: Border(bottom: context.pos.resting),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.product.displayName(language),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PosText.ui(
                    size: 20,
                    weight: FontWeight.w800,
                    color: context.pos.ink,
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: language == 'ar'
                        ? PosText.ui(size: 13, color: context.pos.muted)
                        : PosText.arabic(size: 13, color: context.pos.muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: PosSpace.md),
          Text(
            _headerPrice.format(withCurrency: true),
            style: PosText.mono(
              size: 22,
              weight: FontWeight.w600,
              color: context.pos.accent,
            ),
          ),
          const SizedBox(width: PosSpace.md),
          Material(
            color: context.pos.surface,
            child: InkWell(
              key: const Key('modifier-close'),
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: PosSize.minTouchTarget,
                height: PosSize.minTouchTarget,
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(context.pos.resting),
                ),
                alignment: Alignment.center,
                child: Text(
                  '×',
                  style: PosText.ui(size: 22, color: context.pos.ink),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _rule(ModifierGroup group) {
    final strings = context.strings;
    final min = group.effectiveMinimum;
    final max = group.maxSelect;
    if (group.isSingleSelect) return strings.modifierRuleOne;
    if (min <= 1) return strings.modifierRuleUpTo(max);
    if (min == max) return strings.modifierRuleExactly(max);
    return strings.modifierRuleRange(min, max);
  }

  Widget _group(ModifierGroup group) {
    final strings = context.strings;
    final count = _count(group);
    final missing = count < group.effectiveMinimum;
    final (chipBg, chipInk) = !group.isRequired
        ? (context.pos.chipBg, context.pos.chipText)
        : missing
        ? (context.pos.dangerSoft, context.pos.danger)
        : (context.pos.okSoft, context.pos.ok);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        PosSpace.xl,
        PosSpace.lg,
        PosSpace.xl,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.displayName(strings.languageCode),
                      style: PosText.ui(
                        size: 15,
                        weight: FontWeight.w700,
                        color: context.pos.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _rule(group),
                      style: PosText.ui(size: 12.5, color: context.pos.muted),
                    ),
                  ],
                ),
              ),
              Container(
                key: Key('modifier-group-status-${group.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: PosSpace.sm,
                  vertical: PosSpace.xs,
                ),
                color: chipBg,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: group.isRequired
                            ? strings.modifierRequired
                            : strings.modifierOptional,
                        style: PosText.ui(
                          size: 12,
                          weight: FontWeight.w600,
                          color: chipInk,
                        ),
                      ),
                      TextSpan(
                        text: ' · ',
                        style: PosText.ui(size: 12, color: chipInk),
                      ),
                      // Digits in mono and kept left-to-right, so "2/3" never
                      // turns into "3/2" inside an Arabic line.
                      TextSpan(
                        text: strings.modifierCount(count, group.maxSelect),
                        style: PosText.mono(
                          size: 12,
                          weight: FontWeight.w600,
                          color: chipInk,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: PosSpace.s10),
          LayoutBuilder(
            builder: (context, constraints) => GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                // Two columns where they fit; one on a narrow window, so a
                // long Arabic name is not cut to a few letters.
                crossAxisCount: constraints.maxWidth >= 440 ? 2 : 1,
                mainAxisSpacing: PosSpace.sm,
                crossAxisSpacing: PosSpace.sm,
                mainAxisExtent: 56,
              ),
              children: [
                for (final modifier in group.modifiers)
                  _option(group, modifier, count),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(ModifierGroup group, Modifier modifier, int count) {
    final selected = _isSelected(modifier);
    final name = modifier.displayName(context.strings.languageCode);
    // Shown and struck through rather than hidden: a cashier has to be able to
    // tell the customer "we're out of Large".
    final out = !modifier.isAvailable;
    // A full multi-select group: the rest wait until something is cleared.
    final full = !group.isSingleSelect && count >= group.maxSelect;
    final enabled = !out && (selected || !full);
    final ink = enabled ? context.pos.ink : context.pos.muted;

    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: group.isSingleSelect,
      enabled: enabled,
      child: Material(
        color: selected ? context.pos.accentSoft : context.pos.surface,
        shape: Border.fromBorderSide(
          selected
              ? BorderSide(color: context.pos.accent, width: 1.5)
              : context.pos.hairline,
        ),
        child: InkWell(
          key: Key('modifier-option-${modifier.id}'),
          // The whole row is the control; the drawn box below only shows the
          // state, so a tap is counted once wherever it lands.
          onTap: enabled ? () => _toggle(group, modifier) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: PosSpace.md),
            child: Row(
              children: [
                _SelectionMark(
                  radio: group.isSingleSelect,
                  selected: selected,
                  enabled: enabled,
                ),
                const SizedBox(width: PosSpace.s10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        PosText.ui(
                          size: 14,
                          weight: selected ? FontWeight.w600 : FontWeight.w400,
                          color: ink,
                        ).copyWith(
                          decoration: out ? TextDecoration.lineThrough : null,
                        ),
                  ),
                ),
                // A size is the price; an extra is added to it.
                if (modifier.isVariant || !modifier.priceDelta.isZero) ...[
                  const SizedBox(width: PosSpace.sm),
                  Text(
                    modifier.isVariant
                        ? modifier.priceDelta.format(withCurrency: true)
                        : '+${modifier.priceDelta.format(withCurrency: true)}',
                    // Left-to-right whatever the language, so the plus stays in
                    // front of the amount in an Arabic row.
                    textDirection: TextDirection.ltr,
                    style: PosText.mono(
                      size: 13,
                      color: selected ? context.pos.ink : context.pos.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer() {
    final strings = context.strings;
    final missing = _unsatisfied;
    final ready = missing.isEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: PosSpace.xl,
        vertical: PosSpace.s14,
      ),
      decoration: BoxDecoration(
        color: context.pos.surface,
        border: Border(top: context.pos.resting),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!ready) ...[
            Text(
              strings.modifierStillToChoose([
                for (final g in missing) g.displayName(strings.languageCode),
              ]),
              key: const Key('modifier-missing'),
              style: PosText.ui(
                size: 13,
                weight: FontWeight.w600,
                color: context.pos.danger,
              ),
            ),
            const SizedBox(height: PosSpace.sm),
          ],
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(context.pos.resting),
                ),
                child: Row(
                  children: [
                    _step(
                      '−',
                      _quantity > 1
                          ? () => setState(() => _quantity -= 1)
                          : null,
                    ),
                    SizedBox(
                      width: 56,
                      child: Center(
                        child: Text(
                          '$_quantity',
                          style: PosText.mono(color: context.pos.ink, size: 20),
                        ),
                      ),
                    ),
                    _step(
                      '+',
                      _quantity < 99
                          ? () => setState(() => _quantity += 1)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: PosSpace.md),
              Expanded(
                child: PosButton(
                  label: strings.addToTicket,
                  height: PosSize.secondaryAction,
                  alignLeft: true,
                  background: context.pos.accent,
                  foreground: context.pos.onAccent,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  trailing: Text(
                    (_unitPrice * _quantity).format(withCurrency: true),
                    style: PosText.mono(
                      size: 15,
                      weight: FontWeight.w600,
                      color: context.pos.onAccent,
                    ),
                  ),
                  onPressed: ready ? _confirm : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _step(String glyph, VoidCallback? onTap) => InkWell(
    onTap: onTap,
    child: SizedBox(
      width: 56,
      height: PosSize.secondaryAction,
      child: Center(
        child: Text(
          glyph,
          style: PosText.ui(
            color: onTap == null ? context.pos.muted : context.pos.ink,
            size: 20,
          ),
        ),
      ),
    ),
  );
}

/// The radio button or checkbox drawn at the leading edge of an option.
///
/// Drawn rather than a Material [Checkbox]/[Radio]: those take their own taps,
/// and the row already takes the tap for the whole option — two controls on
/// one press is the double toggle this avoids. Square like everything else in
/// the house style; the radio is the one round mark, because round is what
/// says "one of these" to a cashier.
class _SelectionMark extends StatelessWidget {
  const _SelectionMark({
    required this.radio,
    required this.selected,
    required this.enabled,
  });

  final bool radio;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final edge = selected
        ? context.pos.accent
        : (enabled ? context.pos.lineStrong : context.pos.line);

    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: radio ? BoxShape.circle : BoxShape.rectangle,
        color: !radio && selected ? context.pos.accent : null,
        border: Border.all(color: edge, width: 2),
      ),
      alignment: Alignment.center,
      child: !selected
          ? null
          : radio
          ? Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.pos.accent,
              ),
            )
          : Icon(Icons.check, size: 14, color: context.pos.onAccent),
    );
  }
}
