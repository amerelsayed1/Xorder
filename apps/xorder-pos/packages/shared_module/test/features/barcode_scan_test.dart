import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/features/sale/sale_screen.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-113: a barcode scanner is a keyboard that types the code and presses
/// Enter into whatever has focus — on the sale screen, the search box (F2).
/// The scan used to filter the grid to the one product and stop there, so the
/// cashier still had to find and tap it.
const _desktop = Size(1440, 900);

final _water = Product(
  id: 901,
  categoryId: 1,
  nameEn: 'Mineral Water',
  price: const Money(1500),
  barcode: '6221031000017',
);

/// A second code that starts with the first: why the add waits for Enter
/// rather than firing the moment the typed text matches something.
final _waterCase = Product(
  id: 902,
  categoryId: 1,
  nameEn: 'Mineral Water Case',
  price: const Money(16000),
  barcode: '62210310000170',
);

final _catalog = Catalog(
  categories: const [Category(id: 1, nameEn: 'Drinks')],
  products: [_water, _waterCase],
  modifierGroups: const [],
  syncedAt: DateTime(2026),
);

Future<ProviderContainer> _pumpTill(WidgetTester tester) async {
  tester.view
    ..physicalSize = _desktop
    ..devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final container = ProviderContainer(
    overrides: [
      ...fakeRepositoryOverrides(),
      catalogProvider.overrideWith((ref) async => _catalog),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildPosTheme(),
        home: SaleScreen(onLock: () {}, onTables: () {}, onOrders: () {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _scan(WidgetTester tester, String code) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f2);
  await tester.pump();
  await tester.enterText(find.byType(TextField).first, code);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an exact barcode and Enter puts the item on the ticket and '
      'clears the search for the next scan', (tester) async {
    final container = await _pumpTill(tester);

    await _scan(tester, _water.barcode!);

    final ticket = container.read(ticketProvider);
    expect(ticket.lines.map((l) => l.product.id), [_water.id]);
    expect(ticket.lines.single.quantity, 1);
    expect(container.read(posUiProvider).query, isEmpty);
    final field = tester.widget<TextField>(find.byType(TextField).first);
    expect(field.controller!.text, isEmpty);
    expect(field.focusNode!.hasFocus, isTrue,
        reason: 'the next scan types into the same box');

    await _scan(tester, _water.barcode!);
    expect(
      container.read(ticketProvider).lines.fold<int>(0, (n, l) => n + l.quantity),
      2,
      reason: 'a second scan of the same item is a second unit',
    );
  });

  testWidgets('a code that only starts a barcode, or a name, adds nothing '
      'and keeps the search', (tester) async {
    final container = await _pumpTill(tester);

    await _scan(tester, '6221031');
    expect(container.read(ticketProvider).lines, isEmpty);
    expect(container.read(posUiProvider).query, '6221031');

    await _scan(tester, 'Mineral Water');
    expect(container.read(ticketProvider).lines, isEmpty,
        reason: 'Enter on a name is not a scan: two products match it');
  });

  testWidgets('the longer of two codes that share a start adds its own '
      'product, not the shorter one', (tester) async {
    final container = await _pumpTill(tester);

    await _scan(tester, _waterCase.barcode!);

    expect(
      container.read(ticketProvider).lines.map((l) => l.product.id),
      [_waterCase.id],
    );
  });
}
