import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/tokens.dart';

import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/admin_mode/admin_session.dart';
import 'package:xorder_pos_offline/features/admin/presentation/management_screen.dart';
import 'package:shared_module/features/settings/printer_settings_dialog.dart';

import '../support/offline_harness.dart';

import 'package:xorder_pos_test_support/fonts.dart';

/// The owner's role, not a hand-picked capability: which tabs the bar's menus
/// list is `backOfficeTabsFor`'s answer, and it hides Purchasing from somebody
/// who manages the rota but does not buy the stock.
const _owner = PosStaff(
  id: 1,
  name: 'Rana A.',
  username: 'rana',
  role: PosRole(
    id: 1,
    code: 'owner',
    nameEn: 'Owner',
    capabilities: SystemRoles.owner,
  ),
);

const _cashier = PosStaff(
  id: 2,
  name: 'Omar K.',
  username: 'omar',
  role: PosRole(
    id: 2,
    code: 'cashier',
    nameEn: 'Cashier',
    capabilities: SystemRoles.cashier,
  ),
);

/// Words for areas the back office no longer has: they went into Settings,
/// Finance and System when the tabs came back (BO-1), and must not return as
/// menus. People did return, as a tab of the owner's map.
const _oldAreas = ['Money', 'Buying', 'Compliance'];

/// The Settings bar has to describe the till it is sitting on.
///
/// It did not. `MenuBarWidget` needs an Overlay ancestor, so the bar builds one
/// of its own — and `Overlay.initialEntries` is honoured ONCE, when the Overlay
/// first builds. Every entry constructed afterwards is discarded, so a menu
/// assembled outside the entry keeps the first frame's values for the life of
/// the process. The body still followed the theme and the language, because
/// those travel by inherited widget, which left the menu as the only thing on
/// screen still describing a till that no longer existed: "Switch to light",
/// offered on a till already showing light.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The bundled faces, not the test font, for the width test below: the test
  // font draws every glyph a full em wide, and "the owner's bar fits at
  // 1100 px" is a claim about IBM Plex Sans Arabic, in both of its scripts.
  setUpAll(loadPosFonts);

  // Every test here runs as macOS. The app mounts a native `PlatformMenuBar`
  // above this bar, and its About item exists only on the desktop platforms
  // this ships to — under the test binding's default platform that item throws
  // on the first frame and takes the tree down before the bar under test
  // builds at all.
  final desktop = TargetPlatformVariant.only(TargetPlatform.macOS);

  /// Signed in as [staff], because the bar is absent until somebody is.
  ///
  /// [offline] where a test is about Purchasing's own entries: the harness is
  /// a cloud till, where the platform authors purchasing (CB-09).
  Future<ProviderContainer> pumpApp(
    WidgetTester tester, {
    PosStaff? staff = _owner,
    bool setUp = true,
    bool offline = false,
    double width = 1440,
  }) async {
    tester.view
      ..physicalSize = Size(width, 900)
      ..devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [...offlineTestOverrides(), if (offline) offlineTerminal()],
    );
    addTearDown(container.dispose);

    // English, asked for rather than assumed: the product's default is Arabic —
    // its businesses are in Egypt — and these tests read English copy.
    container.read(localeProvider.notifier).apply('en');
    if (setUp) container.read(setupCompleteProvider.notifier).markComplete();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const XorderPosApp(),
      ),
    );
    if (staff != null) {
      container.read(signedInStaffProvider.notifier).signIn(staff);
      // Off the front door: the start screen shows the bar to nobody.
      container.read(routerProvider).go(PosRoutes.orders);
    }
    await tester.pumpAndSettle();
    return container;
  }

  /// Amer, the fake directory's owner, into Admin Mode — which is what puts
  /// the back office's menus on the bar.
  Future<void> intoAdminMode(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    // The PIN the first time, then the password it makes him choose — the
    // door is not open until both are done.
    await signInToAdminMode(container);
    // And onto the back office's screen, as the chord does: Admin Mode is
    // never a session over the till's own screens, and the header — the one
    // place Exit is said since 15 Sep 2026 — is that screen's. Exit goes back
    // to wherever this was pressed, as the chord remembers it.
    final router = container.read(routerProvider);
    final from = router.routerDelegate.currentConfiguration.uri.path;
    if (from != PosRoutes.management) {
      router.go(
        PosRoutes.management,
        extra: ManagementDestination(returnTo: from),
      );
    }
    await tester.pumpAndSettle();
  }

  /// A word of the bar itself — a menu, or a button with no menu under it
  /// (Home's, since 15 Sep 2026) — and not a line of an open menu, which sits
  /// inside the `MenuBar` too but under its menu's `SubmenuButton`.
  bool onTheBar(Element e) =>
      (e.widget is SubmenuButton || e.widget is MenuItemButton) &&
      e.findAncestorWidgetOfExactType<MenuBar>() != null &&
      e.findAncestorWidgetOfExactType<SubmenuButton>() == null;

  String labelOf(Widget w) =>
      ((w is SubmenuButton ? w.child : (w as MenuItemButton).child)! as Text)
          .data!;

  /// The bar's words as drawn, in the order they are built.
  Finder barButtons() => find.byElementPredicate(onTheBar);

  List<String> barLabels(WidgetTester tester) => [
    for (final element in barButtons().evaluate()) labelOf(element.widget),
  ];

  /// The bar's own word, not a line of the same name.
  Finder barButton(String label) =>
      find.byElementPredicate((e) => onTheBar(e) && labelOf(e.widget) == label);

  /// The bar's word only if it opens a menu. Home's does not.
  Finder menuOf(String label) => find.byElementPredicate(
    (e) =>
        onTheBar(e) && e.widget is SubmenuButton && labelOf(e.widget) == label,
  );

  /// Lines of whichever menu is open.
  Finder openLines() => find.byElementPredicate(
    (e) =>
        e.widget is MenuItemButton &&
        e.findAncestorWidgetOfExactType<SubmenuButton>() != null,
  );

  /// Opens [menu], reads its lines in order, and closes it again — so the
  /// next menu read is read alone.
  Future<List<String>> linesOf(WidgetTester tester, String menu) async {
    await tester.tap(menuOf(menu));
    await tester.pumpAndSettle();
    final lines = [
      for (final element in openLines().evaluate()) labelOf(element.widget),
    ];
    await tester.tap(menuOf(menu));
    await tester.pumpAndSettle();
    expect(openLines(), findsNothing, reason: 'closed again');
    return lines;
  }

  /// [label] because the bar button is itself translated — which is the point
  /// of the second test below.
  Future<void> openSettings(
    WidgetTester tester, {
    String label = 'Settings',
  }) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// The account menu is the bar's last word and carries the person's name
  /// (XORD-022-D): Switch user, Lock, Log out and About live in it, not in
  /// Settings or on a button of their own.
  Future<List<String>> accountLines(WidgetTester tester) async {
    await tester.tap(barButtons().last);
    await tester.pumpAndSettle();
    final lines = [
      for (final element in openLines().evaluate()) labelOf(element.widget),
    ];
    await tester.tap(barButtons().last);
    await tester.pumpAndSettle();
    return lines;
  }

  /// Opens the account menu and taps [line].
  Future<void> inAccountMenu(WidgetTester tester, String line) async {
    await tester.tap(barButtons().last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, line));
    await tester.pumpAndSettle();
  }

  /// Who the account menu names in Admin Mode: the person who entered it.
  String adminName(ProviderContainer c) =>
      c.read(adminSessionProvider)!.staff.name;

  testWidgets('nobody signed in: no bar at all', (tester) async {
    final container = await pumpApp(tester, staff: null);

    // Whoever walks up to a till on the start screen is not yet anybody, so
    // the whole bar waits for a sign-in. And the bar is no way into the back
    // office: that is a hidden chord and a username and PIN, and a word here
    // would be a second, visible door.
    expect(find.byType(MenuBar), findsNothing);
    expect(find.text('Settings'), findsNothing);
    expect(find.text('Management'), findsNothing);

    // The bar arrives with a sign-in, past the front door, and leaves with the
    // sign-out.
    container.read(signedInStaffProvider.notifier).signIn(_owner);
    container.read(routerProvider).go(PosRoutes.orders);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    expect(
      barLabels(tester),
      ['Settings', 'Rana A.'],
      reason:
          'the owner signed in at the till is not in Admin Mode; the '
          'account menu names them',
    );
    expect(find.text('Management'), findsNothing);

    container.read(signedInStaffProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);
    expect(find.text('Settings'), findsNothing);
  }, variant: desktop);

  testWidgets('and not on the start screen, even with somebody signed in', (
    tester,
  ) async {
    final container = await pumpApp(tester, staff: null);

    // Signed in while still on the front door: the start screen is where
    // somebody signs in to sell, so it stays clean.
    container.read(signedInStaffProvider.notifier).signIn(_owner);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);
    expect(find.text('Rana A.'), findsNothing, reason: 'no name strip either');

    container.read(routerProvider).go(PosRoutes.orders);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsOneWidget);

    container.read(routerProvider).go(PosRoutes.start);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);
  }, variant: desktop);

  testWidgets('nor on the lock screen, even in Admin Mode', (tester) async {
    // The back office's menus keep the bar's old rule: in front of the till
    // there is no bar, whoever is signed in behind it.
    final container = await pumpApp(tester);
    await intoAdminMode(tester, container);
    expect(barLabels(tester), contains('Dashboard'));

    container.read(routerProvider).go(PosRoutes.lock);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);
  }, variant: desktop);

  testWidgets('Admin Mode with nobody signed in at the till still has the '
      'bar, and the back office\'s menus on it', (tester) async {
    // Since 15 Sep 2026 the bar is the only way between the back office's
    // pages: the owner took the on-screen strip away. So "no bar until
    // somebody signs in" has to count Admin Mode as a sign-in, or a manager
    // who entered it on a till nobody had opened would be left on Home with
    // nothing but Exit.
    final container = await pumpApp(tester, staff: null);
    String path() => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

    // Where the chord would take them: `_openAdmin`'s own destination.
    container
        .read(routerProvider)
        .go(
          PosRoutes.management,
          extra: const ManagementDestination(returnTo: PosRoutes.start),
        );
    await tester.pumpAndSettle();
    expect(path(), PosRoutes.management);
    expect(
      find.byType(MenuBar),
      findsNothing,
      reason: 'the door is not the back office, and nobody is in yet',
    );

    await intoAdminMode(tester, container);
    expect(container.read(signedInStaffProvider), isNull, reason: 'the till');
    expect(barLabels(tester), [
      'Dashboard',
      'Sales',
      'Reports',
      'Inventory',
      'Purchasing',
      'Finance',
      'People',
      'Management',
      'Settings',
      adminName(container),
    ]);

    // And it moves them: a line, then the Dashboard again by its word alone.
    await tester.tap(barButton('People'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Roles & permissions'),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('back-office-pane-roles')),
      findsOneWidget,
    );
    await tester.tap(barButton('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('back-office-pane-home')), findsOneWidget);

    // Out of Admin Mode, back on the start screen: no bar again.
    await inAccountMenu(tester, 'Log out');
    expect(path(), PosRoutes.start);
    expect(find.byType(MenuBar), findsNothing);
  }, variant: desktop);

  testWidgets('but a till being set up keeps it, for the language switch', (
    tester,
  ) async {
    final container = await pumpApp(tester, staff: null, setUp: false);

    // Not on the welcome screen, where an unconfigured till waits: that is a
    // mark and one line in front of whoever walks past, and nothing on this
    // menu means anything there yet.
    expect(find.byType(MenuBar), findsNothing);
    expect(find.text('Settings'), findsNothing);

    // The wizard has no language step up front; this bar is how an installer
    // facing a refusal they cannot read gets it in their language.
    container.read(routerProvider).go(PosRoutes.setup);
    await tester.pumpAndSettle();
    expect(barLabels(tester), ['Settings'], reason: 'no back office');
    await openSettings(tester);
    expect(find.text('العربية'), findsOneWidget);
    // And only what nobody signed in may see.
    expect(find.text('Printer & cash drawer…'), findsNothing);
  }, variant: desktop);

  testWidgets('a cashier gets no window bar at all: not Settings, not the '
      'name menu', (tester) async {
    await pumpApp(tester, staff: _cashier);

    // Owner, 26 Oct 2026: somebody signed in to sell has the till's own bar and
    // the status bar. Settings and the account menu are for whoever manages the
    // terminal, and for Admin Mode.
    expect(find.byType(MenuBar), findsNothing);
    expect(find.text('Settings'), findsNothing);
    expect(find.text('Omar K.'), findsNothing);
    for (final area in _oldAreas) {
      expect(find.text(area), findsNothing, reason: area);
    }
    expect(find.text('Printer & cash drawer…'), findsNothing);
  }, variant: desktop);

  testWidgets('the bar is back when a manager of the terminal signs in, and '
      'goes when they sign out', (tester) async {
    final container = await pumpApp(tester, staff: _cashier);
    expect(find.byType(MenuBar), findsNothing);

    container.read(signedInStaffProvider.notifier).signIn(_owner);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    container.read(signedInStaffProvider.notifier).signIn(_cashier);
    await tester.pumpAndSettle();
    expect(find.byType(MenuBar), findsNothing);
  }, variant: desktop);

  // Owner, 27 Dec 2026 (replacing XORD-040's "Appearance only"): the menu
  // offers one line that flips the theme, named for what you would get and
  // marked with its sun or moon.
  for (final theme in [Brightness.dark, Brightness.light]) {
    testWidgets('the Settings menu offers the other theme when the till is '
        '${theme.name}', (tester) async {
      final container = await pumpApp(tester);
      container.read(brightnessProvider.notifier).apply(theme);
      await tester.pumpAndSettle();

      await openSettings(tester);

      final dark = theme == Brightness.dark;
      expect(
        find.text('Switch to Light Mode'),
        dark ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Switch to Dark Mode'),
        dark ? findsNothing : findsOneWidget,
      );
      expect(
        find.byIcon(Icons.light_mode_outlined),
        dark ? findsOneWidget : findsNothing,
      );
      expect(
        find.byIcon(Icons.dark_mode_outlined),
        dark ? findsNothing : findsOneWidget,
      );

      await tester.tap(
        find.text(dark ? 'Switch to Light Mode' : 'Switch to Dark Mode'),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(brightnessProvider),
        dark ? Brightness.light : Brightness.dark,
      );
      // Signed in still, on the same screen: a theme is a repaint, not a reload.
      expect(container.read(signedInStaffProvider), isNotNull);
      await openSettings(tester);
      expect(
        find.text(dark ? 'Switch to Dark Mode' : 'Switch to Light Mode'),
        findsOneWidget,
      );
    }, variant: desktop);
  }

  testWidgets('in Arabic the line is Arabic too', (tester) async {
    final container = await pumpApp(tester);
    container.read(brightnessProvider.notifier).apply(Brightness.dark);
    container.read(localeProvider.notifier).apply('ar');
    await tester.pumpAndSettle();

    await openSettings(tester, label: 'الإعدادات');

    expect(find.text('التبديل إلى الوضع الفاتح'), findsOneWidget);
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
  }, variant: desktop);

  // Owner, 27 Dec 2026: the business's language comes from the dashboard, so
  // a till that is set up has no language line (the wizard keeps one, above).
  testWidgets('a till that is set up offers no language switch', (
    tester,
  ) async {
    await pumpApp(tester);
    await openSettings(tester);
    expect(find.text('العربية'), findsNothing);
    expect(find.text('English'), findsNothing);
    expect(find.byIcon(Icons.translate), findsNothing);
  }, variant: desktop);

  testWidgets('the back office map: a menu per tab, in order, listing its '
      'items', (tester) async {
    // Offline, because Purchasing's own lines are what this reads. The cloud
    // bar's pointers are asserted below.
    final container = await pumpApp(tester, offline: true);
    await intoAdminMode(tester, container);

    // Settings is the till's own menu, last, with the back office's Settings
    // folded in — not a second الإعدادات.
    expect(barLabels(tester), [
      'Dashboard',
      'Sales',
      'Reports',
      'Menu',
      'Inventory',
      'Purchasing',
      'Finance',
      'People',
      'Management',
      'Settings',
      adminName(container),
    ]);
    for (final area in _oldAreas) {
      expect(find.text(area), findsNothing, reason: area);
    }

    expect(menuOf('Dashboard'), findsNothing, reason: 'a button, not a menu');
    // Sales is one page: Invoices and Cancelled orders are its filters and
    // Returns a switch inside it, so there is nothing to list under the word.
    expect(menuOf('Sales'), findsNothing, reason: 'a button, not a menu');
    expect(barButton('Sales'), findsOneWidget);
    expect(
      menuOf(adminName(container)),
      findsOneWidget,
      reason: 'the account menu is a menu, and says who is in',
    );
    expect(await linesOf(tester, 'Reports'), [
      'Business summary',
      'Sales',
      'Items',
      'Payment methods',
      'Branches & devices',
      'Employees',
    ]);
    expect(await linesOf(tester, 'Menu'), [
      'Products',
      'Categories',
      'Extras library',
      'Combos',
    ]);
    // Each thing buying is, with the "new" that starts one: shortcuts no
    // pane's own tabs can be.
    expect(await linesOf(tester, 'Purchasing'), [
      'Purchase orders',
      'New order',
      'Suppliers',
      'New supplier',
      'Invoices',
      'Enter an invoice',
      'Payments',
    ]);
    expect(await linesOf(tester, 'Finance'), [
      'Overview',
      'Revenue',
      'Treasury',
      'Expenses',
      'Settlements',
      'Taxes',
      'Bills due',
      'Transactions',
      'Profit & loss',
      // XORD-015: only for somebody holding `finance.accounts`, the owner here.
      'Accounts',
    ]);
    expect(await linesOf(tester, 'People'), [
      'Employees',
      'Roles & permissions',
      'Shifts',
      'Waiter shifts',
      'Customers',
    ]);
    // Dining areas & tables came from Menu, first, as the epic lists them.
    expect(await linesOf(tester, 'Management'), [
      'Dining areas & tables',
      'Devices',
      'Sync',
      'Backup',
      'Activity',
    ]);
  }, variant: desktop);

  // The drawn bar held to the rule, menu by menu, on both deployments.
  for (final offline in [true, false]) {
    final where = offline ? 'offline' : 'cloud';
    testWidgets('the owner, $where: every menu lists what managementBarFor '
        'says, and nothing else', (tester) async {
      final container = await pumpApp(tester, offline: offline);
      final till = await linesOf(tester, 'Settings');
      await intoAdminMode(tester, container);

      final bar = managementBarFor(
        const EnStrings(),
        admin: container.read(adminSessionProvider)!.staff,
        authorsItsOwnCatalogue: offline,
      );
      expect(barLabels(tester), [
        for (final menu in bar)
          if (menu.tab != BackOfficeTab.settings &&
              menu.tab != BackOfficeTab.account)
            menu.label,
        'Settings',
        adminName(container),
      ]);
      for (final menu in bar) {
        if (menu.tab == BackOfficeTab.settings ||
            menu.tab == BackOfficeTab.account) {
          continue;
        }
        // A direct word has no lines to read: it is its one line.
        if (menu.direct) {
          expect(menuOf(menu.label), findsNothing, reason: menu.label);
          expect(barButton(menu.label), findsOneWidget, reason: menu.label);
          continue;
        }
        expect(await linesOf(tester, menu.label), [
          for (final line in menu.lines) line.label,
        ], reason: menu.label);
      }
      // Settings: everything it held before Admin Mode, in the same order,
      // less the till's own line for each place the back office now offers
      // as a page — then the back office's Settings items. The owner holds
      // `terminal.manage`, so Printer is a page here. About is the account
      // menu's, not Settings'.
      final settings = [
        for (final menu in bar)
          if (menu.tab == BackOfficeTab.settings) ...menu.lines,
      ];
      final replaced = {
        for (final line in settings)
          if (line.pane == ManagementPane.printer) 'Printer & cash drawer…',
      };
      expect(replaced, hasLength(1));
      expect(await linesOf(tester, 'Settings'), [
        for (final line in till)
          if (!replaced.contains(line)) line,
        'Delete and set up again',
        for (final line in settings) line.label,
      ]);
      // The account menu: who, the till's own acts, Log out, the version.
      expect(await accountLines(tester), [
        adminName(container),
        'Switch user',
        'Lock',
        'Log out',
        'About XOrder POS',
      ]);
    }, variant: desktop);
  }

  testWidgets('on a cloud till Inventory and Purchasing each hold one line, '
      'saying where they went', (tester) async {
    // CB-09: the platform authors purchasing and stock on cloud. What is under
    // each menu is the answer, not lists of rows the platform would never see.
    //
    // In Admin Mode as the owner: every capability, `purchase.manage`
    // included — a local Owner role grants it even though no cloud bundle ever
    // does.
    final container = await pumpApp(tester);
    await intoAdminMode(tester, container);

    expect(barLabels(tester), [
      'Dashboard',
      'Sales',
      'Reports',
      'Inventory',
      'Purchasing',
      'Finance',
      'People',
      'Management',
      'Settings',
      adminName(container),
    ], reason: 'no Menu: the platform authors it');
    for (final menu in ['Inventory', 'Purchasing']) {
      expect(await linesOf(tester, menu), [
        'Purchasing & stock — on xorder.io…',
      ], reason: menu);
    }
  }, variant: desktop);

  testWidgets('Settings keeps the till\'s own lines on top and gains the '
      'map\'s six beneath them, each place said once', (tester) async {
    final container = await pumpApp(tester, offline: true);

    final till = await linesOf(tester, 'Settings');
    expect(
      till,
      containsAllInOrder(['Order history', 'Printer & cash drawer…']),
    );
    // Configuration only: the person's own acts are the account menu's.
    expect(till, isNot(contains('Switch user')));
    expect(till, isNot(contains('About XOrder POS')));
    // Outside Admin Mode the back office's Settings are nowhere.
    for (final item in [
      'Orders & invoices settings',
      'Language',
      'Appearance',
      'Printer & cash drawer',
      'User',
      'About XOrder',
      'Staff & accounts…',
    ]) {
      expect(till, isNot(contains(item)), reason: item);
    }

    // In Admin Mode the till's Printer line steps aside for the page of the
    // same name, rather than the menu saying it twice — a dialog and a page.
    await intoAdminMode(tester, container);
    expect(await linesOf(tester, 'Settings'), [
      for (final line in till)
        if (line != 'Printer & cash drawer…') line,
      'Delete and set up again',
      'Orders & invoices settings',
      'Printer & cash drawer',
      'Language',
      'Appearance',
    ]);

    // And back the moment Admin Mode ends.
    await inAccountMenu(tester, 'Log out');
    expect(await linesOf(tester, 'Settings'), till);
  }, variant: desktop);

  testWidgets('the till\'s printer dialog still opens from the till, outside '
      'Admin Mode; inside it, the line is the page', (tester) async {
    final container = await pumpApp(tester);

    await openSettings(tester);
    await tester.tap(find.text('Printer & cash drawer…'));
    await tester.pumpAndSettle();
    expect(find.byType(PrinterSettingsDialog), findsOneWidget);
    Navigator.of(tester.element(find.byType(PrinterSettingsDialog))).pop();
    await tester.pumpAndSettle();

    await intoAdminMode(tester, container);
    await openSettings(tester);
    expect(find.text('Printer & cash drawer…'), findsNothing);
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Printer & cash drawer'),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('back-office-pane-printer')),
      findsOneWidget,
    );
    expect(find.byType(PrinterSettingsDialog), findsNothing);
  }, variant: desktop);

  testWidgets('a line opens its page, and Log out leaves Admin Mode for where '
      'it began', (tester) async {
    final container = await pumpApp(tester);
    await intoAdminMode(tester, container);

    for (final (menu, line, pane) in [
      ('People', 'Roles & permissions', ManagementPane.roles),
      ('Settings', 'Orders & invoices settings', ManagementPane.receipt),
      ('Settings', 'Language', ManagementPane.language),
      // The items `pos/ia-screens` built, one per tab it touched and all
      // three of Settings'.
      ('Finance', 'Settlements', ManagementPane.settlements),
      ('People', 'Shifts', ManagementPane.shifts),
      ('People', 'Waiter shifts', ManagementPane.waiterShifts),
      ('Management', 'Sync', ManagementPane.sync),
      ('Settings', 'Printer & cash drawer', ManagementPane.printer),
    ]) {
      await tester.tap(barButton(menu));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, line));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('back-office-pane-${pane.name}')),
        findsOneWidget,
        reason: '$menu › $line',
      );
    }

    // The account menu's two pages: the person (its first line) and About.
    await inAccountMenu(tester, adminName(container));
    expect(
      find.byKey(const ValueKey('back-office-pane-user')),
      findsOneWidget,
      reason: 'account › the person',
    );
    await inAccountMenu(tester, 'About XOrder POS');
    expect(
      find.byKey(const ValueKey('back-office-pane-about')),
      findsOneWidget,
      reason: 'account › About',
    );

    await inAccountMenu(tester, 'Log out');
    expect(container.read(adminSessionProvider), isNull);
    // Back to Orders, where Admin Mode began: nine bar lines later, the
    // way back is still the one it was entered by.
    expect(
      container
          .read(routerProvider)
          .routerDelegate
          .currentConfiguration
          .uri
          .path,
      PosRoutes.orders,
    );
    expect(barLabels(tester), [
      'Settings',
      'Rana A.',
    ], reason: 'the till\'s bar again');
  }, variant: desktop);

  // The way out is where the chord was pressed, however the back office was
  // moved about in since. Every bar line used to name its pane and no way
  // back, so the first line chosen from the bar replaced the route's memory
  // of where Admin Mode was entered — and Exit went to the start screen
  // instead of the till the manager had come from. Log out, last in the bar,
  // is the only one since the header's Exit button went.
  testWidgets('entered by the chord from Orders, a pane chosen from the bar '
      'still exits to Orders', (tester) async {
    final container = await pumpApp(tester);
    String path() => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    expect(path(), PosRoutes.orders);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(path(), PosRoutes.management, reason: 'the chord opened it');
    await intoAdminMode(tester, container);

    // Two lines, so the second is chosen while already on a bar-opened
    // pane: the memory has to survive being carried, not only made.
    for (final (menu, line) in [
      ('People', 'Roles & permissions'),
      ('Management', 'Activity'),
    ]) {
      await tester.tap(barButton(menu));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, line));
      await tester.pumpAndSettle();
    }
    expect(path(), PosRoutes.management);

    await inAccountMenu(tester, 'Log out');
    expect(container.read(adminSessionProvider), isNull);
    expect(path(), PosRoutes.orders, reason: 'where the chord was pressed');
  }, variant: desktop);

  testWidgets('handing the till over is named for what it is', (tester) async {
    final container = await pumpApp(tester);
    String path() => container
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

    // Not in Settings: that is configuration (XORD-022-D).
    expect(await linesOf(tester, 'Settings'), isNot(contains('Switch user')));

    // The lock screen signs in whoever's PIN it is, so Switch user and Lock
    // are the same door — but nobody hands a till to a colleague by reaching
    // for Lock, and nobody stepping away looks for Switch user. Two lines,
    // two intentions, one destination: a documented duplicate (022-A).
    for (final line in ['Switch user', 'Lock']) {
      container.read(routerProvider).go(PosRoutes.orders);
      await tester.pumpAndSettle();
      await inAccountMenu(tester, line);
      expect(path(), PosRoutes.lock, reason: line);
    }
  }, variant: desktop);

  // Owner, 27 Dec 2026: the reset is not a cashier's line. Outside Admin Mode
  // the menu does not offer it and prints no chord; inside, it is there.
  testWidgets('the reset is offered only in Admin Mode, and no chord is '
      'printed', (tester) async {
    final container = await pumpApp(tester);
    await openSettings(tester);
    expect(find.text('Delete and set up again'), findsNothing);
    expect(find.text('⇧⌘R'), findsNothing);
    // Admin Mode's chord is printed nowhere either.
    expect(find.text('⇧⌘S'), findsNothing);
    expect(find.text('F8'), findsNothing);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await intoAdminMode(tester, container);
    await openSettings(tester);
    expect(find.text('Delete and set up again'), findsOneWidget);
    expect(find.text('⇧⌘R'), findsNothing);
  }, variant: desktop);

  // The chord stays as the rescue only: with nobody signed in (start, lock,
  // a till that cannot reach its database) it opens the reset; while somebody
  // is selling it does nothing.
  Finder resetGate() => find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == '_ForceResetSignIn',
  );
  Future<void> pressResetChord(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('the reset chord does nothing while somebody is signed in', (
    tester,
  ) async {
    await pumpApp(tester);
    await pressResetChord(tester);
    expect(resetGate(), findsNothing);
  }, variant: desktop);

  testWidgets('with nobody signed in the chord still opens the reset', (
    tester,
  ) async {
    await pumpApp(tester, staff: null);
    await pressResetChord(tester);
    expect(resetGate(), findsOneWidget);
  }, variant: desktop);

  // The owner, 15 Sep 2026: "there is duplication here". Exit was the header's
  // button and a line under Home; Home was a menu whose one other line was
  // Home again. Then the header's button went too: the way out is Log out, a
  // button last in the bar, and Home is a word that opens Home. Since
  // XORD-022-D Log out is a line of the account menu, still said once.
  testWidgets('Log out is said once, by the account menu, and the Dashboard is '
      'a button straight to the landing', (tester) async {
    final container = await pumpApp(tester, offline: true);
    await intoAdminMode(tester, container);

    expect(
      find.byKey(const Key('admin-exit')),
      findsNothing,
      reason: 'the header carries no button of its own',
    );
    expect(find.text('Exit Admin Mode'), findsNothing);
    expect(find.text('Log out'), findsNothing, reason: 'no button of its own');
    expect(
      barLabels(tester).last,
      adminName(container),
      reason: 'the account menu is last in the bar',
    );
    expect(
      (await accountLines(tester)).where((line) => line == 'Log out'),
      hasLength(1),
    );
    // Under no other menu of the bar, each opened in turn.
    final labels = barLabels(tester);
    for (final label in labels.sublist(0, labels.length - 1)) {
      if (menuOf(label).evaluate().isEmpty) continue;
      expect(
        await linesOf(tester, label),
        isNot(contains('Log out')),
        reason: label,
      );
    }

    // Somewhere else, then Home by its word alone: no menu opens on the way.
    await tester.tap(barButton('People'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Employees'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('back-office-pane-staff')),
      findsOneWidget,
    );
    expect(menuOf('Dashboard'), findsNothing);
    await tester.tap(barButton('Dashboard'));
    await tester.pumpAndSettle();
    expect(openLines(), findsNothing, reason: 'no menu under Dashboard');
    expect(find.byKey(const ValueKey('back-office-pane-home')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('back-office-title'))).data,
      'Dashboard',
    );
  }, variant: desktop);

  testWidgets('Sales is one page: a button in the bar, its filters and a '
      'Returns switch inside', (tester) async {
    final container = await pumpApp(tester, offline: true);
    await intoAdminMode(tester, container);

    await tester.tap(barButton('Sales'));
    await tester.pumpAndSettle();
    expect(openLines(), findsNothing, reason: 'no menu under Sales');
    expect(
      find.byKey(const ValueKey('back-office-pane-sales')),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('back-office-title'))).data,
      'Sales',
    );
    // Invoices and Cancelled orders are the list's own chips, not pages.
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Voided'), findsOneWidget);
    expect(find.text('Part refunded'), findsOneWidget);

    // Returns is the other half of the switch, on the same pane.
    await tester.tap(find.byKey(const Key('sales-view-returns')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('back-office-pane-sales')),
      findsOneWidget,
    );
    expect(find.text('Voided'), findsNothing, reason: 'the refunds view');
    await tester.tap(find.byKey(const Key('sales-view-sales')));
    await tester.pumpAndSettle();
    expect(find.text('Voided'), findsOneWidget);
  }, variant: desktop);

  testWidgets('and the same in Arabic, the map\'s own words', (tester) async {
    final container = await pumpApp(tester);
    await intoAdminMode(tester, container);
    container.read(localeProvider.notifier).apply('ar');
    await tester.pumpAndSettle();

    // A cloud till: no المنيو, and one الإعدادات.
    expect(barLabels(tester), [
      'لوحة التحكم',
      'المبيعات',
      'التقارير',
      'المخزون',
      'المشتريات',
      'المالية',
      'المستخدمون والعملاء',
      'الإدارة',
      'الإعدادات',
      adminName(container),
    ]);
    // لوحة التحكم a button, and the way out said once — in the account menu.
    expect(menuOf('لوحة التحكم'), findsNothing);
    expect(barButton('لوحة التحكم'), findsOneWidget);
    expect(menuOf('المبيعات'), findsNothing);
    expect(barButton('المبيعات'), findsOneWidget);
    expect(
      find.text('تسجيل الخروج'),
      findsNothing,
      reason: 'no button of its own',
    );
    expect(find.text('الخروج من وضع المسؤول'), findsNothing);
    expect(await accountLines(tester), [
      adminName(container),
      'تبديل المستخدم',
      'قفل',
      'تسجيل الخروج',
      'حول XOrder POS',
    ]);
    expect(await linesOf(tester, 'المستخدمون والعملاء'), [
      'المستخدمون',
      'الأدوار والصلاحيات',
      'الورديات',
      'ورديات النُدُل',
      'العملاء',
    ]);
    // Each of Settings' four once, in its words — no second printer line from
    // the till's own, and no About: that is the account menu's.
    final settings = await linesOf(tester, 'الإعدادات');
    for (final item in [
      'إعدادات الطلبات والفواتير',
      'اللغة',
      'المظهر',
      'الطابعة ودرج النقدية',
    ]) {
      expect(settings.where((l) => l == item), hasLength(1), reason: item);
    }
    expect(settings, isNot(contains('الطابعة ودرج النقدية…')));
    expect(settings, isNot(contains('حول XOrder POS')));
    for (final menu in ['المخزون', 'المشتريات']) {
      expect(await linesOf(tester, menu), [
        const ArStrings().purchasingOnPlatformEntry,
      ], reason: menu);
    }
  }, variant: desktop);

  group('at 1100 px', () {
    for (final language in ['en', 'ar']) {
      testWidgets('the owner\'s whole bar fits, offline, in $language — and '
          'runs from the start edge', (tester) async {
        // Offline, the owner: the most menus anybody gets.
        final container = await pumpApp(
          tester,
          offline: true,
          width: PosSize.wideShellMin,
        );
        await intoAdminMode(tester, container);
        container.read(localeProvider.notifier).apply(language);
        await tester.pumpAndSettle();

        final labels = barLabels(tester);
        expect(
          labels,
          hasLength(11),
          reason: 'the ten words of the map, and the account menu',
        );
        final rects = [
          for (var i = 0; i < labels.length; i++)
            tester.getRect(barButtons().at(i)),
        ];
        for (final (i, rect) in rects.indexed) {
          expect(rect.left, greaterThanOrEqualTo(0), reason: labels[i]);
          expect(
            rect.right,
            lessThanOrEqualTo(PosSize.wideShellMin),
            reason: labels[i],
          );
        }
        // Home at the start edge — the right, in Arabic — and each menu
        // after it further along, in the map's order.
        for (var i = 1; i < rects.length; i++) {
          expect(
            language == 'ar'
                ? rects[i].right <= rects[i - 1].left
                : rects[i].left >= rects[i - 1].right,
            isTrue,
            reason: '${labels[i - 1]} then ${labels[i]}',
          );
        }
      }, variant: desktop);
    }
  });

  testWidgets('About names the version support will ask for', (tester) async {
    await pumpApp(tester);
    // The account menu's, outside Admin Mode: the till's own dialog.
    await inAccountMenu(tester, 'About XOrder POS');

    expect(find.text('Version 1.0.0'), findsOneWidget);
  }, variant: desktop);
}
