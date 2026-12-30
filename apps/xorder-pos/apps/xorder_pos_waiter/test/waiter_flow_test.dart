import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xorder_pos_waiter/app.dart';
import 'package:xorder_pos_waiter/mode.dart';
import 'package:xorder_pos_waiter/state.dart';
import 'package:xorder_pos_waiter/screens/check_screen.dart';
import 'package:xorder_pos_waiter/screens/widgets.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

/// The handheld end to end against a fake till (waiter-app, WA1; sign-in
/// WA3): sign in with address, name and PIN, open a table, add, send — at a
/// phone's size and a tablet's, in Arabic (the default) and English. And the
/// cloud flavor's door, against the same fake standing in for xorder.io.
void main() {
  late _FakeTill till;
  late _MemoryConnection store;

  setUp(() {
    till = _FakeTill();
    store = _MemoryConnection();
  });

  Future<void> boot(WidgetTester tester, {WaiterMode mode = WaiterMode.offline, Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        waiterModeProvider.overrideWithValue(mode),
        connectionStoreProvider.overrideWithValue(store),
        clientFactoryProvider.overrideWithValue((mode, target, token, pin) => till.client(mode, target, token, pin)),
      ],
      child: const WaiterApplication(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, {String? target, String? username, String pin = '1111'}) async {
    if (target != null) await tester.enterText(find.byKey(const Key('target')), target);
    if (username != null) await tester.enterText(find.byKey(const Key('username')), username);
    await tester.enterText(find.byKey(const Key('pin')), pin);
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pumpAndSettle();
  }

  testWidgets('address, name and PIN; a table, an item and a round — on a phone, in Arabic', (tester) async {
    await boot(tester);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('عنوان الجهاز'), findsOneWidget, reason: 'the offline flavor asks for the till');
    expect(find.text('English'), findsNothing, reason: 'the app bar carries no language switch');

    await signIn(tester, target: '10.0.0.5', username: 'mona');
    expect(till.lastUri!.port, defaultWaiterPort, reason: 'a bare address gets the default port');
    expect(till.registeredAs, defaultDeviceName('mona'), reason: 'the first sign-in registers the phone under the name');
    expect(store.saved!.deviceToken, 'device-token');
    expect(store.saved!.username, 'mona');
    expect(store.saved!.serverName, 'Main till');
    expect(find.text('الطاولات'), findsOneWidget);
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('English'), findsNothing, reason: 'nor does the floor');

    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
    expect(find.text('شاي'), findsOneWidget, reason: 'the menu in Arabic');

    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(till.ops.single, isA<WaiterAdd>());

    await tester.tap(find.byKey(const Key('check-tab')));
    await tester.pumpAndSettle();
    expect(find.text('لم يُرسل'), findsOneWidget, reason: 'the new line is marked unsent');
    expect(find.text(moneyText(const WaiterCurrency('EGP', 2), 3000, arabic: true)), findsWidgets, reason: "the till's price, in Arabic");

    await tester.tap(find.byKey(const Key('send')));
    await tester.pumpAndSettle();
    expect(till.ops.last, isA<WaiterSendRound>());
    expect(find.text('الجولة 1'), findsOneWidget);
  });

  testWidgets('no shift open: the start screen, then the floor once it is started', (tester) async {
    till.shift = null;
    await boot(tester);
    await signIn(tester, target: '10.0.0.5', username: 'mona');
    expect(find.text('ابدأ ورديتك'), findsOneWidget, reason: 'tables wait for the shift');
    expect(find.text('T1'), findsNothing);

    await tester.tap(find.byKey(const Key('shift-start')));
    await tester.pumpAndSettle();
    expect(till.shift, isNotNull);
    expect(find.text('الطاولات'), findsOneWidget);
    expect(find.text('T1'), findsOneWidget);
    expect(find.textContaining('في الوردية منذ'), findsOneWidget);
  });

  testWidgets('finishing the shift asks first, records it, and closes the floor', (tester) async {
    await boot(tester);
    await signIn(tester, target: '10.0.0.5', username: 'mona');
    toEnglish(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('On shift since'), findsOneWidget);
    expect(find.textContaining('2h 05m'), findsOneWidget, reason: 'how long so far');

    await tester.tap(find.byKey(const Key('shift-finish')));
    await tester.pumpAndSettle();
    expect(find.text('Finish your shift?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(till.shift, isNotNull, reason: 'cancel finishes nothing');

    await tester.tap(find.byKey(const Key('shift-finish')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shift-finish-confirm')));
    await tester.pumpAndSettle();
    expect(till.shift, isNull);
    expect(till.finished, hasLength(1));
    expect(find.textContaining('Shift finished: 2h 05m'), findsOneWidget);
    expect(find.text('Start your shift'), findsOneWidget);
  });

  testWidgets('a shift finished on another handheld sends this one back to the start screen', (tester) async {
    await boot(tester);
    await signIn(tester, target: '10.0.0.5', username: 'mona');
    expect(find.text('T1'), findsOneWidget);
    till.shift = null;
    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
    expect(find.text('ابدأ ورديتك'), findsOneWidget);
  });

  // POS-BE-038 (dine-in-order-review-flag).
  testWidgets('a flagged diner round: marked on the floor, explained on the check, cleared by Checked', (tester) async {
    till.lines = [
      const WaiterLine(key: 'tea', name: WaiterName('Tea', 'شاي'), quantity: 1, totalMinor: 3000,
          stage: WaiterLineStage.sent, round: 1),
    ];
    till.version = 2;
    till.roundsToCheck = [const WaiterRoundToCheck(round: 1, reasons: ['off_network', 'no_phone'])];
    await boot(tester);
    toEnglish(tester);
    await tester.pumpAndSettle();
    await signIn(tester, target: '10.0.0.5', username: 'mona');

    expect(find.byKey(const Key('table-needs-check-1')), findsOneWidget);
    expect(find.byKey(const Key('table-needs-check-2')), findsNothing);

    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
    if (find.byKey(const Key('round-to-check-1')).evaluate().isEmpty) {
      // On a phone the check is the second tab.
      await tester.tap(find.byKey(const Key('check-tab')));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('round-to-check-1')), findsOneWidget);
    expect(find.text('Not on the restaurant Wi-Fi'), findsOneWidget);
    expect(find.text('No phone number given'), findsOneWidget);

    await tester.tap(find.byKey(const Key('round-checked-1')));
    await tester.pumpAndSettle();

    expect(till.checkedRounds, [(1, 1)]);
    expect(find.byKey(const Key('round-to-check-1')), findsNothing);
  });

  testWidgets('in Arabic the flag reads in Arabic', (tester) async {
    till.roundsToCheck = [const WaiterRoundToCheck(round: 2, reasons: ['new_customer'])];
    await boot(tester, size: const Size(1280, 800));
    await signIn(tester, target: '10.0.0.5', username: 'mona');
    expect(find.descendant(of: find.byKey(const Key('table-needs-check-1')), matching: find.text('تحقق')), findsOneWidget);

    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
    expect(find.text('يحتاج إلى تحقق · الجولة 2'), findsOneWidget);
    expect(find.text('أول زيارة بهذا الرقم'), findsOneWidget);
    expect(find.text('تم التحقق'), findsOneWidget);
  });

  testWidgets('a picked item is marked selected in the menu, with how many are on the check', (tester) async {
    await boot(tester);
    await signIn(tester, target: '10.0.0.5', username: 'mona');
    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('product-11-count')), findsNothing, reason: 'nothing is picked yet');

    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('product-11-count')), matching: find.text('1×')), findsOneWidget);
    expect(find.byKey(const Key('product-10-count')), findsNothing, reason: 'only the picked item is marked');

    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('product-11-count')), matching: find.text('2×')), findsOneWidget,
        reason: 'the count follows the check');

    // Sending keeps the mark: the item is still on this table's check.
    await tester.tap(find.byKey(const Key('check-tab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('send')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المنيو'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('product-11-count')), findsOneWidget);
  });

  testWidgets('a remembered till and name need only the PIN; the same device signs in again', (tester) async {
    store.saved = const SavedConnection(target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till');
    await boot(tester);
    toEnglish(tester);
    await tester.pumpAndSettle();
    expect(find.text('Main till'), findsOneWidget, reason: 'the door says where it signs in');
    expect(tester.widget<TextField>(find.byKey(const Key('target'))).controller!.text, '10.0.0.5:8787');
    expect(tester.widget<TextField>(find.byKey(const Key('username'))).controller!.text, 'mona');

    await signIn(tester);
    expect(find.text('Tables'), findsOneWidget);
    expect(till.registeredAs, isNull, reason: 'a known device is not registered again');
    expect(till.signInTokens.single, 'device-token');
  });

  testWidgets('an item with options opens the options sheet; required ones are required', (tester) async {
    store.saved = const SavedConnection(target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till');
    await boot(tester, size: const Size(800, 1280));
    toEnglish(tester);
    await tester.pumpAndSettle();
    await signIn(tester);

    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
    // Tablet: the check is beside the menu, no tabs.
    expect(find.byKey(const Key('check-tab')), findsNothing);
    expect(find.byKey(const Key('send')), findsOneWidget);

    await tester.tap(find.byKey(const Key('product-10')));
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('add-item'));
    expect(tester.widget<FilledButton>(add).onPressed, isNull, reason: 'the heat level is required');

    await tester.tap(find.byKey(const Key('option-50')));
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    final op = till.ops.single as WaiterAdd;
    expect(op.productId, 10);
    expect(op.modifierIds, [50]);
    expect(find.text('Kofta'), findsWidgets);
  });

  testWidgets('a table changed on another device shows the latest check and says so', (tester) async {
    store.saved = const SavedConnection(target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till');
    await boot(tester, size: const Size(800, 1280));
    toEnglish(tester);
    await tester.pumpAndSettle();
    await signIn(tester);
    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();

    till.conflictNext = true;
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    expect(find.textContaining('changed on another device'), findsOneWidget);
    expect(find.text('ROUND 1'), findsOneWidget, reason: "the other device's sent tea is shown, under its round's header");
  });

  // XORD-112: a second tap while the first add is on its way.
  Future<void> toTableOne(WidgetTester tester) async {
    store.saved = const SavedConnection(target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till');
    await boot(tester, size: const Size(800, 1280));
    toEnglish(tester);
    await tester.pumpAndSettle();
    await signIn(tester);
    await tester.tap(find.byKey(const Key('table-1')));
    await tester.pumpAndSettle();
  }

  testWidgets('a second tap while an add is on its way is queued, shown at once, and added after it', (tester) async {
    await toTableOne(tester);

    final gate = till.gate = Completer<void>();
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pump();
    expect(till.inFlight, 1, reason: 'the first tea is on its way to the till');

    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pump();
    expect(find.descendant(of: find.byKey(const Key('product-11-count')), matching: find.text('2×')), findsOneWidget,
        reason: 'the second tap is answered on the tile straight away');

    till.gate = null;
    gate.complete();
    await tester.pumpAndSettle();

    expect(till.ops.whereType<WaiterAdd>().length, 2, reason: 'both teas reached the till');
    expect(till.lines.length, 2);
    expect(find.descendant(of: find.byKey(const Key('product-11-count')), matching: find.text('2×')), findsOneWidget);
    expect(find.textContaining('changed on another device'), findsNothing,
        reason: 'the queued add was sent against the version the first one returned');
  });

  testWidgets('when the add ahead fails, the queued taps are not sent and the waiter is told how many', (tester) async {
    await toTableOne(tester);

    final gate = till.gate = Completer<void>();
    till.conflictNext = true;
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pump();

    till.gate = null;
    gate.complete();
    await tester.pumpAndSettle();

    expect(till.ops.whereType<WaiterAdd>(), isEmpty, reason: 'nothing was added behind the conflict');
    expect(find.textContaining('changed on another device'), findsOneWidget);
    expect(find.textContaining('2 items you tapped were not added'), findsOneWidget);
  });

  // XORD-161: a note, quantity, removal or guest count saved while another
  // change is on its way. It used to be dropped without a word.
  group('a change saved while another is on its way', () {
    late Completer<void> gate;

    /// Table one with a tea on it, and a second tea stuck on its way.
    Future<void> teaOnItsWay(WidgetTester tester) async {
      await toTableOne(tester);
      await tester.tap(find.byKey(const Key('product-11')));
      await tester.pumpAndSettle();
      gate = till.gate = Completer<void>();
      await tester.tap(find.byKey(const Key('product-11')));
      await tester.pump();
    }

    // The request on its way spins the send button, so nothing ever settles.
    Future<void> frames(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> openTea(WidgetTester tester) async {
      await tester.tap(find.text('1×').last);
      await frames(tester);
    }

    Future<void> note(WidgetTester tester, String text) async {
      await openTea(tester);
      await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), text);
      await tester.tap(find.byKey(const Key('save-line')));
      await frames(tester);
    }

    Future<void> answer(WidgetTester tester) async {
      till.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
    }

    testWidgets('a note waits its turn, says so on the line, and reaches the till', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      expect(find.text('Saving…'), findsOneWidget);

      // The line still shows the old text, so it is not opened on it again.
      await openTea(tester);
      expect(find.byType(BottomSheet), findsNothing);

      await answer(tester);
      expect(till.lines.first.note, 'NO NUTS');
      expect(till.lines, hasLength(2), reason: 'and the tea ahead of it');
      expect(find.text('“NO NUTS”'), findsOneWidget);
      expect(find.text('Saving…'), findsNothing);
      expect(find.byKey(const Key('not-saved')), findsNothing);
    });

    testWidgets('a round is not sent ahead of a note that is still waiting', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      await tester.tap(find.byKey(const Key('send')), warnIfMissed: false);
      await tester.pump();
      await answer(tester);
      expect(till.ops.whereType<WaiterSendRound>(), isEmpty);

      await tester.tap(find.byKey(const Key('send')));
      await tester.pumpAndSettle();
      expect(till.ops.last, isA<WaiterSendRound>());
    });

    testWidgets('so do a removal and the guest count', (tester) async {
      await toTableOne(tester);
      await tester.tap(find.byKey(const Key('product-11')));
      await tester.pumpAndSettle();
      // Opened before the change ahead is sent, saved while it is out.
      await tester.tap(find.byIcon(Icons.people_outline));
      await tester.pumpAndSettle();
      gate = till.gate = Completer<void>();
      await tester.tap(find.byKey(const Key('qty-minus')));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await frames(tester);
      expect(till.inFlight, 1, reason: 'the guest count is on its way');
      await openTea(tester);
      await tester.tap(find.byKey(const Key('remove-line')));
      await frames(tester);

      await answer(tester);
      expect(till.guests, 3);
      expect(till.lines, isEmpty);
    });

    testWidgets('the quantity saved is the quantity on the check, whatever landed in between', (tester) async {
      await teaOnItsWay(tester);
      await openTea(tester);
      await tester.tap(find.byKey(const Key('qty-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('qty-plus')));
      await tester.pump();
      expect(find.text('3'), findsOneWidget);
      // The till merges the tea ahead into this line: it holds two by now.
      till.mergeAdds = true;
      await tester.tap(find.byKey(const Key('save-line')));
      await frames(tester);
      await answer(tester);
      expect(till.lines.single.quantity, 3);
    });

    testWidgets('refused behind a table changed elsewhere: the note is named and waits for OK', (tester) async {
      await teaOnItsWay(tester);
      till.conflictNext = true;
      await note(tester, 'NO NUTS');
      await answer(tester);

      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text('Note: NO NUTS'), findsOneWidget);
      expect(find.textContaining('changed on another device'), findsOneWidget);
      expect(find.text('1 item you tapped was not added.'), findsOneWidget);
      await tester.pump(const Duration(minutes: 1));
      expect(find.byKey(const Key('not-saved')), findsOneWidget, reason: 'it does not fade');
      await tester.tap(find.byKey(const Key('not-saved-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('not-saved')), findsNothing);
      expect(find.text('Saving…'), findsNothing);
    });

    testWidgets('no answer at all: it says maybe, because the till may have it', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      till.failNext = const WaiterLinkUnreachable();
      await answer(tester);
      expect(find.text('Maybe not saved'), findsOneWidget);
      expect(find.text('Note: NO NUTS'), findsOneWidget);
      expect(find.text('Refresh the check and look before you do it again.'), findsOneWidget);
    });

    testWidgets('Back waits for it, then closes the table', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      await tester.tap(find.byType(BackButton));
      await frames(tester);
      expect(find.byType(CheckScreen), findsOneWidget);
      expect(find.textContaining('then closing the table'), findsOneWidget);

      await answer(tester);
      expect(find.byType(CheckScreen), findsNothing);
      expect(find.text('Tables'), findsOneWidget);
      expect(till.lines.first.note, 'NO NUTS');
    });

    testWidgets('Back, then it fails: the table stays and says what was lost', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      await tester.tap(find.byType(BackButton));
      await frames(tester);
      till.failNext = const WaiterLinkUnreachable();
      await answer(tester);
      expect(find.byType(CheckScreen), findsOneWidget);
      expect(find.text('Note: NO NUTS'), findsOneWidget);
      await tester.tap(find.byKey(const Key('not-saved-ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(CheckScreen), findsNothing, reason: 'nothing is waiting any more');
    });

    testWidgets('the shift ended meanwhile: what was lost is said before the table closes', (tester) async {
      await teaOnItsWay(tester);
      await note(tester, 'NO NUTS');
      till.failNext = const WaiterLinkFailure(WaiterError.shiftRequired, 403);
      await answer(tester);
      expect(find.text('Note: NO NUTS'), findsOneWidget);
      await tester.tap(find.byKey(const Key('not-saved-ok')));
      await tester.pumpAndSettle();
      expect(find.text('Start your shift'), findsOneWidget);
    });

    testWidgets('in Arabic', (tester) async {
      await teaOnItsWay(tester);
      toEnglish(tester); // and back
      await tester.pump();
      await note(tester, 'بدون مكسرات');
      expect(find.text('جارٍ الحفظ…'), findsOneWidget);
      till.conflictNext = true;
      await answer(tester);
      expect(find.text('لم يُحفظ'), findsOneWidget);
      expect(find.text('ملاحظة: بدون مكسرات'), findsOneWidget);
    });
  });

  testWidgets('a note the till refuses is named even with nothing else on its way', (tester) async {
    await toTableOne(tester);
    await tester.tap(find.byKey(const Key('product-11')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1×').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)), 'NO NUTS');
    // Sent from another device while the sheet was open.
    till.failNext = const WaiterLinkFailure(WaiterError.refused, 422, detail: 'line_sent');
    await tester.tap(find.byKey(const Key('save-line')));
    await tester.pumpAndSettle();
    expect(find.text('Not saved'), findsOneWidget);
    expect(find.text('Note: NO NUTS'), findsOneWidget);
    expect(find.textContaining('already sent'), findsOneWidget);
  });

  testWidgets('a wrong PIN is worded; a revoked phone is told, then registers itself again', (tester) async {
    store.saved = const SavedConnection(target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till');
    await boot(tester);
    toEnglish(tester);
    await tester.pumpAndSettle();

    await signIn(tester, pin: '9999');
    expect(find.text('Wrong name or PIN.'), findsOneWidget);

    till.revoked = true;
    await signIn(tester);
    expect(find.textContaining('removed on the till'), findsOneWidget);
    expect(store.saved!.deviceToken, isNull, reason: 'the dead token is forgotten; the till and name are kept');
    expect(store.saved!.target, '10.0.0.5:8787');

    till.revoked = false;
    await signIn(tester);
    expect(find.text('Tables'), findsOneWidget);
    expect(till.registeredAs, defaultDeviceName('mona'), reason: 'signed in afresh as a new device');
    expect(store.saved!.deviceToken, 'device-token');
  });

  testWidgets('the first sign-in to a till shows its fingerprint to compare; confirming pins it', (tester) async {
    till.certificateSha256 = 'ab12' * 16;
    await boot(tester);
    toEnglish(tester);
    await tester.pumpAndSettle();

    await signIn(tester, target: '10.0.0.5', username: 'mona');
    expect(find.text('Is this the till?'), findsOneWidget);
    expect(find.text(('AB:12:' * 16).substring(0, 95)), findsOneWidget, reason: 'the fingerprint as the till prints it');
    expect(find.text('Valid until 2029-02-11'), findsOneWidget);
    expect(till.signInTokens, isEmpty, reason: 'no name or PIN left the phone before the till was confirmed');

    await tester.tap(find.byKey(const Key('certificate-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsWidgets, reason: 'cancelled: still at the door, nothing pinned');
    expect(store.saved?.pinnedSha256, isNull);

    await signIn(tester, target: '10.0.0.5', username: 'mona');
    await tester.tap(find.byKey(const Key('certificate-match')));
    await tester.pumpAndSettle();
    expect(find.text('Tables'), findsOneWidget);
    expect(store.saved!.pinnedSha256, 'ab12' * 16);
    expect(till.lastPin, 'ab12' * 16, reason: 'the client that signed in was made with the pin');
  });

  testWidgets('a till answering with a different certificate is refused, not re-asked', (tester) async {
    till.certificateSha256 = 'ab12' * 16;
    store.saved = SavedConnection(
      target: '10.0.0.5:8787', username: 'mona', deviceToken: 'device-token', serverName: 'Main till',
      pinnedSha256: 'ff00' * 16,
    );
    await boot(tester);
    toEnglish(tester);
    await tester.pumpAndSettle();

    await signIn(tester);
    expect(find.text('Is this the till?'), findsNothing);
    expect(find.textContaining('different certificate'), findsOneWidget);
    expect(store.saved!.pinnedSha256, 'ff00' * 16, reason: 'the old pin stays; only Forget clears it');
  });

  testWidgets('the cloud flavor never asks about a certificate', (tester) async {
    till.certificateSha256 = 'ab12' * 16;
    await boot(tester, mode: WaiterMode.cloud);
    toEnglish(tester);
    await tester.pumpAndSettle();
    await signIn(tester, target: 'demo', username: 'mona');
    expect(find.text('Is this the till?'), findsNothing);
    expect(find.text('The secure connection to xorder.io could not be verified.'), findsOneWidget);
  });

  testWidgets('the cloud flavor signs in with the restaurant, a name and a PIN', (tester) async {
    await boot(tester, mode: WaiterMode.cloud);
    toEnglish(tester);
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing, reason: 'the sign-in card is the whole screen');
    expect(find.text('Restaurant'), findsOneWidget);
    expect(find.text('.xorder.io'), findsOneWidget, reason: 'the address reads demo.xorder.io');

    await signIn(tester, target: 'Demo', username: 'mona');
    expect(till.lastMode, WaiterMode.cloud);
    expect(till.lastTarget, 'Demo');
    expect(find.text('Tables'), findsOneWidget);
    expect(store.saved!.target, 'Demo');
  });

  test('both flavors reach their server over https; only the offline one carries a pin', () {
    final cloud = defaultClientFactory(WaiterMode.cloud, 'Demo', null, null) as WaiterLinkClient;
    expect(cloud.baseUri.toString(), 'https://xorder.io/api/pos/waiter/demo');
    expect(cloud.pinnedSha256, isNull);
    final offline = defaultClientFactory(WaiterMode.offline, '10.0.0.5', 'tok', 'abc') as WaiterLinkClient;
    expect(offline.baseUri.toString(), 'https://10.0.0.5:8787');
    expect(offline.deviceToken, 'tok');
    expect(offline.pinnedSha256, 'abc');
  });
}

// ---------------------------------------------------------------------------

class _MemoryConnection implements ConnectionStore {
  SavedConnection? saved;
  @override
  Future<SavedConnection?> load() async => saved;
  @override
  Future<void> save(SavedConnection connection) async => saved = connection;
  @override
  Future<void> clear() async => saved = null;
}

const _egp = WaiterCurrency('EGP', 2);

class _FakeTill {
  String? registeredAs;
  Uri? lastUri;
  WaiterMode? lastMode;
  String? lastTarget;
  bool revoked = false;
  bool conflictNext = false;

  /// The next change is answered with this instead (XORD-161).
  WaiterLinkFailure? failNext;
  int? guests;

  /// Whether an added item joins the line already there, as the till does.
  bool mergeAdds = false;
  final ops = <WaiterOp>[];
  final signInTokens = <String?>[];
  var lines = <WaiterLine>[];
  int? version;

  /// POS-BE-038: diner rounds flagged "needs a check", and what was cleared.
  var roundsToCheck = <WaiterRoundToCheck>[];
  final checkedRounds = <(int, int)>[];

  /// The waiter's open shift; most tests start on shift.
  WaiterShift? shift = WaiterShift(id: 1, startedAt: DateTime.now().subtract(const Duration(hours: 2, minutes: 5)));
  var shiftIds = 1;
  final finished = <WaiterShift>[];

  /// The till's certificate; null for a fake that offers no TLS.
  String? certificateSha256;
  String? lastPin;

  /// Held open by a test to keep an `apply` on its way (XORD-112).
  Completer<void>? gate;

  /// Requests the till has been sent and not yet answered.
  int inFlight = 0;

  WaiterClient client(WaiterMode mode, String target, String? token, String? pin) {
    lastMode = mode;
    lastTarget = target;
    lastPin = pin;
    lastUri = mode == WaiterMode.offline ? WaiterLinkClient.addressToUri(target) : null;
    return _FakeClient(this, token, pin);
  }

  final menu = const WaiterMenu(
    currency: _egp,
    categories: [WaiterCategory(id: 1, name: WaiterName('Mains', 'رئيسي'))],
    products: [
      WaiterProduct(id: 10, categoryId: 1, name: WaiterName('Kofta', 'كفتة'), priceMinor: 10000, groupIds: [5]),
      WaiterProduct(id: 11, categoryId: 1, name: WaiterName('Tea', 'شاي'), priceMinor: 3000),
    ],
    groups: [
      WaiterModifierGroup(
        id: 5,
        name: WaiterName('Heat', 'الحرارة'),
        minSelect: 1,
        modifiers: [
          WaiterModifier(id: 50, name: WaiterName('Spicy', 'حار'), deltaMinor: 500),
          WaiterModifier(id: 51, name: WaiterName('Mild', 'عادي'), deltaMinor: 0),
        ],
      ),
    ],
  );

  WaiterCheck get check => WaiterCheck(
    tableId: 1,
    tableLabel: 'T1',
    currency: _egp,
    version: version,
    guests: guests,
    lines: lines,
    subtotalMinor: lines.fold(0, (s, l) => s + l.totalMinor),
    totalMinor: lines.fold(0, (s, l) => s + l.totalMinor),
    roundsSent: lines.any((l) => l.round != null) ? 1 : 0,
    roundsToCheck: roundsToCheck,
  );

  static WaiterLine _line(WaiterLine l, {String? note, int? quantity}) => WaiterLine(
    key: l.key, name: l.name, quantity: quantity ?? l.quantity, totalMinor: l.totalMinor, note: note, productId: l.productId);

  void _edit(String key, WaiterLine? Function(WaiterLine) change) {
    if (!lines.any((l) => l.key == key && l.isDraft)) {
      throw const WaiterLinkFailure(WaiterError.refused, 422, detail: 'line_sent');
    }
    lines = [for (final l in lines) ?(l.key == key ? change(l) : l)];
  }

  WaiterCheck apply(List<WaiterOp> applied) {
    if (failNext case final e?) {
      failNext = null;
      throw e;
    }
    if (conflictNext) {
      conflictNext = false;
      lines = [
        const WaiterLine(key: 'tea', name: WaiterName('Tea', 'شاي'), quantity: 1, totalMinor: 3000,
            stage: WaiterLineStage.sent, round: 1),
      ];
      version = (version ?? 0) + 1;
      throw WaiterCheckChanged(check);
    }
    for (final op in applied) {
      ops.add(op);
      switch (op) {
        case WaiterAdd():
          final p = menu.products.firstWhere((p) => p.id == op.productId);
          if (mergeAdds && lines.isNotEmpty) {
            _edit(lines.first.key, (l) => _line(l, note: l.note, quantity: l.quantity + op.quantity));
            continue;
          }
          lines = [
            ...lines,
            WaiterLine(key: 'k${lines.length}', name: p.name, quantity: op.quantity, totalMinor: p.priceMinor * op.quantity,
                productId: p.id),
          ];
        case WaiterSendRound():
          lines = [
            for (final l in lines)
              l.isDraft
                  ? WaiterLine(key: l.key, name: l.name, quantity: l.quantity, totalMinor: l.totalMinor,
                      stage: WaiterLineStage.sent, round: 1, productId: l.productId)
                  : l,
          ];
        case WaiterSetNote():
          _edit(op.lineKey, (l) => _line(l, note: op.note.isEmpty ? null : op.note));
        case WaiterChangeQuantity():
          _edit(op.lineKey, (l) => _line(l, note: l.note, quantity: l.quantity + op.delta));
        case WaiterRemoveLine():
          _edit(op.lineKey, (_) => null);
        case WaiterSetGuests():
          guests = op.guests;
      }
    }
    version = (version ?? 0) + 1;
    return check;
  }
}

class _FakeClient implements WaiterClient {
  _FakeClient(this.till, this.deviceToken, this.pinnedSha256);

  final _FakeTill till;
  @override
  String? deviceToken;
  final String? pinnedSha256;

  void _guard() {
    if (till.revoked && deviceToken != null) throw const WaiterLinkFailure(WaiterError.revoked, 401);
  }

  /// What a real client does at the handshake (WA4): a till with a
  /// certificate is refused unless this phone pinned exactly it.
  void _handshake() {
    final cert = till.certificateSha256;
    if (cert == null) return;
    if (pinnedSha256 == cert) return;
    throw WaiterLinkUntrustedCertificate(
      WaiterCertificate(sha256: cert, notAfter: DateTime.utc(2029, 2, 11)),
      pinned: pinnedSha256 != null,
    );
  }

  @override
  Future<String> hello() async {
    _handshake();
    return 'Main till';
  }

  @override
  Future<WaiterSession> signIn({required String username, required String pin, required String deviceName}) async {
    _handshake();
    _guard();
    till.signInTokens.add(deviceToken);
    if (username != 'mona' || pin != '1111') throw const WaiterLinkFailure(WaiterError.wrongPin, 403);
    String? issued;
    if (deviceToken == null) {
      till.registeredAs = deviceName;
      issued = deviceToken = 'device-token';
    }
    return WaiterSession(
      token: 's',
      staff: const WaiterStaff(id: 1, name: 'Mona', capabilities: {'pos.operate'}),
      deviceToken: issued,
      shift: till.shift,
    );
  }

  void _onShift() {
    if (till.shift == null) throw const WaiterLinkFailure(WaiterError.shiftRequired, 403);
  }

  @override
  Future<WaiterShift?> shift() async => till.shift;

  @override
  Future<WaiterShift> startShift() async => till.shift ??= WaiterShift(id: ++till.shiftIds, startedAt: DateTime.now());

  @override
  Future<WaiterShift> finishShift() async {
    final open = till.shift;
    if (open == null) throw const WaiterLinkFailure(WaiterError.noOpenShift, 409);
    till.shift = null;
    till.finished.add(open);
    return WaiterShift(id: open.id, startedAt: open.startedAt, endedAt: DateTime.now());
  }

  @override
  Future<void> signOut() async {}

  @override
  Future<WaiterMenu> menu() async => till.menu;

  @override
  Future<WaiterFloor> floor() async {
    _guard();
    _onShift();
    return WaiterFloor(currency: _egp, tables: [
      WaiterTable(id: 1, label: 'T1', seats: 4, roundsToCheck: till.roundsToCheck.length),
      WaiterTable(id: 2, label: 'T2', seats: 2),
    ]);
  }

  @override
  Future<WaiterCheck> check(int tableId) async {
    _onShift();
    return till.check;
  }

  @override
  Future<WaiterCheck> apply({required int tableId, required int? version, required List<WaiterOp> ops}) async {
    _onShift();
    till.inFlight++;
    try {
      if (till.gate case final gate?) await gate.future;
      // The till's own rule (XORD-044): a change made against a version that
      // is not the current one is refused with the current check.
      if (!till.conflictNext && version != till.version) throw WaiterCheckChanged(till.check);
      return till.apply(ops);
    } finally {
      till.inFlight--;
    }
  }

  @override
  Future<WaiterCheck> checkRound({required int tableId, required int round}) async {
    _onShift();
    till.checkedRounds.add((tableId, round));
    till.roundsToCheck = [for (final r in till.roundsToCheck) if (r.round != round) r];
    return till.check;
  }

  @override
  void close() {}
}

/// The app bar has no language switch; English-worded tests flip the locale
/// through the app's own state instead.
void toEnglish(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(WaiterApplication))).read(waiterAppProvider.notifier).toggleLanguage();
