import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/domain/models/discount.dart';

/// The till's discounts on a cloud table check as the platform takes them
/// (POS-BE-034 amendment 2026-12-14, "table-check discounts"), and back.
///
/// Pure: no socket, no store. [PlatformParkedStore] decides when to send;
/// this only says what.
abstract final class TableDiscountWire {
  /// The keys of a `discount` rule that change what the platform charges or
  /// what it records about who allowed it. `name` is left out on purpose: it
  /// is echoed, never priced, and a rule rebuilt from a platform that kept no
  /// name would otherwise be "changed" on every save and sent again for ever.
  static const _compared = [
    'percent_bp',
    'amount_minor',
    'max_minor',
    'reason',
    'discount_id',
    'reason_id',
    'approved_by_user_id',
  ];

  /// [d] as the `discount` object of a `line_discount` / `order_discount` op,
  /// or null when there is nothing to send (it comes to nothing, and the
  /// engine drops one that does).
  ///
  /// A percentage goes as its rate and ceiling, never as the amount it comes
  /// to today: the platform re-applies a rate when the line or the bill moves,
  /// as `TicketEngine._repriced` does here, so both sides land on the same
  /// figure after a waiter's round. A percentage with no rate is a payload
  /// from a build that kept only the amount, and goes as that amount.
  static Map<String, Object?>? rule(AppliedDiscount d) {
    final bp = d.valueBp;
    final Map<String, Object?> priced;
    if (d.kind == DiscountKind.percentage && bp != null) {
      if (bp < 1) return null;
      final ceiling = d.ceiling?.minor;
      priced = {
        'percent_bp': bp > 10000 ? 10000 : bp,
        if (ceiling != null && ceiling >= 1) 'max_minor': ceiling,
      };
    } else {
      final amount = d.kind == DiscountKind.fixed
          ? (d.valueMinor ?? d.amount).minor
          : d.amount.minor;
      if (amount < 1) return null;
      priced = {'amount_minor': amount};
    }
    return {
      ...priced,
      'reason': ?_clip(d.note, 255),
      'name': ?_clip(d.nameSnapshot, 150),
      'discount_id': ?(d.discountId != null && d.discountId! >= 1
          ? d.discountId
          : null),
      'reason_id': ?(d.reasonId != null && d.reasonId! >= 1 ? d.reasonId : null),
      'approved_by_user_id': ?d.approvedByStaffId,
    };
  }

  /// Whether rule [a] (as sent) and [b] (as the platform echoes it, every
  /// key present and null when unset) say the same thing. Null is "none".
  static bool same(Map<String, Object?>? a, Map<String, Object?>? b) {
    if (a == null || b == null) return a == null && b == null;
    for (final key in _compared) {
      if (a[key] != b[key]) return false;
    }
    return true;
  }

  /// A stable text for [rule], to find what this till remembers about it.
  static String signature(Map<String, Object?>? rule) => rule == null
      ? '-'
      : [for (final key in _compared) '${rule[key] ?? ''}'].join('|');

  /// The platform's echoed rule as an [AppliedDiscount] on [lineKey] (null:
  /// the bill's), at [rule]`.applied_minor` — the platform's own figure, so
  /// the till's total is the one settle will take.
  ///
  /// [remembered] is what this till held for the same rule, if anything:
  /// the approver's name and what was agreed live only here, because the
  /// wire carries neither. Without it the codec's precedent for a payload
  /// that predates them applies: what the platform holds is what was agreed
  /// (nothing is re-asked), and the share is not held (no base).
  static AppliedDiscount? fromWire(
    Map<String, Object?> rule, {
    required String? lineKey,
    String? lineId,
    required String currency,
    required int exponent,
    AppliedDiscount? remembered,
  }) {
    Money money(int minor) =>
        Money(minor, currency: currency, exponent: exponent);
    final applied = rule['applied_minor'];
    if (applied is! int || applied <= 0) return null;
    final bp = rule['percent_bp'];
    final fixed = rule['amount_minor'];
    final ceiling = rule['max_minor'];
    final amount = money(applied);
    final memory = remembered;
    return AppliedDiscount(
      nameSnapshot:
          memory?.nameSnapshot ??
          _text(rule['name']) ??
          _text(rule['reason']) ??
          (bp is int ? _percent(bp) : '—'),
      kind: bp is int ? DiscountKind.percentage : DiscountKind.fixed,
      valueBp: bp is int ? bp : null,
      valueMinor: bp is int ? null : (fixed is int ? money(fixed) : null),
      ceiling: bp is int && ceiling is int ? money(ceiling) : null,
      amount: amount,
      // Who took it off, as this till knows it first: the platform's
      // `by_user_id` is the op's actor, which is the approver when there was
      // one (they hold `pos.discount`), not the cashier who applied it.
      appliedByStaffId:
          memory?.appliedByStaffId ??
          switch (rule['by_user_id']) {
            final int id => id,
            _ => 0,
          },
      discountId: _int(rule['discount_id']),
      reasonId: _int(rule['reason_id']),
      note: _text(rule['reason']),
      lineKey: lineKey,
      lineId: lineKey == null ? null : lineId,
      approvedByStaffId: _int(rule['approved_by_user_id']),
      approvedByName: memory?.approvedByName,
      agreedAmount: memory?.agreedAmount ?? amount,
      agreedBase: memory?.agreedBase,
    );
  }

  /// [d] on another line key. The rebuilt sent line has no options, so its
  /// key is not the key the discount was put on.
  static AppliedDiscount onLine(
    AppliedDiscount d,
    String? lineKey, {
    String? lineId,
  }) =>
      AppliedDiscount(
        nameSnapshot: d.nameSnapshot,
        kind: d.kind,
        amount: d.amount,
        appliedByStaffId: d.appliedByStaffId,
        discountId: d.discountId,
        lineKey: lineKey,
        lineId: lineKey == null ? null : lineId,
        valueBp: d.valueBp,
        valueMinor: d.valueMinor,
        reasonId: d.reasonId,
        note: d.note,
        approvedByName: d.approvedByName,
        approvedByStaffId: d.approvedByStaffId,
        ceiling: d.ceiling,
        agreedAmount: d.agreedAmount,
        agreedBase: d.agreedBase,
      );

  /// [d] for the held-op file, everything a rebuilt ticket needs to show it
  /// exactly as the cashier left it while the platform does not have it yet.
  static Map<String, Object?> snapshot(AppliedDiscount d) => {
    'name': d.nameSnapshot,
    'kind': d.kind.wire,
    'value_bp': d.valueBp,
    'value_minor': d.valueMinor?.minor,
    'amount_minor': d.amount.minor,
    'applied_by': d.appliedByStaffId,
    'discount_id': d.discountId,
    'reason_id': d.reasonId,
    'note': d.note,
    'approved_by_name': d.approvedByName,
    'approved_by_id': d.approvedByStaffId,
    'ceiling_minor': d.ceiling?.minor,
    'agreed_minor': d.agreedAmount?.minor,
    'agreed_base_minor': d.agreedBase?.minor,
  };

  /// Read back after a restart, so nothing casts: an unreadable snapshot is
  /// null and its op still goes to the platform; only the local copy is lost.
  static AppliedDiscount? fromSnapshot(
    Object? raw, {
    required String? lineKey,
    String? lineId,
    required String currency,
    required int exponent,
  }) {
    if (raw is! Map) return null;
    Money? money(Object? v) =>
        v is int ? Money(v, currency: currency, exponent: exponent) : null;
    final amount = money(raw['amount_minor']);
    final name = raw['name'];
    if (amount == null || name is! String) return null;
    return AppliedDiscount(
      nameSnapshot: name,
      kind:
          DiscountKind.fromWire(raw['kind'] is String ? raw['kind'] as String : '') ??
          DiscountKind.fixed,
      valueBp: _int(raw['value_bp']),
      valueMinor: money(raw['value_minor']),
      amount: amount,
      appliedByStaffId: _int(raw['applied_by']) ?? 0,
      discountId: _int(raw['discount_id']),
      reasonId: _int(raw['reason_id']),
      note: _text(raw['note']),
      lineKey: lineKey,
      lineId: lineKey == null ? null : lineId,
      approvedByName: _text(raw['approved_by_name']),
      approvedByStaffId: _int(raw['approved_by_id']),
      ceiling: money(raw['ceiling_minor']),
      agreedAmount: money(raw['agreed_minor']),
      agreedBase: money(raw['agreed_base_minor']),
    );
  }

  static int? _int(Object? v) => v is int ? v : null;

  static String? _text(Object? v) =>
      v is String && v.trim().isNotEmpty ? v : null;

  /// "12.5%" for a rule that came with neither name nor reason. Latin digits
  /// whatever the language, as every number on the till is.
  static String _percent(int bp) {
    final whole = bp ~/ 100;
    final rest = bp % 100;
    if (rest == 0) return '$whole%';
    final frac = rest.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '');
    return '$whole.$frac%';
  }

  static String? _clip(String? text, int max) {
    final t = text?.trim() ?? '';
    if (t.isEmpty) return null;
    final runes = t.runes.toList();
    return runes.length > max ? String.fromCharCodes(runes.take(max)) : t;
  }
}
