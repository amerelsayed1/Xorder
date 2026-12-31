// F, the till. GREEN MEANS THE BEHAVIOUR DESCRIBED IS REPRODUCED.
// Run: copy to packages/shared_module/test/features/zz_repro_f_till_test.dart,
// `flutter test` that file, delete the copy.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/money/money.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/data/postgres/postgres_waiter_devices.dart';
import 'package:shared_module/data/postgres/postgres_waiter_shifts.dart';
import 'package:shared_module/domain/models/catalog.dart';
import 'package:shared_module/domain/models/dining_table.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/ticket.dart';
import 'package:shared_module/domain/services/floor_overlay.dart';
import 'package:shared_module/domain/services/ticket_engine.dart';
import 'package:shared_module/features/waiter_link/till_waiter_backend.dart';
import 'package:xorder_pos_test_support/fakes.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

const _tea = Product(id: 11, categoryId: 1, nameEn: 'Tea', price: Money(3000));
const _off = Product(id: 11, categoryId: 1, nameEn: 'Tea', price: Money(3000), isAvailable: false);
const _t1 = DiningTable(id: 1, label: 'T1', seats: 4);

Catalog _catalog(Product p) => Catalog(syncedAt: DateTime(2026), categories: const [], modifierGroups: const [], products: [p]);

class _Checks implements WaiterCheckStore {
  Ticket? ticket;
  int version = 0;
  @override
  Future<ParkedFloor> read(Catalog c) async => ParkedFloor(
      onTables: {if (ticket != null) 1: ticket!}, versions: {if (ticket != null) 1: version});
  @override
  Future<int> save(Ticket t, {int? expectedVersion}) async {
    ticket = t;
    return ++version;
  }
  @override
  Future<void> remove({required int tableId, required String transactionId, int? expectedVersion}) async => ticket = null;
}

class _Devices implements WaiterDeviceStore {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

class _Shifts implements WaiterShiftStore {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  const mona = WaiterStaff(id: 7, name: 'Mona', capabilities: {PosCapability.operate});
  const phone = WaiterDeviceRecord(id: 1, name: 'Phone');
  final nine = DateTime(2026, 12, 29, 21);

  late _Checks checks;
  late Product tea;
  late TillWaiterBackend backend;
  setUp(() {
    checks = _Checks();
    tea = _tea;
    backend = TillWaiterBackend(
      name: () async => 'Till', catalog: () async => _catalog(tea), tables: () async => const [_t1],
      taxConfig: () => const TaxConfig(), signInAs: ({required username, required pin}) async => null,
      checks: checks, devices: _Devices(), shifts: _Shifts(), clock: () => nine,
    );
  });
  Future<WaiterApplyResult> apply(int? v, List<WaiterOp> ops) =>
      backend.apply(tableId: 1, expectedVersion: v, ops: ops, staff: mona, device: phone);
  DiningTable tile() => overlayOpenTickets(const [_t1], {1: checks.ticket!}).single;

  test('F-5 a table opened from a handheld has no seated or last-order time, so the till floor never warns', () async {
    await apply(null, const [WaiterAdd(productId: 11)]);
    expect(checks.ticket!.seatedAt, isNull);
    expect(attentionFor(tile(), nine.add(const Duration(hours: 2))), TableAttention.none, reason: 'unsent for 2 hours');
    await apply(1, const [WaiterSendRound()]);
    expect(checks.ticket!.lastSentAt, isNull);
    expect(attentionFor(tile(), nine.add(const Duration(hours: 2))), TableAttention.none, reason: 'quiet for 2 hours');
    // The same table seated and sent by the cashier's own path does warn.
    final own = TicketEngine.sendRound(
        TicketEngine.attachTable(checks.ticket!.copyWith(lines: [checks.ticket!.lines.single.copyWith(stage: LineStage.draft)]), 1, 'T1', now: nine), now: nine);
    expect(attentionFor(overlayOpenTickets(const [_t1], {1: own}).single, nine.add(const Duration(hours: 2))), TableAttention.quiet);
  });

  test('F-5 a later handheld round keeps the cashier\'s old last-order time: "quiet" just after ordering', () async {
    final opened = nine.subtract(const Duration(minutes: 40));
    await apply(null, const [WaiterAdd(productId: 11)]);
    checks.ticket = TicketEngine.sendRound(TicketEngine.attachTable(checks.ticket!, 1, 'T1', now: opened), now: opened);
    await apply(1, const [WaiterAdd(productId: 11), WaiterSendRound()]);
    expect(checks.ticket!.roundsSent, 2);
    expect(checks.ticket!.lastSentAt, opened);
    expect(attentionFor(tile(), nine), TableAttention.quiet);
  });

  test('F-6 opening a table writes its seat count as the guest count', () async {
    await apply(null, const [WaiterAdd(productId: 11)]);
    expect(checks.ticket!.guestCount, 4);
  });

  test('F-7 an item that ran out after it was added is still sent', () async {
    await apply(null, const [WaiterAdd(productId: 11)]);
    tea = _off;
    expect((await apply(1, const [WaiterAdd(productId: 11)]) as WaiterRefusal).reason, 'out_of_stock');
    expect(await apply(1, const [WaiterSendRound()]), isA<WaiterApplied>());
  });

  test('F-8 Change table: the order is on no table until it is parked again, and the guest count is overwritten', () async {
    final c = ProviderContainer(overrides: fakeRepositoryOverrides());
    addTearDown(c.dispose);
    final live = c.read(ticketProvider.notifier);
    final parked = c.read(openTicketsProvider.notifier);
    live..attachTable(const DiningTable(id: 12, label: 'T12', seats: 4))..addProduct(_tea);
    live.applyEdit(c.read(ticketProvider).copyWith(guestCount: 3));
    await parked.park(c.read(ticketProvider));
    expect(await live.moveTo(const DiningTable(id: 14, label: 'T14', seats: 8)), isTrue);
    expect(parked.at(12), isNull);
    expect(parked.at(14), isNull, reason: 'a crash here loses the order; another device sees T14 free');
    expect(c.read(ticketProvider).guestCount, 8, reason: 'three guests became eight');
  });
}
