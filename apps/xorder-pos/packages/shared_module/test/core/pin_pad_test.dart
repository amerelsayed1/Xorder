import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';

/// XORD-117: the PIN pad keeps one layout in both languages.
///
/// A keypad is a physical arrangement, not a sentence: the payment keypad
/// already reads 7-8-9 in Arabic, and a PIN learned as "the top-left key" on
/// one till must be the same key on the next whatever its language. Before
/// the fix the grid followed the page's direction, so Arabic drew 3-2-1 with
/// ⌫ on the left — found live on the lock screen on 2026-12-14. The shift and
/// supervisor dialogs use the same pad, so this covers them too.
void main() {
  Widget host(String locale, List<String> typed) => MaterialApp(
    locale: Locale(locale),
    theme: buildPosTheme(PosPalette.light),
    localizationsDelegates: const [
      AppLocalizations(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: PosSize.pinPad,
          child: PinPad(onDigit: typed.add, onBackspace: () => typed.add('⌫')),
        ),
      ),
    ),
  );

  for (final locale in ['en', 'ar']) {
    testWidgets('in "$locale": 1-2-3 left to right on top, ⌫ bottom right', (
      tester,
    ) async {
      final typed = <String>[];
      await tester.pumpWidget(host(locale, typed));
      await tester.pumpAndSettle();

      double x(String key) => tester.getCenter(find.text(key)).dx;
      double y(String key) => tester.getCenter(find.text(key)).dy;

      expect(x('1'), lessThan(x('2')));
      expect(x('2'), lessThan(x('3')));
      expect(x('7'), lessThan(x('9')));
      expect(x('0'), lessThan(x('⌫')), reason: '⌫ is on the right');
      expect(y('1'), lessThan(y('7')), reason: 'a phone pad: 1 on top');

      // And each key still types what it says.
      await tester.tap(find.text('1'));
      await tester.tap(find.text('⌫'));
      expect(typed, ['1', '⌫']);
    });
  }
}
