import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/config/app_version.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/features/shift/presentation/shift_dialogs.dart';
import 'package:shared_module/features/start/start_screen.dart';
import 'package:xorder_pos_test_support/fonts.dart';

import 'start_till.dart';

/// The start screen inside the whole till, in both modes: the business's logo,
/// its name and the sign-in button, centred above the status bar (owner,
/// 29 Dec 2026).
void main() {
  setUpAll(loadPosFonts);

  final bar = find.byKey(const Key('till-status-bar'));
  final button = find.byKey(const Key('start-sign-in'));
  final logo = find.byKey(const Key('start-business-logo'));
  Finder inBar(Finder f) => find.descendant(of: bar, matching: f);

  AppStrings words(String language) =>
      language == 'ar' ? const ArStrings() : const EnStrings();

  const longName =
      'مطعم ومشويات محسوب الأصلي Mahsoub Original Grill & Seafood House';

  for (final mode in DeploymentMode.values) {
    for (final language in ['en', 'ar']) {
      for (final brightness in Brightness.values) {
        testWidgets('${mode.name}, $language, ${brightness.name}: logo, name, '
            'button and nothing else', (tester) async {
          await StartTill(
            mode: mode,
            language: language,
            brightness: brightness,
            logo: await logoPng(tester, 800, 440),
          ).pump(tester);
          final s = words(language);
          final name = find.text('MAHSOUB GRILL');

          expect(tester.takeException(), isNull);
          expect(
            Theme.of(tester.element(button)).brightness,
            brightness,
            reason: 'the till is in the theme it was asked for',
          );

          // The group, on the screen's centre line, with its own gaps.
          expect(tester.getSize(logo), StartLogo.maxSize);
          expect(tester.getRect(name).top - tester.getRect(logo).bottom, 20);
          expect(tester.getRect(button).top - tester.getRect(name).bottom, 32);
          expect(tester.getSize(button), const Size(520, 72));
          for (final part in [logo, name, button]) {
            expect(tester.getCenter(part).dx, 512);
          }
          final screen = tester.getRect(find.byType(StartScreen));
          expect(
            (tester.getRect(logo).top + tester.getRect(button).bottom) / 2,
            closeTo(screen.center.dy, 0.5),
          );

          // Gone from the screen; the branch and the till are the bar's.
          Finder onScreen(Finder f) =>
              find.descendant(of: find.byType(StartScreen), matching: f);
          for (final gone in [
            s.pointOfSale,
            s.branchCell,
            s.terminalCell,
            s.signInOnlyHelp,
            'Maadi',
            'Counter 1',
          ]) {
            expect(onScreen(find.text(gone)), findsNothing, reason: gone);
          }
          expect(onScreen(find.byType(Image)), findsOneWidget);

          expect(inBar(find.text('Maadi')), findsOneWidget);
          expect(inBar(find.text('Counter 1')), findsOneWidget);
          expect(inBar(find.text('v$posAppVersion')), findsOneWidget);
          expect(
            inBar(find.byKey(const Key('till-status-brand'))),
            findsOneWidget,
          );
        });
      }
    }
  }

  testWidgets('no logo leaves no gap: the name and the button are the group', (
    tester,
  ) async {
    await const StartTill().pump(tester);

    expect(tester.getSize(find.byType(StartLogo)), Size.zero);
    final screen = tester.getRect(find.byType(StartScreen));
    final name = tester.getRect(find.text('MAHSOUB GRILL'));
    expect(
      (name.top + tester.getRect(button).bottom) / 2,
      closeTo(screen.center.dy, 0.5),
    );
  });

  testWidgets('a logo that will not decode is the same as none', (
    tester,
  ) async {
    await StartTill(logo: Uint8List.fromList([0, 1, 2, 3, 4, 5])).pump(tester);

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(StartLogo)), Size.zero);
    expect(button, findsOneWidget);
  });

  for (final (label, width, height, drawn) in [
    ('wide', 1000, 100, const Size(200, 20)),
    ('tall', 300, 600, const Size(55, 110)),
  ]) {
    testWidgets('a $label logo is shown whole, never stretched', (
      tester,
    ) async {
      await StartTill(logo: await logoPng(tester, width, height)).pump(tester);

      expect(tester.getSize(logo).width, closeTo(drawn.width, 1));
      expect(tester.getSize(logo).height, closeTo(drawn.height, 1));
      expect(tester.getCenter(logo).dx, 512);
    });
  }

  for (final language in ['en', 'ar']) {
    testWidgets('a long mixed name wraps, in $language', (tester) async {
      await StartTill(
        language: language,
        tenant: longName,
        branch: 'فرع المعادي الجديد Maadi Corniche Street 9 branch',
      ).pump(tester);

      final name = find.text(longName.toUpperCase());
      expect(tester.takeException(), isNull);
      expect(tester.getSize(name).height, greaterThan(34 * 2));
      expect(tester.getSize(name).width, lessThanOrEqualTo(520));
      // It starts with an Arabic word, so it reads right to left on an English
      // till too, instead of having its two halves swapped.
      expect(tester.widget<Text>(name).textDirection, TextDirection.rtl);
      expect(button.hitTestable(), findsOneWidget);
    });

    testWidgets(
      'every warning at once at 1024×768: Sign in stays on screen '
      'and the last warning is reached, in $language',
      (tester) async {
        final till = StartTill(
          language: language,
          tenant: longName,
          logo: await logoPng(tester, 800, 440),
          allWarnings: true,
          queued: 12,
          online: false,
        );
        await till.pump(tester);
        final s = words(language);

        expect(tester.takeException(), isNull, reason: 'nothing overflows');
        expect(button.hitTestable(), findsOneWidget);
        expect(find.byKey(const Key('start-insecure-lan')), findsOneWidget);
        expect(find.text(s.terminalRejectedTitle), findsOneWidget);
        expect(
          find.text(s.terminalRejectedQueued.replaceFirst('{count}', '12')),
          findsOneWidget,
          reason: 'the warning keeps its figure; only the bar loses it',
        );
        expect(find.text(s.renewLicence), findsOneWidget);
        expect(find.byKey(const Key('start-eta-problem')), findsOneWidget);

        final last = find.byKey(const Key('start-eta-open'));
        await tester.scrollUntilVisible(
          last,
          80,
          scrollable: find.descendant(
            of: find.byType(StartScreen),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(last).bottom,
          lessThanOrEqualTo(tester.getRect(bar).top),
        );
        expect(
          find.byWidgetPredicate((w) => w is RawScrollbar),
          findsOneWidget,
          reason: 'one bar, not the desktop default on top of ours',
        );
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
      }),
    );
  }

  testWidgets('ENTER opens the sign-in, with the warnings up too', (
    tester,
  ) async {
    await const StartTill(allWarnings: true).pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(OpenShiftDialog), findsOneWidget);
  });

  group('the sync figures in the status bar', () {
    const cashier = PosStaff(
      id: 1,
      name: 'Rana A.',
      username: 'rana',
      role: FakeSessionRepository.cashier,
    );

    for (final language in ['en', 'ar']) {
      final s = words(language);
      for (final (label, till, plain, counted) in [
        (
          'waiting',
          StartTill(language: language, queued: 3),
          s.syncSynced,
          s.syncSyncedQueued(3),
        ),
        (
          'held',
          StartTill(language: language, queued: 3, held: 2),
          s.syncHeld,
          s.syncHeldQueued(2, 3),
        ),
        (
          'offline',
          StartTill(language: language, queued: 3, online: false),
          s.syncOffline,
          s.syncOfflineQueued(3),
        ),
        (
          'settings not applied',
          StartTill(language: language, queued: 3, behindPlatform: true),
          s.syncSettingsNotAppliedPlain,
          s.syncSettingsNotApplied(3),
        ),
      ]) {
        testWidgets('$label, $language: the state without figures on Start, '
            'the figures once signed in and on Lock', (tester) async {
          final container = await till.pump(tester);
          expect(inBar(find.text(plain)), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(SyncPill),
              matching: find.textContaining(RegExp(r'\d')),
            ),
            findsNothing,
          );

          final router = container.read(routerProvider);
          router.go(PosRoutes.lock);
          await tester.pumpAndSettle();
          expect(inBar(find.text(counted)), findsOneWidget);

          container.read(signedInStaffProvider.notifier).signIn(cashier);
          router.go(PosRoutes.home);
          await tester.pumpAndSettle();
          expect(inBar(find.text(counted)), findsOneWidget);
          expect(inBar(find.text(plain)), findsNothing);
        });
      }
    }

    testWidgets('a problem still warns without its figure', (tester) async {
      await const StartTill(held: 2).pump(tester);
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(SyncPill),
          matching: find.byType(Container),
        ),
      );
      expect(
        (box.decoration! as BoxDecoration).color,
        PosPalette.dark.offlinePillBg,
      );
    });

    testWidgets('an offline till says its branch server, as everywhere', (
      tester,
    ) async {
      await const StartTill(mode: DeploymentMode.offline).pump(tester);
      expect(
        inBar(find.text(const EnStrings().branchDatabaseReady)),
        findsOneWidget,
      );
      expect(find.byType(SyncPill), findsNothing);
    });
  });
}
