import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/app.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/screens/widgets.dart';
import 'package:xorder_pos_waiter/state.dart';

/// The sign-in screen carries the official XOrder logo, not a drawn stand-in.
void main() {
  for (final mode in WaiterMode.values) {
    testWidgets('sign-in shows the official logo (${mode.name})', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          waiterModeProvider.overrideWithValue(mode),
          connectionStoreProvider.overrideWithValue(_Empty()),
        ],
        child: const WaiterApplication(),
      ));
      await tester.pumpAndSettle();

      final logo = find.descendant(of: find.byType(XorderMark), matching: find.byType(Image));
      expect(logo, findsOneWidget);
      // Decodes it for real: an undeclared or broken asset fails here.
      await tester.runAsync(() => precacheImage(tester.widget<Image>(logo).image, tester.element(logo)));
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('XOrder'), findsOneWidget);
      expect(find.text('X'), findsNothing);
    });
  }

  test("it is the till's own file, byte for byte", () {
    expect(
      File(XorderMark.asset).readAsBytesSync(),
      File('../../packages/shared_module/${XorderMark.asset}').readAsBytesSync(),
    );
  });
}

class _Empty implements ConnectionStore {
  @override
  Future<SavedConnection?> load() async => null;
  @override
  Future<void> save(SavedConnection connection) async {}
  @override
  Future<void> clear() async {}
}
