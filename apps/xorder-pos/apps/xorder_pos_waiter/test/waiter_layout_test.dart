import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/strings.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

import 'support/layout_harness.dart';

/// Every screen of the handheld in Arabic and English, on phones and tablets,
/// at 100% and 130% text, with long and mixed names: nothing overflows, and
/// everything a thumb is asked to hit is 48 or more.
void main() {
  setUpAll(loadWaiterFonts);

  for (final c in layoutCases) {
    testWidgets('no overflow and no small target: $c', (tester) async {
      final problems = <String>{};
      var screen = 'start';
      final report = FlutterError.onError;
      FlutterError.onError = (details) => problems.add('at or just after "$screen": ${details.exceptionAsString().split('\n').first}');
      try {
        await walkScreens(tester, c, (name) async {
          screen = name;
          final targets = await androidTapTargetGuideline.evaluate(tester);
          // The certificate's fingerprint is text to read (and select), not a button.
          if (!targets.passed && !targets.reason!.contains('isReadOnly')) problems.add('$name: ${targets.reason}');
        });
      } finally {
        FlutterError.onError = report;
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }

  const phone = Size(360, 640);

  testWidgets('in Arabic the screen runs from the right; an address still reads left to right', (tester) async {
    await bootLayout(tester, const LayoutCase(phone, arabic: true), LayoutTill(), mode: WaiterMode.cloud, remembered: false);
    await tester.enterText(find.byKey(const Key('target')), 'demo');
    await tester.pumpAndSettle();
    final domain = tester.getRect(find.text('.xorder.io'));
    final slug = tester.getRect(find.descendant(of: find.byKey(const Key('target')), matching: find.byType(EditableText)));
    expect(slug.right, lessThanOrEqualTo(domain.left + 1), reason: 'demo.xorder.io, not .xorder.io demo');
    expect(tester.widget<TextField>(find.byKey(const Key('target'))).textAlign, TextAlign.right, reason: 'the name ends at the domain');

    await bootLayout(tester, const LayoutCase(phone, arabic: true), LayoutTill());
    TextField field(String key) => tester.widget<TextField>(find.byKey(Key(key)));
    expect(field('target').textAlign, TextAlign.right, reason: 'the address sits under its label');
    expect(field('target').textDirection, TextDirection.ltr);
    expect(field('pin').textAlign, TextAlign.right);
    expect(field('pin').decoration!.hintTextDirection, TextDirection.rtl, reason: 'the hint is an Arabic sentence');
  });

  for (final arabic in [true, false]) {
    testWidgets('an unsent line is marked on its start edge (${arabic ? 'ar' : 'en'})', (tester) async {
      await bootLayout(tester, LayoutCase(phone, arabic: arabic), LayoutTill());
      await signInLayout(tester);
      await tapInView(tester, find.byKey(const Key('table-1')));
      await tapInView(tester, find.byKey(const Key('check-tab')));
      // A Border(left:) would mark the wrong edge in Arabic, so the side is
      // resolved the way the painter does it.
      final edges = <double>[];
      for (final box in tester.widgetList<Container>(find.byType(Container))) {
        final decoration = box.decoration;
        if (decoration is! BoxDecoration) continue;
        final edge = switch (decoration.border) {
          BorderDirectional(:final start) => start.width,
          Border(:final left, :final right) => arabic ? right.width : left.width,
          _ => 0.0,
        };
        edges.add(edge);
      }
      expect(edges, contains(4.0));
    });
  }

  testWidgets('a long table name and a large total are whole on the smallest phone at 130%', (tester) async {
    await bootLayout(tester, const LayoutCase(Size(320, 568), arabic: true, scale: 1.3), LayoutTill());
    await signInLayout(tester);
    void whole(Finder finder) {
      for (final p in tester.renderObjectList<RenderParagraph>(
        find.descendant(of: find.byKey(const Key('table-1')), matching: finder),
      )) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
        expect(p.size.width, greaterThanOrEqualTo(p.getMaxIntrinsicWidth(double.infinity) - 1), reason: p.text.toPlainText());
      }
      expect(finder, findsWidgets);
    }

    whole(find.text(longLabel));
    whole(find.textContaining('1,234,567.50', findRichText: true));

    // Read from the right: the figure, then ج.م on its left, as on the till.
    final total = tester.renderObject<RenderParagraph>(find.descendant(
      of: find.byKey(const Key('table-1')),
      matching: find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains('1,234,567.50')),
    ));
    final text = total.text.toPlainText();
    Rect at(String part) {
      final start = text.indexOf(part);
      return total
          .getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: start + part.length))
          .map((b) => b.toRect())
          .reduce((a, b) => a.expandToInclude(b));
    }

    expect(text, isNot(contains('EGP')));
    expect(at('ج.م').right, lessThanOrEqualTo(at('1,234,567.50').left + 0.5));
  });

  group('words', () {
    const ar = ArWaiterStrings(WaiterMode.cloud), en = EnWaiterStrings(WaiterMode.cloud);

    test('Arabic counts as Arabic does', () {
      expect([for (final n in [1, 2, 3, 10, 11, 24, 103]) ar.items(n)],
          ['صنف واحد', 'صنفان', '3 أصناف', '10 أصناف', '11 صنفًا', '24 صنفًا', '103 أصناف']);
      expect(ar.guests(2), 'ضيفان');
    });

    test("the platform's refusals are worded like the till's own", () {
      String word(WaiterStrings s, String reason) => s.failure(WaiterLinkFailure(WaiterError.refused, 422, detail: reason));
      for (final s in <WaiterStrings>[ar, en]) {
        expect(word(s, 'unavailable'), s.outOfStock);
        expect(word(s, 'unknown_product'), s.outOfStock);
        expect(word(s, 'required_option'), s.optionsRequired);
      }
    });
  });

  testWidgets('a free table says how many it seats, not that guests are there', (tester) async {
    await bootLayout(tester, const LayoutCase(phone, arabic: false), LayoutTill());
    await signInLayout(tester);
    expect(find.text('4 seats'), findsOneWidget);
    expect(find.text('4 guests'), findsNothing);
  });
}
