import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/app/schema_providers.dart';
import 'package:shared_module/data/postgres/migrations.dart';
import 'package:shared_module/features/admin_mode/admin_session.dart';

import '../support/offline_harness.dart';

/// XORD-075, through the real door. A till a build ahead of its database
/// stops on "update the database first" — and the back office's door, which
/// is where a till upgrades its database, must still open over it, by the
/// chord, with something on screen to type into. The first version of the
/// gate covered the router's output and took the Navigator with it, so the
/// door had nowhere to draw.
void main() {
  final desktop = TargetPlatformVariant.only(TargetPlatform.macOS);
  final known = {for (final m in posMigrations) m.version};
  final newest = known.reduce((a, b) => a > b ? a : b);

  testWidgets('a database behind: the chord opens the door, its upgrade lets '
      'the till in', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var applied = known.difference({newest});
    var upgrades = 0;
    final container = ProviderContainer(
      overrides: [
        ...offlineTestOverrides(
          schemaUpgrader: () async {
            upgrades++;
            applied = known;
            return [newest];
          },
        ),
        appliedSchemaVersionsReaderProvider.overrideWithValue(
          () async => applied,
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(localeProvider.notifier).apply('en');
    container.read(setupCompleteProvider.notifier).markComplete();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const XorderPosApp(),
      ),
    );
    await tester.pumpAndSettle();
    String at() => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    expect(at(), PosRoutes.schema);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(at(), PosRoutes.management);
    expect(find.byKey(const Key('admin-username')), findsOneWidget);
    await enterAdminMode(tester);
    expect(upgrades, 1);
    expect(container.read(adminSessionProvider), isNotNull);

    await container
        .read(adminSessionProvider.notifier)
        .end(AdminSessionEnd.exited);
    container.read(routerProvider).go(PosRoutes.start);
    await tester.pumpAndSettle();
    expect(at(), PosRoutes.start);
    expect(find.byKey(const Key('start-sign-in')), findsOneWidget);
  }, variant: desktop);
}
