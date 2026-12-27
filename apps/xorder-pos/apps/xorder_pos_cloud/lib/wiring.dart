/// "XOrder POS - Cloud": what this app binds over the shared till
/// (pos-split-apps, stage 3).
///
/// The shared package (`packages/shared_module`) leaves four things to the app
/// that runs cloud mode, each behind a provider whose shared default is "no
/// platform": the sync loop, provisioning against the hosted platform,
/// seeding from a bootstrap bundle, and the branch view's platform source.
/// Plus the back office, which on a cloud till is a signpost to the dashboard
/// (CB-07). Everything here used to be inline in `providers.dart`; it moved
/// verbatim, and the shared code reads it through `SalesSync`,
/// `BootstrapSeeding`, `BranchSalesSource` and `BackOffice`.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_module/app/bootstrap_seeding.dart';
import 'package:shared_module/app/password_sign_in.dart';
import 'package:shared_module/app/branch_sales_providers.dart';
import 'package:shared_module/app/providers.dart';
import 'package:shared_module/app/sales_sync.dart';
import 'package:shared_module/core/config/deployment.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/data/cloud/cloud_api.dart';
import 'package:shared_module/features/licensing/data/file_license_store.dart';
import 'package:shared_module/data/postgres/postgres_parked_tickets.dart';
import 'package:shared_module/data/unconfigured/unconfigured_repositories.dart';
import 'package:shared_module/domain/models/branch_sales_source.dart';
import 'package:shared_module/domain/repositories/repositories.dart';
import 'package:shared_module/features/admin_mode/back_office_contract.dart';
import 'package:shared_module/features/licensing/domain/online_verdict.dart';
import 'package:shared_module/features/setup/application/setup_controller.dart';

import 'data/cloud/bootstrap_bundle.dart';
import 'data/local/cloud_datastore.dart';
import 'data/cloud/bootstrap_seeder.dart';
import 'data/cloud/branch_sales_api.dart';
import 'data/cloud/cloud_password_check.dart';
import 'data/cloud/cloud_provisioning_repository.dart';
import 'data/cloud/cloud_sync.dart';
import 'data/cloud/outbox_drain.dart' show OutboxDrain;
import 'data/cloud/platform_ops_queue.dart';
import 'data/cloud/platform_parked_store.dart';
import 'data/cloud/platform_settling_orders.dart';
import 'features/cloud_back_office_screen.dart';

/// The platform-backed table store, or null while the till has no platform
/// connection or database (it then keeps nothing and shows an empty floor).
final _platformTablesProvider = Provider<PlatformParkedStore?>((ref) {
  final api = ref.watch(posCloudApiProvider);
  final context = ref.watch(posWriteContextProvider);
  final config = ref.watch(deploymentProvider);
  if (api == null || context == null) return null;
  return PlatformParkedStore(
    api: PosCloudTableChecks(api),
    local: PostgresParkedTickets(
      database: ref.watch(posDatabaseProvider),
      config: config,
      businessId: context.businessId,
      branchId: context.branchId,
    ),
    // Table checks: the live settings, as the platform prices them
    // (tax-change-safety; table checks are not pinned to a shift).
    taxConfig: () => ref.read(liveTaxConfigProvider),
    actingUserId: () => ref.read(signedInStaffProvider)?.id,
    currency: 'EGP',
    exponent: 2,
    // Edits made while the platform is unreachable survive a restart, per
    // business so a reset onto another restaurant never replays them.
    queue: FilePendingOps(() async {
      final dir = await getApplicationSupportDirectory();
      return File(
        '${dir.path}${Platform.pathSeparator}'
        'table_ops_queue_${context.businessId}.json',
      );
    }),
  );
});

/// The cloud app's overrides, added by `runPos` after the shared bindings.
List<Override> cloudOverrides() => [
  // Table checks live on the platform, shared with the waiter handhelds
  // (POS-BE-034, plan 22): the floor reads them from there, and paying a
  // table settles it there first.
  parkedStoreProvider.overrideWith((ref) => ref.watch(_platformTablesProvider)),
  tableSyncProvider.overrideWith((ref) => ref.watch(_platformTablesProvider)),
  // POS-BE-038: the cart's "Checked" on a diner round flagged for a check.
  roundCheckClearerProvider.overrideWith(
    (ref) => ref.watch(_platformTablesProvider),
  ),
  ordersDecoratorProvider.overrideWith((ref) {
    final store = ref.watch(_platformTablesProvider);
    final api = ref.watch(posCloudApiProvider);
    if (store == null || api == null) return null;
    final db = ref.watch(posDatabaseProvider);
    final config = ref.watch(deploymentProvider);
    final context = ref.watch(posWriteContextProvider);
    if (context == null) return null;
    return (inner) => PlatformSettlingOrders(
      inner: inner,
      settle: api.settleTable,
      sendAll: (ticket, version) => store.sendAll(ticket, expectedVersion: version),
      platformTenderId: (localId) async {
        final rows = await db.query(
          config,
          'SELECT platform_id FROM pos_tender_types '
          'WHERE id = @id AND business_id = @business',
          parameters: {'id': localId, 'business': context.businessId},
        );
        return rows.isEmpty ? null : rows.first[0] as int?;
      },
      onSettled: store.forget,
      voidTable: store.voidTable,
      // XORD-107: a free table bill the platform refused stays closed here
      // and its sale is held for the drain to settle later.
      holdFreeBill: (ticket, version, why) async {
        // Its discounts, if the platform did not take them, are now the
        // drain's to land at this version, not the floor refresh's.
        if (ticket.tableId case final tableId?) {
          await store.keepDiscountsForSettle(tableId);
        }
        await OutboxDrain.holdFreeBillSettle(
          db,
          config,
          clientTransactionId: ticket.id,
          businessId: context.businessId,
          checkVersion: version,
          why: why,
        );
      },
    );
  }),
  cloudSyncProvider.overrideWith(_cloudSync),
  provisioningRepositoryProvider.overrideWith(_provisioning),
  // Daily sign-in by password, with the PIN kept for when the platform cannot
  // be reached (tablet-cloud-onboarding, Stage 4).
  platformPasswordCheckProvider.overrideWith(_passwordCheck),
  // "Change business" destroys this till's data file and its key, which the
  // hard reset keeps on purpose (tablet-cloud-onboarding, Stage 5).
  changeBusinessWipeProvider.overrideWith(
    (ref) => () async {
      await ref.read(cloudDatabaseProvider).deleteFile();
      await ref.read(cloudDataKeyStoreProvider).clear();
    },
  ),
  platformBranchSalesProvider.overrideWith(_platformBranchSales),
  bootstrapSeedingProvider.overrideWith(
    (ref) => _CloudBootstrapSeeding(ref),
  ),
  backOfficeProvider.overrideWithValue(const CloudBackOffice()),
  // The till's data is its own encrypted SQLite file, not a PostgreSQL server
  // (pos-cloud-single-till-sqlite). Everything below follows from that.
  posDatabaseProvider.overrideWith((ref) => ref.watch(cloudDatabaseProvider)),
  embeddedDatastoreProvider.overrideWith(
    (ref) => CloudDatastore(
      database: ref.watch(cloudDatabaseProvider),
      keys: ref.watch(cloudDataKeyStoreProvider),
    ),
  ),
  backupSnapshotProvider.overrideWith(
    (ref) => cloudSnapshot(
      ref.watch(cloudDatabaseProvider),
      ref.watch(cloudDataKeyStoreProvider),
    ),
  ),
  cloudDefaultsSeederProvider.overrideWith(
    (ref) => cloudDefaultsSeeder(ref.watch(cloudDatabaseProvider)),
  ),
  // A hard reset keeps the key: without it the sales in the file could never
  // be read again, and a reset promises not to touch a sale.
  hardResetSurvivorsProvider.overrideWith(
    (ref) => [ref.watch(cloudDataKeyStoreProvider)],
  ),
  // Every cloud till is a till of its own (owner decision Q8): no tablet or
  // extra desktop hangs off another's database, because there is none.
  deviceRoleProvider.overrideWith((ref) => TerminalRole.main),
];

/// The platform's verdict on a typed password, for the lock screen. Null until
/// the till knows its business and its address.
PlatformPasswordCheck? _passwordCheck(Ref ref) {
  final config = ref.watch(deploymentProvider);
  final base = config.baseUrl;
  final slug = config.tenantSlug;
  if (base == null || base.isEmpty || slug == null || slug.isEmpty) return null;
  return CloudPasswordCheck(
    api: PosCloudApi(baseUrl: base),
    tenantSlug: slug,
  );
}

/// The background conversation with the platform: heartbeat, config-version
/// refresh, and the outbox drain. Null when there is nothing to talk to or
/// nothing to say (unprovisioned).
///
/// Under [SyncPolicy.automatic] a pass runs shortly after boot and then on the
/// cadence [SyncSchedule] sets — four hours when everything is through, thirty
/// minutes while anything is still queued or the platform is unreachable.
/// Every settled sale also kicks one immediately, which is what keeps a busy
/// till's money moving between the slow ticks. Under [SyncPolicy.manual]
/// nothing runs on its own — the operator drains from the sync pill, and
/// closing a shift offers to drain first.
SalesSync? _cloudSync(Ref ref) {
  final config = ref.watch(deploymentProvider);
  final api = ref.watch(posCloudApiProvider);
  final context = ref.watch(posWriteContextProvider);
  if (api == null || context == null) return null;

  // One disposer for the provider, not one per sync pass: a callback that
  // registered its own would leak a listener every three minutes.
  var alive = true;
  ref.onDispose(() => alive = false);

  // The pill's "offline" and this loop's memory of it have to agree
  // (XORD-104). The loop reports reachability only when it changes, and a new
  // one starts out believing the platform is there; a pill an earlier loop
  // left at offline would otherwise never hear that it came back. Scheduled,
  // not written here, because a provider may not change another while it is
  // being built.
  Future.microtask(() {
    if (!alive) return;
    ref.container.read(posUiProvider.notifier).setOnline(true);
  });

  final sync = CloudSync(
    database: ref.watch(posDatabaseProvider),
    config: config,
    api: api,
    vault: ref.watch(deviceTokenVaultProvider),
    profile: ref.watch(terminalProfileProvider),
    // A held free table bill's discounts go up before its settle is asked
    // again. Read when needed, not watched: the table store is rebuilt when
    // the signed-in context changes, and the loop must not restart with it.
    landTableDiscounts: (tableId, version) async =>
        alive
            ? ref.read(_platformTablesProvider)?.landDiscountsForSettle(
                tableId,
                version,
              )
            : null,
    onChanged: (outcome) {
      // Invalidate through the CONTAINER, not through this provider's own
      // ref. `pendingSyncCountProvider` reads the orders repository, which
      // reads this provider — so `ref.invalidate` from inside here is a
      // dependency cycle, and Riverpod throws CircularDependencyError. That
      // exception escaped mid-pass and killed the drain: a cloud till would
      // stop sending money and say nothing. Scheduling the invalidation
      // outside the current build breaks the cycle and keeps the refresh.
      Future.microtask(() {
        if (!alive) return;
        applySyncOutcome(ref.container, outcome);
        // The business's language, from the dashboard, after every pass:
        // a reseed may have brought a new one, and a till that was off when
        // it changed catches up on its first pass back.
        unawaited(followBusinessLanguage(ref.container));
      });
    },
  );

  if (config.syncPolicy == SyncPolicy.automatic) {
    // Self-rescheduling rather than `Timer.periodic`: the gap to the next pass
    // is decided by how the last one went, which a fixed period cannot express.
    // Each pass is AWAITED before the next is scheduled, so a slow drain can
    // never stack passes on top of each other — the old periodic timer could,
    // and `CloudSync.run` had to serialise them itself.
    Timer? next;
    void schedule(Duration delay) {
      next = Timer(delay, () async {
        if (!alive) return;
        // A nudge may have just run a pass — the start screen asks for one
        // on launch, two seconds before this first tick. Yield to it rather
        // than heartbeat twice in the same breath.
        final since = sync.sinceLastPass;
        if (since != null && since < SyncSchedule.nudgeFloor) {
          schedule(SyncSchedule.nudgeFloor - since);
          return;
        }
        final outcome = await sync.run();
        if (!alive) return;
        schedule(SyncSchedule.after(outcome));
      });
    }

    schedule(const Duration(seconds: 5));
    ref.onDispose(() => next?.cancel());
  }
  ref.onDispose(sync.dispose);
  return sync;
}

/// A cloud main device claims against the hosted platform (POS-BE-023), gets
/// its device token (POS-BE-011 Option C), and seeds its local database from
/// the bootstrap bundle the claim carries. A child tablet registers against
/// its main device's PostgreSQL whatever mode that main device runs in: the
/// platform has never heard of it, and it holds no device token to claim with
/// — so for a child this falls through to the shared binding.
///
/// No mode check (pos-split-apps, stage 4): this app's mode is cloud from the
/// first frame (`appModeProvider`), and a child that found an offline main
/// device was refused before its config reached here (BR-8). The check that
/// stood here could only ever have been false.
ProvisioningRepository _provisioning(Ref ref) {
  final config = ref.watch(deploymentProvider);
  if (config.isChild) return branchProvisioningRepository(ref, config);
  final api = ref.watch(posCloudApiProvider);
  if (api == null) return const UnconfiguredProvisioningRepository();
  return CloudProvisioningRepository(
    api: api,
    vault: ref.watch(deviceTokenVaultProvider),
    database: ref.watch(posDatabaseProvider),
    config: config,
    fingerprint: TerminalIdFingerprint(
      ref.watch(terminalProfileProvider).installationId,
    ).value,
    // The bundle's licence embed goes through the same verified path a typed
    // key uses — signature checked, tenant checked — and is then HELD by the
    // wizard rather than written, exactly like a typed one. A claim happens
    // at step six of ten, and an installer can still walk away at any of the
    // four that follow; `SetupController.complete()` is the only place a
    // licence reaches this machine's disk.
    installLicence: (licence) async {
      // Verified against the draft — the business the owner signed in to —
      // and its verdict kept, so the connecting step can refuse to call the
      // till ready on a licence that cannot sell (pos-cloud-sign-in-setup).
      await ref.read(setupProvider.notifier).receiveBundleLicence(licence);
      // Where this till takes its verdict from (POS-BE-031). Absent from an
      // older platform, and then nothing is recorded: the till keeps its file.
      if (licence['enforcement'] case final String enforcement) {
        try {
          final store = ref.read(licenceCheckStoreProvider);
          final record = await store.read() ?? const LicenceCheckRecord();
          await store.write(record.copyWith(enforcement: enforcement));
        } on Object {
          // A cache, not a gate: the first check learns it again.
        }
      }
    },
  );
}

/// POS-BE-029: the branch's sales as the platform holds them, for a per-till
/// cloud terminal. Null without an address or before provisioning.
BranchSalesSource? _platformBranchSales(Ref ref) {
  final config = ref.watch(deploymentProvider);
  final base = config.baseUrl;
  final local = ref.watch(postgresBranchSalesProvider);
  final context = ref.watch(posWriteContextProvider);
  // No "does this mode sync" check: in this app it always does (stage 4).
  if (base == null || base.isEmpty) return null;
  if (local == null || context == null) return null;

  final vault = ref.watch(deviceTokenVaultProvider);
  final api = BranchSalesApi(baseUrl: base, deviceToken: () => vault.token);
  return PlatformBranchSalesSource(
    api: api,
    branchId: context.branchId,
    unsyncedOnThisTill: (day) =>
        local.unsyncedSalesOn(day, terminalId: context.terminalId),
    // Read at request time, not watched: a change of operator must not throw
    // away the snapshot this source is holding for the offline case.
    actingUserId: () => ref.read(signedInStaffProvider)?.id,
  );
}

/// The wizard's menu download: parse the bootstrap reply and seed from it.
final class _CloudBootstrapSeeding implements BootstrapSeeding {
  const _CloudBootstrapSeeding(this._ref);

  final Ref _ref;

  @override
  Future<bool> seed(
    Map<String, Object?> body, {
    required DeploymentConfig config,
    required bool force,
  }) async {
    final bundle = BootstrapBundle.tryParse(body);
    if (bundle == null || !bundle.seedable) return false;
    await BootstrapSeeder(
      database: _ref.read(posDatabaseProvider),
      config: config,
    ).seed(bundle, force: force);
    return true;
  }
}

/// What a cloud till shows where an offline till shows its back office: a
/// signpost to the dashboard, and no menus in the window bar (CB-07, D2).
final class CloudBackOffice implements BackOffice {
  const CloudBackOffice();

  @override
  Widget screen(
    BuildContext context, {
    required ManagementDestination destination,
    required VoidCallback onClose,
    required VoidCallback onReconfigure,
  }) => CloudBackOfficeScreen(onClose: onClose);

  @override
  List<ManagementBarMenu> barMenus(
    AppStrings s, {
    required PosStaff admin,
    required bool authorsItsOwnCatalogue,
  }) => const [];
}
