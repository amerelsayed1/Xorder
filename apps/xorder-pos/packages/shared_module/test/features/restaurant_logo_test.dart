import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/domain/models/business_logo.dart';
import 'package:shared_module/features/branding/restaurant_logo.dart';

/// Owner, 27 Dec 2026: the order-type screen shows the business's logo when
/// it has one and its name when not — never both, never a broken image, and
/// never XOrder's mark in its place.
void main() {
  // A real 1×1 PNG, so the decoder has something it can draw.
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  Future<void> pump(
    WidgetTester tester,
    Future<BusinessLogo?> Function() logo,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [businessLogoProvider.overrideWith((ref) => logo())],
        child: const MaterialApp(
          home: Scaffold(
            body: Center(
              child: RestaurantLogo(
                name: 'ELMENZLAWY',
                nameStyle: TextStyle(fontSize: 28),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  BusinessLogo logo(Uint8List bytes) => BusinessLogo(
    bytes: bytes,
    mime: 'image/png',
    source: LogoSource.platform,
  );

  final image = find.byKey(const Key('restaurant-logo-image'));
  final name = find.text('ELMENZLAWY');

  testWidgets('with a logo: the logo alone, inside 220 × 140', (tester) async {
    await pump(tester, () async => logo(png));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(image, findsOneWidget);
    expect(name, findsNothing);
    final size = tester.getSize(image);
    expect(size.width, lessThanOrEqualTo(220));
    expect(size.height, lessThanOrEqualTo(140));
    expect(tester.widget<Image>(image).fit, BoxFit.contain);
  });

  testWidgets('without a logo: the name', (tester) async {
    await pump(tester, () async => null);
    expect(name, findsOneWidget);
    expect(image, findsNothing);
  });

  testWidgets('a logo that will not decode falls back to the name', (
    tester,
  ) async {
    await pump(tester, () async => logo(Uint8List.fromList([1, 2, 3, 4])));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(name, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a read that fails is the name too', (tester) async {
    await pump(tester, () async => throw StateError('no database'));
    expect(name, findsOneWidget);
  });
}
