// tax-change-safety BR-6: when the owner changes tax or fees mid-shift, the
// till says the new settings wait for the next shift, and keeps selling.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/features/sale/sale_screen.dart';
import 'package:xorder_pos_test_support/fakes.dart';

Map<String, Object?> _money(int? revision, {int rate = 1400}) => {
  'revision': ?revision,
  'tax_rules': [
    {'id': 1, 'name': 'VAT', 'rate_bp': rate, 'mode': 'exclusive'},
  ],
  'charges': <Object?>[],
};

void main() {
  Future<bool> waiting(
    Map<String, Object?>? pinned,
    Map<String, Object?>? live,
  ) async {
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        shiftMoneyPayloadProvider.overrideWith((ref) async => pinned),
        liveMoneyPayloadProvider.overrideWith((ref) async => live),
      ],
    );
    addTearDown(container.dispose);
    await container.read(shiftMoneyPayloadProvider.future);
    await container.read(liveMoneyPayloadProvider.future);
    return container.read(moneySettingsWaitingProvider);
  }

  test(
    'raised only when the live settings moved on from the shift copy',
    () async {
      expect(await waiting(_money(1), _money(1)), isFalse);
      expect(await waiting(_money(1), _money(2)), isTrue);
      expect(await waiting(null, _money(2)), isFalse, reason: 'nothing pinned');
      expect(await waiting(_money(1), null), isFalse);
    },
  );

  test('a shift pinned before revisions is compared by its settings', () async {
    expect(
      await waiting(_money(null), _money(1)),
      isFalse,
      reason: 'the platform upgrade alone changes nothing',
    );
    expect(await waiting(_money(null), _money(1, rate: 1500)), isTrue);
  });

  for (final arabic in [false, true]) {
    testWidgets('the sale screen shows the notice (${arabic ? 'ar' : 'en'})', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(),
            moneySettingsWaitingProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: buildPosTheme(),
            locale: Locale(arabic ? 'ar' : 'en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: SaleScreen(onLock: () {}, onTables: () {}, onOrders: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final AppStrings strings = arabic ? const ArStrings() : const EnStrings();
      expect(
        find.byKey(const ValueKey('money-settings-waiting')),
        findsOneWidget,
      );
      expect(find.text(strings.moneySettingsWaiting), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
