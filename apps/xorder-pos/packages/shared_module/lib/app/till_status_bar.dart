import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/l10n/app_strings.dart';
import '../core/ui/theme.dart';
import '../core/ui/tokens.dart';
import '../core/ui/widgets/item_name.dart' show scriptDirectionOf;
import '../core/ui/widgets/pos_widgets.dart';
import '../core/ui/widgets/xorder_logo.dart';
import '../core/config/app_version.dart';
import '../domain/models/branch_sales.dart' show businessDayWire;
import '../domain/services/business_day_service.dart'
    show DayNotice, DayNoticeKind;
import '../features/sync/held_sync_dialog.dart';
import '../features/shift/presentation/shift_dialogs.dart'
    show CloseShiftDialog;
import 'providers.dart';
import 'router.dart' show PosRoutes, rootNavigatorKey, routerProvider;

/// The bottom line of every screen of a set-up till: connection, branch, this
/// till, version, who is in.
///
/// **One bar, mounted once** above the router (`app.dart`), so every screen
/// shows the same facts in the same place and no screen draws its own. It was
/// the back office's alone until the owner asked for it everywhere (26 Oct
/// 2026): support asks over the phone for the branch, the till, the version and
/// whether the till is connected, and a cashier on the sale screen or the lock
/// screen had nowhere to read them out from.
///
/// **The till's own sources, not new ones** (plan 19 §1.3). The connection is
/// the same pill the till's top bar draws from the same providers — a sync
/// state on a cloud till, the branch server on an offline one — so the bar can
/// never call a till healthy that the till itself calls broken. The branch and
/// the till are the names the terminal was set up under, as About prints them;
/// the version is `posAppVersion`, as About prints it.
///
/// **Who is in** is `actingStaffProvider`'s answer: the administrator inside
/// the back office, otherwise whoever is signed in. [showPerson] is false on
/// the start and lock screens, where nobody is in front of the till yet — a
/// manual Lock leaves the last cashier signed in behind it, and printing their
/// name on the lock screen would defeat it.
class TillStatusBar extends ConsumerWidget {
  const TillStatusBar({
    super.key,
    this.showPerson = true,
    this.showCloseShift = false,
    this.showSyncCounts = true,
  });

  final bool showPerson;

  /// Close shift, on the cashier's screen only. It was the sale screen's top
  /// bar's button until the owner moved it here, beside the day notice (26 Oct
  /// 2026): the notice says the day is still open, and this is where the
  /// cashier acts on it.
  final bool showCloseShift;

  /// How many records are waiting or held. False on the start screen only
  /// (owner, 29 Dec 2026): the connection and any sync warning are still said
  /// there, without the figures.
  final bool showSyncCounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = context.pos;
    final strings = context.strings;
    final profile = ref.watch(terminalProfileProvider);
    final branch = profile.branchName;
    final terminal = profile.terminalName;
    final who = showPerson ? ref.watch(actingStaffProvider) : null;
    final notice = ref.watch(dayNoticeProvider).valueOrNull;
    final meta = PosText.ui(size: 13, color: pos.body);

    // Its own Material: this sits above the router, so no screen's Scaffold is
    // an ancestor, and the connection pill is an InkWell that needs one.
    return Material(
      color: pos.surface,
      child: Container(
        key: const Key('till-status-bar'),
        height: PosSize.minTouchTarget,
        padding: const EdgeInsets.symmetric(horizontal: PosSpace.xl),
        decoration: BoxDecoration(border: Border(top: pos.resting)),
        // **Three regions** (owner, 27 Dec 2026): the till's state at the
        // start, XOrder's mark on the bar's centre line, the person at the
        // end — the left of an Arabic bar, the right of an English one. Two
        // equal flexes either side keep the mark centred whatever the sides
        // hold, and each side ends in an ellipsis rather than reaching under
        // it. On a narrow window the mark steps aside.
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Nobody is "in" on Start and Lock: the held list opens
                      // read-only there (XORD-110).
                      BackOfficeConnectionPill(
                        canAct: showPerson,
                        showCounts: showSyncCounts,
                      ),
                      if (branch != null && branch.isNotEmpty) ...[
                        const SizedBox(width: PosSpace.lg),
                        Icon(
                          Icons.storefront_outlined,
                          size: 16,
                          color: pos.muted,
                        ),
                        const SizedBox(width: PosSpace.xs),
                        Flexible(
                          child: Text(
                            branch,
                            // Its own script's, so a cut name is cut at its
                            // end: an Arabic branch on an English till lost its
                            // middle instead.
                            textDirection: scriptDirectionOf(branch),
                            key: const Key('till-status-branch'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: meta,
                          ),
                        ),
                      ],
                      // A name somebody typed at setup, in either script — so the
                      // UI face, not mono: it is a word, not a code.
                      if (terminal != null && terminal.trim().isNotEmpty) ...[
                        const SizedBox(width: PosSpace.lg),
                        Icon(
                          Icons.point_of_sale_outlined,
                          size: 16,
                          color: pos.muted,
                        ),
                        const SizedBox(width: PosSpace.xs),
                        Flexible(
                          child: Text(
                            terminal,
                            textDirection: scriptDirectionOf(terminal),
                            key: const Key('till-status-terminal'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: meta,
                          ),
                        ),
                      ],
                      const SizedBox(width: PosSpace.lg),
                      // A code, not a word: mono and left to right in both
                      // languages.
                      Text(
                        'v$posAppVersion',
                        key: const Key('till-status-version'),
                        textDirection: TextDirection.ltr,
                        style: PosText.mono(size: 12, color: pos.muted),
                      ),
                    ],
                  ),
                ),
              ),
              if (constraints.maxWidth >= 880)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: PosSpace.lg),
                  child: _PoweredBy(withLabel: constraints.maxWidth >= 1120),
                ),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // A warning, not a refusal: nothing here stops the till selling.
                      if (notice != null) _DayNotice(notice),
                      if (showCloseShift) const _CloseShiftButton(),
                      if (who != null)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: PosSpace.lg,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  size: 16,
                                  color: pos.muted,
                                ),
                                const SizedBox(width: PosSpace.xs),
                                // Flexible: a long name must not push the bar past the
                                // window.
                                Flexible(
                                  child: Text(
                                    // The role when there is one; the name alone when
                                    // there is not — never a "No role" (2026-12-27).
                                    switch (who.role?.displayName(
                                      strings.languageCode,
                                    )) {
                                      final role? when role.trim().isNotEmpty =>
                                        '${who.name} · $role',
                                      _ => who.name,
                                    },
                                    key: const Key('till-status-user'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: meta,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The connection, as the till's top bar shows it: the sync state on a cloud
/// till, the branch server on an offline one.
///
/// Which pill and why is the till's top bar's decision; see it. Home's
/// connection card drew this too, until the owner took it away as the status
/// bar said twice (15 Sep 2026).
class BackOfficeConnectionPill extends ConsumerWidget {
  const BackOfficeConnectionPill({
    super.key,
    this.canAct = true,
    this.showCounts = true,
  });

  /// Whether the person signed in may act from what the pill opens. False on
  /// Start and Lock, where the signed-in person may not be the one in front.
  final bool canAct;

  /// See [TillStatusBar.showSyncCounts].
  final bool showCounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(cloudSyncProvider) case final cloud?) {
      final sync = ref.watch(pendingSyncCountProvider);
      final held = ref.watch(heldSyncCountProvider).valueOrNull ?? 0;
      return SyncPill(
        online: ref.watch(posUiProvider).online,
        queued: sync.valueOrNull,
        hasError: sync.hasError,
        behindPlatform: ref.watch(platformBundleBehindProvider),
        held: held,
        showCounts: showCounts,
        onTap: () {
          cloud.kick();
          // With records held, the tap shows them (XORD-110); a pass is
          // started all the same, as it always was. On the root navigator's
          // context, as Close shift's dialog is: this bar sits above the
          // router.
          final dialogContext = rootNavigatorKey.currentContext;
          if (held > 0 && dialogContext != null) {
            ref.invalidate(heldSyncItemsProvider);
            HeldSyncDialog.show(dialogContext, canRetry: canAct);
            return;
          }
          posToast(context, context.strings.syncingWithPlatform);
        },
      );
    }
    final probe = ref.watch(branchDatabaseProvider);
    return BranchServerPill(
      checking: probe.isLoading,
      reachable: probe.hasValue && probe.value == null,
      onTap: () => ref.invalidate(branchDatabaseProvider),
    );
  }
}

/// A day left open from an earlier date, or sales after the date was closed,
/// said in a few words in the bar (it was a banner on the start screen). The
/// full sentence, with what to do about it, is the tooltip.
class _DayNotice extends StatelessWidget {
  const _DayNotice(this.notice);

  final DayNotice notice;

  @override
  Widget build(BuildContext context) {
    final pos = context.pos;
    final strings = context.strings;
    final date = businessDayWire(notice.date);
    final (short, full) = switch (notice.kind) {
      DayNoticeKind.staleOpenDay => (
        strings.dayStillOpenShort(date),
        strings.dayStillOpenFrom(date),
      ),
      DayNoticeKind.todayAlreadyClosed => (
        strings.dayClosedTodayShort(date),
        strings.dayClosedTodayNotice(date),
      ),
    };
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: PosSpace.lg),
        child: Tooltip(
          message: full,
          child: Container(
            key: const Key('till-status-day-notice'),
            padding: const EdgeInsets.symmetric(
              horizontal: PosSpace.sm,
              vertical: PosSpace.xs,
            ),
            decoration: BoxDecoration(
              color: pos.offlinePillBg,
              border: Border.all(color: pos.warn),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: pos.offlinePillText,
                ),
                const SizedBox(width: PosSpace.xs),
                Flexible(
                  child: Text(
                    short,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PosText.ui(size: 12.5, color: pos.offlinePillText),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Cash up and hand the till back.
///
/// What the sale screen's top-bar button did, unchanged: a ticket still on the
/// screen is not discarded (the cashier is told instead), a till with no shift
/// open has nothing to count and just goes back to Start, and otherwise the
/// count dialog runs and Start follows once the shift is closed.
///
/// The dialog is opened on the root navigator's context, as About is: this bar
/// sits above the router, so its own context has no Navigator above it.
class _CloseShiftButton extends ConsumerWidget {
  const _CloseShiftButton();

  Future<void> _close(BuildContext context, WidgetRef ref) async {
    final router = ref.read(routerProvider);
    if (!ref.read(ticketProvider).isEmpty) {
      posToast(context, context.strings.ticketStillOpen);
      return;
    }
    final shift = ref.read(shiftProvider).valueOrNull;
    if (shift == null) {
      router.go(PosRoutes.start);
      return;
    }
    final dialogContext = rootNavigatorKey.currentContext;
    if (dialogContext == null) return;
    final closed = await CloseShiftDialog.show(dialogContext, shift: shift);
    if (closed) router.go(PosRoutes.start);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = context.pos;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: PosSpace.lg),
      child: PosButton(
        key: const Key('till-status-close-shift'),
        label: context.strings.closeShift,
        height: 32,
        fontSize: 12.5,
        foreground: pos.offlinePillText,
        border: Border.all(color: pos.warn),
        onPressed: () => _close(context, ref),
      ),
    );
  }
}

/// XOrder's mark at the foot of every till screen: small, muted, and not a
/// button. The business's own logo is the screen's to show, never this bar's.
class _PoweredBy extends StatelessWidget {
  const _PoweredBy({required this.withLabel});

  final bool withLabel;

  @override
  Widget build(BuildContext context) => Row(
    key: const Key('till-status-brand'),
    mainAxisSize: MainAxisSize.min,
    children: [
      if (withLabel) ...[
        Text(
          context.strings.poweredBy,
          style: PosText.ui(size: 11.5, color: context.pos.muted),
        ),
        const SizedBox(width: PosSpace.sm),
      ],
      const XOrderLogo(height: 22),
    ],
  );
}
