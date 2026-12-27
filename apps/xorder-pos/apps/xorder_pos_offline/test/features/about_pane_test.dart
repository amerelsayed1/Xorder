import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';
import 'package:shared_module/core/config/app_version.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:xorder_pos_offline/features/admin/presentation/management_about_pane.dart';
import 'package:shared_module/features/settings/about_dialog.dart';

import 'package:xorder_pos_test_support/fonts.dart';
import 'package:xorder_pos_test_support/fakes.dart';

const _owner = PosStaff(
  id: 1,
  name: 'Amer M.',
  username: 'amer',
  role: FakeSessionRepository.owner,
);

Future<void> _pump(
  WidgetTester tester, {
  required Widget body,
  String language = 'en',
}) async {
  tester.view
    ..physicalSize = const Size(1100, 800)
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(overrides: fakeRepositoryOverrides());
  addTearDown(container.dispose);
  container
      .read(terminalProfileProvider.notifier)
      .apply(
        const TerminalProfile(
          branchName: 'Maadi',
          terminalName: 'POS-02',
          terminalId: _id,
        ),
      );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: Locale(language),
        localizationsDelegates: const [
          AppLocalizations(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildPosTheme(),
        home: Scaffold(body: body),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Settings › About XOrder, and the till's About dialog it was lifted from.
void main() {
  const s = EnStrings();

  setUpAll(loadPosFonts);

  testWidgets('the pane leads with the product and the shop; the codes '
      'wait behind Technical details', (tester) async {
    await _pump(tester, body: const ManagementAboutPane(admin: _owner));

    expect(find.byKey(const Key('about-xorder-logo')), findsOneWidget);
    expect(find.text('XOrder POS'), findsOneWidget);
    expect(find.text(s.aboutVersionLine(posAppVersion)), findsOneWidget);
    expect(find.byKey(const Key('about-mode')), findsOneWidget);
    expect(find.text('Maadi'), findsOneWidget);
    expect(find.text('POS-02'), findsOneWidget);
    // Closed by default: a cashier does not see the device id.
    expect(find.text(s.aboutTechnical), findsOneWidget);
    expect(find.text(_id), findsNothing);

    await tester.tap(find.byKey(const Key('about-technical')));
    await tester.pumpAndSettle();
    expect(find.text(_id), findsOneWidget);
    // A pane has nothing to close.
    expect(find.text(s.close), findsNothing);
  });

  testWidgets('the device id copies, and says so', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, body: const ManagementAboutPane(admin: _owner));
    await tester.tap(find.byKey(const Key('about-technical')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('about-copy-id')));
    await tester.pump();
    expect(copied, _id);
    expect(find.text(s.aboutCopied), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    expect(find.text(s.aboutCopied), findsNothing);
    expect(find.byKey(const Key('about-copy-id')), findsOneWidget);
  });

  Future<void> openDialog(WidgetTester tester, {String language = 'en'}) async {
    await _pump(
      tester,
      language: language,
      body: Builder(
        builder: (context) => PosButton(
          key: const Key('open'),
          label: 'open',
          onPressed: () => PosAboutDialog.show(context),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
  }

  testWidgets("the till's dialog: same body, a footer, and three ways out", (
    tester,
  ) async {
    await openDialog(tester);
    expect(find.text(s.aboutVersionLine(posAppVersion)), findsOneWidget);
    expect(find.text('POS-02'), findsOneWidget);
    expect(find.text(s.aboutCopyright(DateTime.now().year)), findsOneWidget);

    await tester.tap(find.text(s.close));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-close')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('in Arabic: Arabic words, codes left to right, nothing '
      'overflows', (tester) async {
    await openDialog(tester, language: 'ar');
    const ar = ArStrings();
    expect(find.text(ar.aboutVersionLine(posAppVersion)), findsOneWidget);
    expect(find.text(ar.aboutTechnical), findsOneWidget);
    expect(find.text(ar.aboutCopyright(DateTime.now().year)), findsOneWidget);
    await tester.tap(find.byKey(const Key('about-technical')));
    await tester.pumpAndSettle();
    final id = tester.widget<SelectableText>(
      find.widgetWithText(SelectableText, _id),
    );
    expect(id.textDirection, TextDirection.ltr);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a small window it scrolls rather than clipping', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(800, 480)
      ..devicePixelRatio = 1.0;
    await openDialog(tester);
    tester.view
      ..physicalSize = const Size(800, 480)
      ..devicePixelRatio = 1.0;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('about-technical')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

const _id = 'e6c0f0a2-0000-4000-8000-000000000001';
