import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/app.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/router.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/fakes/fake_repositories.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/features/licensing/domain/license.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/table_sync_status.dart';
import 'package:shared_module/domain/models/ticket.dart';

import 'package:xorder_pos_test_support/fakes.dart';

/// XORD-114: the floor was re-read every five seconds for as long as the app
/// ran — on the lock screen, in the back office, overnight. On a cloud till
/// each read is a request to the platform: 756 in two hours of a locked till,
/// against a limit of 240 a minute shared with everything else it sends.
///
/// The claim: the floor is read while somebody is looking at a screen that
/// shows it, and while this till still has table edits to get onto the
/// platform (the same read replays them) — and at no other time.
class _CountingStore implements ParkedStore {
  int refreshes = 0;

  /// What reading the saved queue back does to the sync status.
  void Function()? onLoad;

  @override
  Future<ParkedFloor> load(Catalog catalog) async {
    onLoad?.call();
    return const ParkedFloor();
  }

  @override
  Future<ParkedFloor> refresh(Catalog catalog) async {
    refreshes++;
    return const ParkedFloor();
  }

  @override
  Future<int> save(Ticket ticket, {int? expectedVersion}) async => 1;

  @override
  Future<void> remove({
    int? tableId,
    required String transactionId,
    int? expectedVersion,
  }) async {}
}

class _Sync implements TableSyncSource {
  @override
  TableSyncStatus current = const TableSyncStatus();

  @override
  Stream<TableSyncStatus> get changes => const Stream.empty();

  @override
  void dismissConflicts() {}
}

final _catalog = Catalog(
  categories: const [],
  products: const [],
  modifierGroups: const [],
  syncedAt: DateTime(2026),
);

void main() {
  late _CountingStore store;
  late _Sync sync;

  ProviderContainer till({void Function(_Sync)? onLoad}) {
    store = _CountingStore();
    sync = _Sync();
    if (onLoad != null) store.onLoad = () => onLoad(sync);
    final container = ProviderContainer(
      overrides: [
        ...fakeRepositoryOverrides(),
        catalogProvider.overrideWith((ref) async => _catalog),
        parkedStoreProvider.overrideWithValue(store),
        tableSyncProvider.overrideWithValue(sync),
      ],
    );
    addTearDown(container.dispose);
    container.read(openTicketsProvider);
    return container;
  }

  const minute = Duration(minutes: 1);

  testWidgets('nobody looking at the floor (the lock screen): no reads', (
    tester,
  ) async {
    till();
    await tester.pump(minute);
    await tester.pump(minute);

    expect(store.refreshes, 0);
  });

  testWidgets('a screen showing the floor reads it on arrival and every five '
      'seconds, and leaving stops it', (tester) async {
    final container = till();
    final release = container.read(openTicketsProvider.notifier).watchFloor();
    await tester.pump();
    expect(store.refreshes, 1, reason: 'read on arrival, not five seconds on');

    await tester.pump(OpenTicketsController.refreshEvery * 6);
    expect(store.refreshes, 7);

    release();
    await tester.pump(OpenTicketsController.refreshEvery);
    final after = store.refreshes;
    await tester.pump(minute);
    expect(store.refreshes, after);
  });

  testWidgets('two screens both looking: one poll, and it runs until the last '
      'one leaves', (tester) async {
    final container = till();
    final tickets = container.read(openTicketsProvider.notifier);
    final floor = tickets.watchFloor();
    final sale = tickets.watchFloor();
    await tester.pump(OpenTicketsController.refreshEvery * 2);
    final both = store.refreshes;
    expect(both, lessThanOrEqualTo(4), reason: 'not one timer per watcher');

    floor();
    await tester.pump(OpenTicketsController.refreshEvery * 2);
    expect(store.refreshes, greaterThan(both), reason: 'the sale is still on');

    sale();
    await tester.pump(OpenTicketsController.refreshEvery);
    final after = store.refreshes;
    await tester.pump(minute);
    expect(store.refreshes, after);
  });

  testWidgets('locked with table edits still queued: the reads go on until '
      'the queue is empty, because the read is what replays it', (
    tester,
  ) async {
    final container = till();
    final release = container.read(openTicketsProvider.notifier).watchFloor();
    await tester.pump();
    sync.current = const TableSyncStatus(
      offline: true,
      pendingTables: 1,
      pendingOps: 3,
    );
    release();

    await tester.pump(minute);
    final whileQueued = store.refreshes;
    expect(whileQueued, greaterThan(10));

    sync.current = const TableSyncStatus();
    await tester.pump(OpenTicketsController.refreshEvery);
    final drained = store.refreshes;
    await tester.pump(minute);
    expect(store.refreshes, drained);
  });

  testWidgets('restarted with a queue saved to disk: the reads start once the '
      'store has read it back, with nobody on the floor', (tester) async {
    till(
      onLoad: (sync) => sync.current = const TableSyncStatus(
        offline: true,
        pendingTables: 1,
        pendingOps: 2,
      ),
    );
    await tester.pump();
    await tester.pump(minute);

    expect(store.refreshes, greaterThan(10));
  });

  group('through the real app and router', () {
    final openShift = PosShift(
      id: 3,
      openedAt: DateTime(2026, 10, 26, 9),
      openingFloat: const Money(20000),
      openedByName: 'Rana A.',
      openedById: 1,
    );

    Future<ProviderContainer> pumpApp(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      store = _CountingStore();
      sync = _Sync();
      final container = ProviderContainer(
        overrides: [
          ...fakeRepositoryOverrides(),
          shiftProvider.overrideWith((ref) async => openShift),
          licenceEntitlementProvider.overrideWith(
            (ref) async => const LicenseEntitlement(
              state: LicenseState.valid,
              canOpenShift: true,
              canSell: true,
              canChangeConfiguration: true,
            ),
          ),
          parkedStoreProvider.overrideWithValue(store),
          tableSyncProvider.overrideWithValue(sync),
        ],
      );
      addTearDown(container.dispose);
      container.read(setupCompleteProvider.notifier).markComplete();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const XorderPosApp(),
        ),
      );
      container
          .read(signedInStaffProvider.notifier)
          .signIn(
            const PosStaff(
              id: 1,
              name: 'Rana A.',
              username: 'rana',
              role: FakeSessionRepository.cashier,
            ),
          );
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> goTo(
      WidgetTester tester,
      ProviderContainer container,
      String path,
    ) async {
      container.read(routerProvider).go(path);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('the lock screen reads nothing; the floor and the sale read; '
        'back on the lock screen it stops', (tester) async {
      final container = await pumpApp(tester);

      await goTo(tester, container, PosRoutes.lock);
      final atLock = store.refreshes;
      await tester.pump(minute);
      expect(store.refreshes, atLock, reason: 'locked: no reads');

      await goTo(tester, container, PosRoutes.floor);
      await tester.pump(OpenTicketsController.refreshEvery * 3);
      final onFloor = store.refreshes;
      expect(onFloor, greaterThan(atLock), reason: 'the floor reads');

      await goTo(tester, container, PosRoutes.sale);
      await tester.pump(OpenTicketsController.refreshEvery * 3);
      expect(store.refreshes, greaterThan(onFloor), reason: 'the sale reads');

      await goTo(tester, container, PosRoutes.lock);
      await tester.pump(OpenTicketsController.refreshEvery);
      final relocked = store.refreshes;
      await tester.pump(minute);
      expect(store.refreshes, relocked, reason: 'locked again: no reads');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(minute);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });
}
