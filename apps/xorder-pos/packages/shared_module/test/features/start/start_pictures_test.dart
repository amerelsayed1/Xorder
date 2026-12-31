import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:xorder_pos_test_support/fonts.dart';

import 'start_till.dart';

/// Draws the start screen to PNG files for a person to look at. Skipped unless
/// a folder is named, so an ordinary run writes nothing:
///
/// ```
/// flutter test --dart-define=START_PICTURES=/some/folder \
///   test/features/start/start_pictures_test.dart
/// ```
const _folder = String.fromEnvironment('START_PICTURES');

void main() {
  setUpAll(loadPosFonts);

  const longName =
      'مطعم ومشويات محسوب الأصلي Mahsoub Original Grill & Seafood House';

  final scenes = <String, StartTill Function(dynamic logo)>{
    'cloud-ar-dark-1024x768': (logo) => StartTill(
      language: 'ar',
      tenant: 'مشويات محسوب',
      branch: 'المعادي',
      logo: logo,
      queued: 3,
      held: 1,
    ),
    'cloud-en-light-1366x768': (logo) => StartTill(
      brightness: Brightness.light,
      size: const Size(1366, 768),
      logo: logo,
      queued: 3,
    ),
    'offline-ar-light-1920x1080': (logo) => StartTill(
      mode: DeploymentMode.offline,
      language: 'ar',
      tenant: 'مشويات محسوب',
      branch: 'المعادي',
      brightness: Brightness.light,
      size: const Size(1920, 1080),
      logo: logo,
    ),
    'offline-en-dark-no-logo-1024x768': (_) =>
        const StartTill(mode: DeploymentMode.offline),
    'cloud-ar-dark-long-name-1024x768': (logo) => StartTill(
      language: 'ar',
      tenant: longName,
      branch: 'فرع المعادي الجديد Maadi Corniche Street 9 branch',
      logo: logo,
    ),
    for (final language in ['en', 'ar'])
      'cloud-$language-dark-all-warnings-1024x768': (logo) => StartTill(
        language: language,
        tenant: longName,
        logo: logo,
        allWarnings: true,
        queued: 12,
        held: 2,
        online: false,
      ),
  };

  for (final MapEntry(key: name, value: build) in scenes.entries) {
    testWidgets('picture: $name', (tester) async {
      final logo = await logoPng(tester, 800, 440);
      await build(logo).pump(tester);
      // The old screen overflows with every warning up; draw it anyway.
      debugPrint(
        '$name: ${tester.takeException()?.toString().split('\n').first}',
      );
      final bytes = await StartTill.png(tester);
      File('$_folder/$name.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }, skip: _folder == '');
  }
}
