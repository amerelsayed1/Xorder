import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/postgres/parked_ticket_codec.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';

/// Money on a screen: "385.00 EGP" in English and "385.00 ج.م" in Arabic, read
/// figure first in both (the owner's rule, 2026-12-29). Checked where the
/// glyphs land, not only in the string: a right string drawn the wrong way
/// round is what this replaced.
void main() {
  const en = EnStrings();
  const ar = ArStrings();

  test('English is written exactly as before', () {
    for (final minor in [0, 38500, -5000, 123456789]) {
      final money = Money(minor);
      expect(money.shownIn(en), money.format(withCurrency: true));
    }
    expect(const Money(2000).shownIn(en, sign: '-'), '-20.00 EGP');
    expect(const Money(2000).shownIn(en, sign: '+'), '+20.00 EGP');
  });

  test('Arabic says ج.م, with Western digits and a space that does not break', () {
    final text = const Money(123450).shownIn(ar);
    expect(text, contains('1,234.50'));
    expect(text, contains('\u00A0ج.م'));
    expect(text, isNot(contains('EGP')));
  });

  test('another currency keeps its code in both languages', () {
    const dinar = Money(12500, currency: 'KWD', exponent: 3);
    expect(dinar.shownIn(en), '12.500 KWD');
    expect(dinar.shownIn(ar), allOf(contains('12.500'), contains('KWD')));
  });

  // The same amount in everything a screen puts one in.
  final amount = const Money(38500).shownIn(ar, sign: '-');
  for (final (name, text, direction) in [
    ('on its own in an Arabic row', amount, TextDirection.rtl),
    ('in a left-to-right widget', amount, TextDirection.ltr),
    ('in an Arabic sentence', 'خصم $amount من الفاتورة', TextDirection.rtl),
    ('after a Latin name', 'Visa · $amount', TextDirection.rtl),
    ('in a sentence that isolates it', 'من \u2066$amount\u2069 · 1 دفعة', TextDirection.rtl),
  ]) {
    testWidgets('minus, figure, then ج.م to their left: $name', (tester) async {
      await tester.pumpWidget(
        Center(child: Text(text, textDirection: direction)),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      Rect at(String part) {
        final start = text.indexOf(part);
        return paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + part.length),
            )
            .map((box) => box.toRect())
            .reduce((a, b) => a.expandToInclude(b));
      }

      expect(at('ج.م').right, lessThanOrEqualTo(at('-').left + 0.5));
      expect(at('-').right, lessThanOrEqualTo(at('385.00').left + 0.5));
    });
  }

  testWidgets('the figure and ج.م never part company at a line end', (
    tester,
  ) async {
    final sentence = 'المتبقي ${const Money(38500).shownIn(ar)}';
    for (var width = 60.0; width < 400; width += 10) {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: width,
            child: Text(
              sentence,
              textDirection: TextDirection.rtl,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText),
      );
      final wide = paragraph.getMaxIntrinsicWidth(double.infinity);
      // Narrower than the amount itself, nothing could keep it whole.
      if (width < wide * 0.7) continue;
      double top(String part) {
        final start = sentence.indexOf(part);
        return paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: start, extentOffset: start + part.length),
            )
            .first
            .top;
      }

      expect(top('ج'), closeTo(top('385.00'), 6), reason: 'at $width');
    }
  });

  test('what is stored and sent still says EGP', () {
    final ticket = TicketEngine.addLine(
      Ticket(id: 'txn-1', orderType: OrderType.takeaway),
      const Product(
        id: 1,
        categoryId: 1,
        nameEn: 'Water',
        nameAr: 'مياه',
        price: Money(38500),
      ),
    ).ticket!;
    // Shown in Arabic first, as on the till: showing it changes nothing.
    expect(ticket.totals.total.shownIn(ar), contains('ج.م'));

    final wire = jsonEncode(ParkedTicketCodec.encode(ticket));
    expect(wire, contains('"currency":"EGP"'));
    expect(wire, isNot(contains('ج.م')));
    expect(const Money(38500).format(withCurrency: true), '385.00 EGP');
    expect('${const Money(38500)}', '385.00 EGP');
  });

  test('screens and the slip go through shownIn; nothing writes the code itself', () {
    final offenders = [
      for (final folder in [
        'lib/features',
        '../../apps/xorder_pos_offline/lib',
        '../../apps/xorder_pos_cloud/lib',
      ])
        for (final file
            in Directory(folder).listSync(recursive: true).whereType<File>())
          if (file.path.endsWith('.dart') &&
              file.readAsStringSync().contains('format(withCurrency: true)'))
            file.path,
    ];
    expect(offenders, isEmpty);
  });
}
