import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/labels.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/setup/application/setup_controller.dart';
import 'package:shared_module/features/setup/domain/setup_state.dart';
import 'package:shared_module/features/setup/presentation/setup_panes.dart';
import 'package:shared_module/features/setup/presentation/setup_wizard.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// pos-replace-till-on-setup, Stage 4: the terminal step offers the branch's
/// tills in service, shows a blocked one with its reason, and asks before a
/// replacement (AC-2, AC-4, AC-6, AC-8).
class _Platform implements ProvisioningRepository {
  final adopted = <int>[];

  @override
  Future<ClaimResult> adoptTerminal({
    required String tenantSlug,
    required String username,
    required String password,
    required int terminalId,
  }) async {
    adopted.add(terminalId);
    return const ClaimResult(code: 'TERMINAL_SHIFT_OPEN', message: 'x');
  }

  @override
  Future<TenantConnection> connect({
    required String tenantSlug,
    required String username,
    required String password,
  }) async => const TenantConnection(tenantName: 'Demo');

  @override
  Future<ClaimResult> registerManually({
    required String tenantSlug,
    required String username,
    required String password,
    required String terminalName,
    required int branchId,
    required String? installId,
  }) async => const ClaimResult(code: 'UNUSED');

  @override
  Future<ClaimResult> claimByCode({
    required String tenantSlug,
    required String code,
  }) async => const ClaimResult(code: 'UNUSED');
}

final _seen = DateTime(2026, 12, 28, 14, 5);

final _free = PosTerminalSummary(
  id: 6,
  name: 'كاشير ١',
  branchId: 1,
  state: 'active',
  lastSeenAt: _seen,
);
const _busy = PosTerminalSummary(
  id: 8,
  name: 'Bar',
  branchId: 1,
  state: 'active',
  shiftOpen: true,
);

void main() {
  Future<(ProviderContainer, _Platform)> pumpTerminalStep(
    WidgetTester tester, {
    String locale = 'en',
  }) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final platform = _Platform();
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(appMode: DeploymentMode.cloud),
        provisioningRepositoryProvider.overrideWithValue(platform),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildPosTheme(),
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: SetupWizard(onFinished: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final controller = container.read(setupProvider.notifier);
    controller.state = container
        .read(setupProvider)
        .copyWith(
          step: SetupStep.terminal,
          deployment: const DeploymentConfig(
            mode: DeploymentMode.cloud,
            tenantSlug: 'demo',
          ),
          connected: true,
          branchId: 1,
          branchLabel: 'Main',
          pulledTerminals: [_free, _busy],
        );
    await tester.pumpAndSettle();
    return (container, platform);
  }

  testWidgets('both tills are listed; the one with a shift open is shown '
      'with its reason and cannot be picked (AC-4)', (tester) async {
    final (container, _) = await pumpTerminalStep(tester);
    const s = EnStrings();

    expect(find.text(s.replaceExistingTill), findsOneWidget);
    expect(find.text('كاشير ١'), findsOneWidget);
    expect(
      find.text(s.tillInServiceSeen(tillLastSeen(_seen)!)),
      findsOneWidget,
    );
    expect(find.text(s.tillBlockedShiftOpen), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('replace-till-8')));
    await tester.pumpAndSettle();
    expect(container.read(setupProvider).adoptTerminalId, isNull);
    // "Add a new till" stays on offer (AC-6).
    expect(find.text(s.aNewTill), findsOneWidget);
  });

  testWidgets('replacing asks first; Cancel claims nothing, Replace claims '
      'that till (AC-2, BR-3)', (tester) async {
    final (container, platform) = await pumpTerminalStep(tester);
    const s = EnStrings();

    await tester.tap(find.byKey(const ValueKey('replace-till-6')));
    await tester.pumpAndSettle();
    expect(container.read(setupProvider).adoptTerminalId, 6);

    await tester.tap(find.text(s.replaceThisTill));
    await tester.pumpAndSettle();
    expect(find.byType(ReplaceTillDialog), findsOneWidget);
    expect(find.text(s.replaceTillTitle('كاشير ١')), findsOneWidget);
    expect(
      find.text(s.replaceTillBody('كاشير ١', tillLastSeen(_seen))),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('replace-till-cancel')));
    await tester.pumpAndSettle();
    expect(platform.adopted, isEmpty);

    await tester.tap(find.text(s.replaceThisTill));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('replace-till-confirm')));
    await tester.pumpAndSettle();
    expect(platform.adopted, [6]);
    // The server's guard, in the wizard's words (BR-5).
    expect(container.read(setupProvider).error, s.refusalTerminalShiftOpen);
  });

  testWidgets('the step and the alert read in Arabic, right to left (AC-8)', (
    tester,
  ) async {
    await pumpTerminalStep(tester, locale: 'ar');
    const s = ArStrings();

    expect(find.text(s.replaceExistingTill), findsOneWidget);
    expect(find.text(s.tillBlockedShiftOpen), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text(s.replaceExistingTill))),
      TextDirection.rtl,
    );

    await tester.tap(find.byKey(const ValueKey('replace-till-6')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.replaceThisTill));
    await tester.pumpAndSettle();
    expect(find.text(s.replaceTillTitle('كاشير ١')), findsOneWidget);
  });

  test('the platform\'s refusal is said in the wizard\'s language', () {
    expect(
      provisioningRefusal(
        const ArStrings(),
        'TERMINAL_SHIFT_OPEN',
        fallback: 'English',
      ),
      const ArStrings().refusalTerminalShiftOpen,
    );
  });

  test('a blocked till says why, unsent sales included', () {
    const unsent = PosTerminalSummary(
      id: 1,
      name: 'X',
      branchId: 1,
      state: 'active',
      pendingCount: 2,
    );
    const s = EnStrings();
    expect(tillInServiceBlurb(s, unsent), s.tillBlockedUnsent(2));
    // Arabic counts agree with the number: one, two, a few, many.
    const ar = ArStrings();
    expect(ar.tillBlockedUnsent(1), startsWith('عملية بيع واحدة'));
    expect(ar.tillBlockedUnsent(2), startsWith('عمليتا بيع'));
    expect(ar.tillBlockedUnsent(5), startsWith('5 عمليات بيع'));
    expect(ar.tillBlockedUnsent(12), startsWith('12 عملية بيع'));
    expect(tillInServiceBlurb(s, _busy), s.tillBlockedShiftOpen);
    expect(
      tillInServiceBlurb(
        s,
        const PosTerminalSummary(
          id: 2,
          name: 'Y',
          branchId: 1,
          state: 'active',
        ),
      ),
      s.tillInServiceNeverSeen,
    );
  });
}
