import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/config/app_version.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/start/start_screen.dart';
import 'package:xorder_pos_offline/wiring.dart';
import 'package:xorder_pos_test_support/fakes.dart';
import 'package:xorder_pos_test_support/fonts.dart';

/// The start screen as this app ships it, with this app's back office bound
/// (owner, 29 Dec 2026). The screen's own layout is `shared_module`'s
/// `test/features/start/`.
void main() {
  setUpAll(loadPosFonts);

  final bar = find.byKey(const Key('till-status-bar'));
  final desktop = TargetPlatformVariant.only(TargetPlatform.windows);

  for (final language in ['en', 'ar']) {
    testWidgets('the offline app starts at the business\'s name and one '
        'button; the bar keeps its facts before and after sign-in, in '
        '$language', (tester) async {
      tester.view
        ..physicalSize = const Size(1024, 768)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          ...fakeRepositoryOverrides(appMode: DeploymentMode.offline),
          backOfficeProvider.overrideWithValue(const OfflineBackOffice()),
          branchDatabaseProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);
      container.read(localeProvider.notifier).apply(language);
      container
          .read(terminalProfileProvider.notifier)
          .apply(
            const TerminalProfile(
              branchName: 'Maadi',
              terminalName: 'Counter 1',
            ),
          );
      container.read(setupCompleteProvider.notifier).markComplete();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const XorderPosApp(),
        ),
      );
      await tester.pumpAndSettle();
      final s = container.read(stringsProvider);
      Finder inBar(Finder f) => find.descendant(of: bar, matching: f);
      Finder onStart(Finder f) =>
          find.descendant(of: find.byType(StartScreen), matching: f);

      expect(onStart(find.text('MAHSOUB GRILL')), findsOneWidget);
      expect(find.byKey(const Key('start-sign-in')), findsOneWidget);
      for (final gone in [s.pointOfSale, s.branchCell, s.signInOnlyHelp]) {
        expect(onStart(find.text(gone)), findsNothing, reason: gone);
      }
      expect(onStart(find.byType(Image)), findsNothing);

      void barKeepsItsFacts() {
        expect(inBar(find.byType(BranchServerPill)), findsOneWidget);
        expect(inBar(find.text(s.branchDatabaseReady)), findsOneWidget);
        expect(inBar(find.text('Maadi')), findsOneWidget);
        expect(inBar(find.text('Counter 1')), findsOneWidget);
        expect(inBar(find.text('v$posAppVersion')), findsOneWidget);
        expect(
          inBar(find.byKey(const Key('till-status-brand'))),
          findsOneWidget,
        );
      }

      barKeepsItsFacts();
      container
          .read(signedInStaffProvider.notifier)
          .signIn(
            const PosStaff(
              id: 1,
              name: 'Rana A.',
              username: 'rana',
              role: FakeSessionRepository.cashier,
            ),
          );
      container.read(routerProvider).go(PosRoutes.home);
      await tester.pumpAndSettle();
      barKeepsItsFacts();
      expect(tester.takeException(), isNull);
    }, variant: desktop);
  }
}
