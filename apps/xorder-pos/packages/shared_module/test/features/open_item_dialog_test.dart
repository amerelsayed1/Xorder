import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/features/sale/widgets/open_item_dialog.dart';

/// The open-item dialog's quantity is a count. With the currency appended
/// ("1 EGP") it did not fit its 36-wide box and wrapped onto two lines.
void main() {
  Future<void> open(
    WidgetTester tester, {
    String locale = 'en',
    PosPalette palette = PosPalette.light,
    Key? boundary,
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          child: MaterialApp(
            locale: Locale(locale),
            theme: buildPosTheme(palette),
            localizationsDelegates: const [
              AppLocalizations(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => OpenItemDialog.show(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // The fields are touch targets: each one's outline is the whole
  // [PosSize.touchField] box. Before, the decorator drew its outline at its
  // natural height (about 23 of 44) at the top of the box while still
  // reporting the full height, so only the pixels tell: the bottom edge of
  // each field's box must be border, not dialog background.
  for (final locale in ['en', 'ar']) {
    for (final palette in [PosPalette.light, PosPalette.dark]) {
      testWidgets('both fields draw their outline down the whole touch box '
          '($locale, ${palette.isDark ? 'dark' : 'light'})', (tester) async {
        final boundary = GlobalKey();
        await open(
          tester,
          locale: locale,
          palette: palette,
          boundary: boundary,
        );

        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(2));
        final ro =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pixels = (await tester.runAsync(() async {
          final image = await ro.toImage();
          final data = await image.toByteData();
          final width = image.width;
          image.dispose();
          return (data!, width);
        }))!;
        Color at(Offset p) {
          final i = (p.dy.floor() * pixels.$2 + p.dx.floor()) * 4;
          return Color.fromARGB(
            pixels.$1.getUint8(i + 3),
            pixels.$1.getUint8(i),
            pixels.$1.getUint8(i + 1),
            pixels.$1.getUint8(i + 2),
          );
        }

        for (final field in fields.evaluate()) {
          final box = tester.getRect(find.byWidget(field.widget));
          expect(box.height, PosSize.touchField);
          final bottomEdge = at(Offset(box.center.dx, box.bottom - 1));
          expect(
            bottomEdge,
            isNot(palette.surface),
            reason: 'the outline stops short of the bottom of its box',
          );
        }
      });
    }
  }

  for (final locale in ['en', 'ar']) {
    testWidgets('the quantity is a bare count, on one line ($locale)', (
      tester,
    ) async {
      await open(tester, locale: locale);

      expect(find.text('1 EGP'), findsNothing);
      final count = find.text('1');
      expect(count, findsWidgets);
      expect(tester.getSize(count.first).height, lessThan(24));

      await tester.tap(find.text('+').first);
      await tester.pumpAndSettle();
      expect(find.text('2'), findsWidgets);
      expect(find.text('2 EGP'), findsNothing);
    });
  }
}
