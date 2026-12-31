import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/sales_sync.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/domain/models/business_logo.dart';
import 'package:shared_module/domain/models/receipt_profile.dart';
import 'package:shared_module/domain/models/sync_outcome.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/domain/services/eta_filing.dart';
import 'package:shared_module/features/licensing/data/licence_service.dart';
import 'package:xorder_pos_test_support/fakes.dart';

/// The whole till on its start screen: the real app, the real router, the
/// window's bar above and the status bar below — so what fits is measured on
/// the room the screen really has.
class StartTill {
  const StartTill({
    this.mode = DeploymentMode.cloud,
    this.language = 'en',
    this.brightness = Brightness.dark,
    this.size = const Size(1024, 768),
    this.tenant = 'Mahsoub Grill',
    this.branch = 'Maadi',
    this.logo,
    this.allWarnings = false,
    this.queued = 0,
    this.held = 0,
    this.online = true,
    this.behindPlatform = false,
  });

  final DeploymentMode mode;
  final String language;
  final Brightness brightness;
  final Size size;
  final String tenant;
  final String branch;
  final Uint8List? logo;

  /// Encryption off on the LAN, till rejected, no licence, filing problem.
  final bool allWarnings;

  final int queued;
  final int held;
  final bool online;
  final bool behindPlatform;

  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final logo = this.logo;
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(appMode: mode),
        if (mode == DeploymentMode.cloud)
          cloudSyncProvider.overrideWithValue(_Platform()),
        // The probe of a healthy branch server; no test database is asked.
        branchDatabaseProvider.overrideWith((ref) async => null),
        sessionProvider.overrideWith(
          (ref) async => PosSession(
            userName: 'Rana A.',
            tenantName: tenant,
            branchName: branch,
            terminalCode: 'T-02',
            shiftReference: 'SHIFT #419',
          ),
        ),
        businessLogoProvider.overrideWith(
          (ref) async => logo == null
              ? null
              : BusinessLogo(
                  bytes: logo,
                  mime: 'image/png',
                  source: LogoSource.local,
                ),
        ),
        pendingSyncCountProvider.overrideWith((ref) async => queued),
        heldSyncCountProvider.overrideWith((ref) async => held),
      ],
    );
    addTearDown(container.dispose);

    final deployment = DeploymentConfig(
      mode: mode,
      baseUrl: mode == DeploymentMode.cloud ? 'https://xorder.io' : null,
      tenantSlug: 'mahsoub',
      databaseHost: allWarnings ? '192.168.1.20' : 'localhost',
      allowInsecureLan: allWarnings,
    );
    container.read(deploymentProvider.notifier).apply(deployment);
    container.read(localeProvider.notifier).apply(language);
    container.read(brightnessProvider.notifier).apply(brightness);
    container
        .read(terminalProfileProvider.notifier)
        .apply(TerminalProfile(branchName: branch, terminalName: 'Counter 1'));
    container.read(setupCompleteProvider.notifier).markComplete();
    container.read(posUiProvider.notifier).setOnline(online);
    container.read(platformBundleBehindProvider.notifier).state =
        behindPlatform;
    if (allWarnings) {
      container.read(terminalRejectedProvider.notifier).state = true;
      container
          .read(etaFilingProblemProvider.notifier)
          .report(
            const ProfileIncomplete([
              ProfileProblem(ProfileField.registrationNumber, 'nine digits'),
            ]),
          );
    } else {
      // The fake licence service sleeps, and a widget test's clock is fake.
      await tester.runAsync(
        () => container
            .read(licenceServiceProvider)
            .activate(deployment: deployment, key: 'XORD-GOOD-1'),
      );
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const RepaintBoundary(key: _picture, child: XorderPosApp()),
      ),
    );
    await tester.pumpAndSettle();
    await settleImages(tester);
    return container;
  }

  static const _picture = Key('start-till-picture');

  /// The window as PNG bytes.
  static Future<Uint8List> png(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_picture),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }
}

/// Lets pictures decode, which needs the real clock.
Future<void> settleImages(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pumpAndSettle();
  }
}

/// A [width] × [height] logo with a transparent ground.
Future<Uint8List> logoPng(WidgetTester tester, int width, int height) async =>
    (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final w = width.toDouble();
      final h = height.toDouble();
      canvas
        ..drawOval(
          Rect.fromLTWH(0, 0, w, h),
          Paint()..color = const Color(0xFF2E9E6B),
        )
        ..drawRect(
          Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: w * .4,
            height: h * .3,
          ),
          Paint()..color = const Color(0xFFFFFFFF),
        );
      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }))!;

class _Platform implements SalesSync {
  @override
  void kick() {}
  @override
  void nudge({DateTime Function() now = DateTime.now}) {}
  @override
  bool get nudgePending => false;
  @override
  Duration? get sinceLastPass => Duration.zero;
  @override
  Future<SyncOutcome> run() => throw UnimplementedError();
  @override
  Future<DateTime?> lastSyncedAt() async => null;
  @override
  void dispose() {}
}
