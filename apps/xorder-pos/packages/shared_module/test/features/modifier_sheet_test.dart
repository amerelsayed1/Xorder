import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/features/sale/widgets/modifier_sheet.dart';

/// The modifier sheet (2026-12-27 rework): a readable header in both themes,
/// a radio or checkbox decided by the group's `maxSelect`, the cap enforced by
/// disabling, a live count, and Add held until every required group is met.
void main() {
  const product = Product(
    id: 1,
    categoryId: 1,
    nameEn: 'Mixed grill for one',
    nameAr: 'مشكل فردي',
    price: Money(38000),
  );

  Modifier option(
    int id,
    int group,
    String name, {
    int delta = 0,
    bool available = true,
  }) => Modifier(
    id: id,
    groupId: group,
    nameEn: name,
    priceDelta: Money(delta),
    isAvailable: available,
  );

  // Shaped like the screenshot: a sauce group of up to two and a "without"
  // group of up to three, plus a required one-of size.
  final size = ModifierGroup(
    id: 10,
    nameEn: 'Size',
    isRequired: true,
    maxSelect: 1,
    modifiers: [
      option(101, 10, 'Regular'),
      option(102, 10, 'Large', delta: 5000),
    ],
  );
  final sauce = ModifierGroup(
    id: 20,
    nameEn: 'Sauce',
    maxSelect: 2,
    modifiers: [
      option(201, 20, 'Tahini'),
      option(202, 20, 'Garlic'),
      option(203, 20, 'Chili'),
      option(204, 20, 'Pickles', available: false),
    ],
  );

  ModifierSelection? result;

  Future<void> pump(
    WidgetTester tester, {
    List<ModifierGroup>? groups,
    PosPalette palette = PosPalette.light,
    Locale locale = const Locale('en'),
  }) async {
    result = null;
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPosTheme(palette),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await ModifierSheet.show(
                context,
                product: product,
                groups: groups ?? [size, sauce],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    // The strings delegate loads asynchronously.
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder optionTile(int id) => find.byKey(Key('modifier-option-$id'));
  String status(int group) =>
      (find
                  .descendant(
                    of: find.byKey(Key('modifier-group-status-$group')),
                    matching: find.byType(RichText),
                  )
                  .evaluate()
                  .first
                  .widget
              as RichText)
          .text
          .toPlainText();

  for (final palette in [PosPalette.light, PosPalette.dark]) {
    testWidgets(
      'the product name is readable on the header (${palette.brightness.name})',
      (tester) async {
        await pump(tester, palette: palette);

        final name = tester.widget<Text>(find.text('Mixed grill for one'));
        // The header now sits on the dialog's own surface; the name is the
        // theme's heading ink, never a literal white on a cream band.
        expect(name.style?.color, palette.ink);
        expect(name.style?.color, isNot(palette.surface));
        expect(find.text('مشكل فردي'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'one-of groups are radios, several-of groups are checkboxes, with rules and counts',
    (tester) async {
      await pump(tester);

      expect(find.text('Pick one'), findsOneWidget);
      expect(find.text('Pick up to 2'), findsOneWidget);
      expect(status(10), contains('Required'));
      // A required one-of group opens on its first option (defaultSelection).
      expect(status(10), contains('1/1'));
      expect(status(20), contains('Optional'));
      expect(status(20), contains('0/2'));

      // The drawn mark: round for a radio, square for a checkbox.
      BoxShape shapeIn(int id) {
        final box = tester.widget<Container>(
          find
              .descendant(of: optionTile(id), matching: find.byType(Container))
              .first,
        );
        return (box.decoration! as BoxDecoration).shape;
      }

      expect(shapeIn(101), BoxShape.circle);
      expect(shapeIn(201), BoxShape.rectangle);
    },
  );

  testWidgets('a radio swaps, and a required one cannot be emptied', (
    tester,
  ) async {
    await pump(tester);
    expect(status(10), contains('1/1'));

    await tester.tap(optionTile(102));
    await tester.pumpAndSettle();
    expect(status(10), contains('1/1'));
    // The price follows the size.
    expect(find.textContaining('430.00'), findsWidgets);

    // Tapping the chosen option of a required one-of group keeps it.
    await tester.tap(optionTile(102));
    await tester.pumpAndSettle();
    expect(status(10), contains('1/1'));
  });

  testWidgets('a full checkbox group disables the rest until one is cleared', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(optionTile(201));
    await tester.tap(optionTile(202));
    await tester.pumpAndSettle();
    expect(status(20), contains('2/2'));

    InkWell tile(int id) => tester.widget<InkWell>(optionTile(id));
    expect(tile(203).onTap, isNull, reason: 'at the cap, the third waits');
    expect(tile(204).onTap, isNull, reason: 'out of stock, always');
    expect(tile(201).onTap, isNotNull, reason: 'a chosen one can be cleared');

    await tester.tap(optionTile(201));
    await tester.pumpAndSettle();
    expect(status(20), contains('1/2'));
    expect(tile(203).onTap, isNotNull);
  });

  testWidgets('add waits for the required group and names it', (tester) async {
    // A required pick-at-least-one group of checkboxes starts empty.
    final sides = ModifierGroup(
      id: 40,
      nameEn: 'Sides',
      isRequired: true,
      maxSelect: 2,
      modifiers: [
        option(401, 40, 'Rice'),
        option(402, 40, 'Fries', delta: 1500),
      ],
    );
    await pump(tester, groups: [size, sides]);

    expect(find.text('Pick up to 2'), findsOneWidget);
    expect(status(40), contains('0/2'));
    expect(find.text('Still to choose: Sides'), findsOneWidget);
    await tester.tap(find.text('Add to ticket'));
    await tester.pumpAndSettle();
    expect(result, isNull, reason: 'nothing is added while Sides is empty');

    await tester.tap(optionTile(402));
    await tester.tap(find.text('+'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('modifier-missing')), findsNothing);
    // 380 + 15 for fries, times two.
    expect(find.textContaining('790.00'), findsWidgets);

    await tester.tap(find.text('Add to ticket'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.quantity, 2);
    expect(result!.modifiers.map((m) => m.id), unorderedEquals([101, 402]));
  });

  testWidgets('an optional one-of group can be cleared', (tester) async {
    final drink = ModifierGroup(
      id: 30,
      nameEn: 'Drink',
      maxSelect: 1,
      modifiers: [option(301, 30, 'Cola'), option(302, 30, 'Water')],
    );
    await pump(tester, groups: [drink]);

    await tester.tap(optionTile(301));
    await tester.pumpAndSettle();
    expect(status(30), contains('1/1'));
    await tester.tap(optionTile(301));
    await tester.pumpAndSettle();
    expect(status(30), contains('0/1'));
  });

  testWidgets('Arabic lays out right-to-left with its own words', (
    tester,
  ) async {
    await pump(tester, locale: const Locale('ar'));

    expect(
      Directionality.of(tester.element(optionTile(101))),
      TextDirection.rtl,
    );
    expect(find.text('اختر واحدًا'), findsOneWidget);
    expect(find.text('اختر حتى 2'), findsOneWidget);
    expect(status(10), contains('مطلوب'));
    expect(status(20), contains('اختياري'));
    // The radio sits at the leading edge: to the right of the name in RTL.
    final mark = tester.getCenter(
      find
          .descendant(of: optionTile(101), matching: find.byType(Container))
          .first,
    );
    final label = tester.getCenter(find.text('Regular'));
    expect(mark.dx, greaterThan(label.dx));
    expect(tester.takeException(), isNull);
  });
}
