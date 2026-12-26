import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/pos_widgets.dart';
import '../../domain/models/held_sync.dart';
import '../../domain/models/permissions.dart';
import '../../domain/models/shift.dart' show PosStaff;
import '../../domain/repositories/admin_repositories.dart';
import '../../domain/services/authorization.dart';
import '../admin_mode/admin_messages.dart';

/// The records the drain has held for a person, opened from the cloud till's
/// sync pill (XORD-110).
///
/// They used to be listed in the back office's Sync pane. A cloud till's back
/// office became a signpost to the dashboard (pos-split-apps stage 3) and the
/// list went with it, so a refused sale was held, counted by nobody, and the
/// pill read "Synced" over money the platform never got. The pill is the one
/// thing a cashier and a manager both look at on every screen, the lock screen
/// included — so it is where the count is, and this is what tapping it opens.
/// A route was rejected: it would take the cashier off the sale they were on
/// to read three lines.
///
/// Everybody sees the list; Retry is `terminal.manage`, asked here only to say
/// so up front — [SyncQueueRepository.releaseHeldSync] asks again, on the row
/// as it is now, and audits who released it.
///
/// Read-only on Start and Lock ([canRetry] false): a manual Lock leaves the
/// last person signed in behind it, and a Retry pressed there by whoever walks
/// up would be audited as them.
class HeldSyncDialog extends ConsumerStatefulWidget {
  const HeldSyncDialog({super.key, this.canRetry = true});

  final bool canRetry;

  static Future<void> show(BuildContext context, {bool canRetry = true}) =>
      showDialog<void>(
        context: context,
        builder: (_) => HeldSyncDialog(canRetry: canRetry),
      );

  @override
  ConsumerState<HeldSyncDialog> createState() => _HeldSyncDialogState();
}

class _HeldSyncDialogState extends ConsumerState<HeldSyncDialog> {
  /// Rows with a release in flight, keyed by queue and id — the two outboxes
  /// number their rows independently, so an id alone is not a row.
  final _busy = <(bool, int)>{};

  Future<void> _retry(HeldSyncItem item, PosStaff by) async {
    final strings = context.strings;
    final key = (item.kind.isSale, item.id);
    setState(() => _busy.add(key));

    AdminResult<HeldSyncItem>? result;
    try {
      result = await ref
          .read(syncQueueRepositoryProvider)
          .releaseHeldSync(item, by: by);
    } on Object {
      result = null;
    }
    if (!mounted) return;
    setState(() => _busy.remove(key));

    switch (result) {
      case null:
        posToast(context, strings.heldSyncRetryFailed);
      case AdminResult(:final refusal?):
        posToast(context, AdminText.refusal(strings, refusal));
      case _:
        posToast(context, strings.heldSyncReleased);
        // Kicked rather than awaited: the pass joins one already running, and
        // its outcome reaches every count through `applySyncOutcome`.
        ref.read(cloudSyncProvider)?.kick();
    }
    // Asked again either way: a refusal for "somebody else got there first"
    // means the list on screen is the stale one.
    ref
      ..invalidate(heldSyncItemsProvider)
      ..invalidate(heldSyncCountProvider)
      ..invalidate(pendingSyncCountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final pos = context.pos;
    final items = ref.watch(heldSyncItemsProvider);
    final by = ref.watch(actingStaffProvider);
    final mayRetry =
        widget.canRetry &&
        by != null &&
        Authorization.check(by, PosCapability.terminalManage).isAllowed;

    return Dialog(
      backgroundColor: pos.surface,
      shape: const RoundedRectangleBorder(),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: PosSize.dialogCount),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(context).pop(),
          },
          child: Focus(
            autofocus: true,
            child: Padding(
              padding: const EdgeInsets.all(PosSpace.lg),
              child: Column(
                key: const Key('held-sync'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    strings.heldSyncTitle,
                    style: PosText.ui(
                      size: 18,
                      weight: FontWeight.w800,
                      color: pos.ink,
                    ),
                  ),
                  const SizedBox(height: PosSpace.xs),
                  Text(
                    strings.heldSyncBlurb,
                    style: PosText.ui(size: 12.5, color: pos.muted),
                  ),
                  const SizedBox(height: PosSpace.md),
                  if (items.hasError)
                    Text(
                      strings.syncStatusUnavailable,
                      key: const Key('held-sync-unreadable'),
                      style: PosText.ui(size: 13, color: pos.danger),
                    )
                  else if (items.valueOrNull case final held?) ...[
                    if (held.isEmpty)
                      Text(
                        strings.heldSyncNone,
                        key: const Key('held-sync-none'),
                        style: PosText.ui(size: 13.5, color: pos.muted),
                      )
                    else ...[
                      if (!mayRetry)
                        Padding(
                          padding: const EdgeInsets.only(bottom: PosSpace.md),
                          child: Text(
                            strings.heldSyncNotYours,
                            key: const Key('held-sync-not-yours'),
                            style: PosText.ui(size: 12.5, color: pos.muted),
                          ),
                        ),
                      // Bounded, and scrolls past it: a till with more held
                      // than fits has a fault support should be called about.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 420),
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final item in held)
                              _HeldRow(
                                item: item,
                                busy: _busy.contains((
                                  item.kind.isSale,
                                  item.id,
                                )),
                                onRetry: mayRetry && item.code.releasable
                                    ? () => _retry(item, by)
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: PosSpace.md),
                  PosButton(
                    label: strings.close,
                    border: Border.fromBorderSide(pos.resting),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One held record: what it is, which one, why, and what support will ask
/// for. Copied from the back office's Sync pane row it replaces on a cloud
/// till, so a manager who knew that one reads this one the same way.
class _HeldRow extends StatelessWidget {
  const _HeldRow({required this.item, required this.busy, this.onRetry});

  final HeldSyncItem item;
  final bool busy;

  /// Null disables the button rather than hiding it: the person can see the
  /// record is stuck and that somebody else has to press it.
  final VoidCallback? onRetry;

  /// A code, not a word: mono and left to right in both languages.
  static Widget _mono(String text, Color color, {Key? key}) => Text(
    text,
    key: key,
    textDirection: TextDirection.ltr,
    style: PosText.mono(size: 12.5, color: color),
  );

  static String _stamp(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    final local = at.toLocal();
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final pos = context.pos;
    final reference = item.reference ?? item.sourceId?.toString();
    final row = item.kind.isSale ? 'sale' : 'event';

    return Container(
      key: Key('held-$row-${item.id}'),
      margin: const EdgeInsets.only(bottom: PosSpace.sm),
      padding: const EdgeInsets.all(PosSpace.md),
      // Elevation is a border here, as everywhere.
      decoration: BoxDecoration(border: Border.fromBorderSide(pos.resting)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: PosSpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      AdminText.heldSyncKind(strings, item.kind),
                      style: PosText.ui(
                        size: 13,
                        weight: FontWeight.w700,
                        color: pos.ink,
                      ),
                    ),
                    if (reference != null)
                      _mono(
                        reference,
                        pos.ink,
                        key: const Key('held-reference'),
                      ),
                    _mono(_stamp(item.quarantinedAt), pos.muted),
                  ],
                ),
                const SizedBox(height: PosSpace.xs),
                Text(
                  AdminText.quarantineCode(strings, item.code),
                  key: const Key('held-reason'),
                  style: PosText.ui(size: 13, color: pos.danger, height: 1.4),
                ),
                const SizedBox(height: PosSpace.xs),
                Wrap(
                  spacing: PosSpace.md,
                  children: [
                    if (item.rawCode case final code?) _mono(code, pos.muted),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${strings.heldSyncAttempts} ',
                          style: PosText.ui(size: 12.5, color: pos.muted),
                        ),
                        _mono('${item.attempts}', pos.muted),
                      ],
                    ),
                  ],
                ),
                // The platform's words, or the drain's, untranslated: it is
                // the sentence support asks to have read out, and a
                // translation of it would be a paraphrase.
                if (item.lastError case final error? when error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: PosSpace.xs),
                    child: Text(
                      error,
                      key: const Key('held-error'),
                      textDirection: TextDirection.ltr,
                      style: PosText.ui(
                        size: 12.5,
                        color: pos.body,
                        height: 1.4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: PosSpace.md),
          PosButton(
            key: Key('held-retry-$row-${item.id}'),
            label: strings.heldSyncRetry,
            border: Border.fromBorderSide(pos.resting),
            padding: const EdgeInsets.symmetric(horizontal: PosSpace.lg),
            onPressed: busy ? null : onRetry,
          ),
        ],
      ),
    );
  }
}
