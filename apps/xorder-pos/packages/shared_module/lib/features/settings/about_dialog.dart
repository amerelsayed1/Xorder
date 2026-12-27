import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/config/app_version.dart';
import '../../core/config/deployment.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/pos_widgets.dart';
import '../../core/ui/widgets/xorder_logo.dart';
import '../../data/postgres/pos_database.dart';

/// About XOrder POS: the product, whose till this is, and — folded away —
/// what support asks for.
///
/// Redesigned 27 Dec 2026 (owner): it read as a table of database facts. Now
/// a branded header (XOrder's mark, the app's name, its version, cloud or
/// offline), the business, branch and device a cashier would recognise, and
/// the technical rows behind "Technical details", closed until somebody opens
/// it. Square and bordered rather than rounded and shadowed: the house rules
/// (radius 0, elevation is a border) win over the brief's "rounded badge" and
/// "subtle elevation".
///
/// Closes by its button, its corner ×, Escape, or a tap outside — the last two
/// are `showDialog`'s own.
class PosAboutDialog extends StatelessWidget {
  const PosAboutDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog<void>(
    context: context,
    builder: (_) => const PosAboutDialog(),
  );

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final pos = context.pos;
    return Dialog(
      backgroundColor: pos.surface,
      shape: RoundedRectangleBorder(
        borderRadius: PosBorders.radius,
        side: pos.resting,
      ),
      insetPadding: const EdgeInsets.all(PosSpace.s24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Stack(
          children: [
            SingleChildScrollView(
              padding: const EdgeInsets.all(PosSpace.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PosAboutDetails(),
                  const SizedBox(height: PosSpace.s24),
                  Text(
                    strings.aboutCopyright(DateTime.now().year),
                    key: const Key('about-copyright'),
                    textAlign: TextAlign.center,
                    style: PosText.ui(size: 12, color: pos.muted),
                  ),
                  const SizedBox(height: PosSpace.lg),
                  Center(
                    child: SizedBox(
                      width: 168,
                      child: PosButton(
                        key: const Key('about-close-button'),
                        label: strings.close,
                        border: Border.fromBorderSide(pos.resting),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            PositionedDirectional(
              top: PosSpace.sm,
              end: PosSpace.sm,
              child: IconButton(
                key: const Key('about-close'),
                tooltip: strings.close,
                icon: Icon(Icons.close, size: 20, color: pos.muted),
                style: IconButton.styleFrom(
                  shape: const RoundedRectangleBorder(
                    borderRadius: PosBorders.radius,
                  ),
                  minimumSize: const Size.square(PosSize.minTouchTarget),
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The About content, without the dialog.
///
/// **One body for two hosts**, so what support reads off the back office's
/// Settings › About is what the till's own dialog says — a second copy would
/// be the one that forgot the device id.
class PosAboutDetails extends ConsumerWidget {
  const PosAboutDetails({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.strings;
    final pos = context.pos;
    final config = ref.watch(deploymentProvider);
    final terminal = ref.watch(terminalProfileProvider);
    final session = ref.watch(sessionProvider).valueOrNull;
    final host = PosDatabase.hostFor(config);
    final offline = config.mode == DeploymentMode.offline;

    final business = <(IconData, String, String, String)>[
      if (session?.tenantName case final name? when name.isNotEmpty)
        (Icons.storefront_outlined, strings.aboutBusiness, name, 'business'),
      if (terminal.branchName case final branch? when branch.isNotEmpty)
        (Icons.location_on_outlined, strings.aboutBranch, branch, 'branch'),
      if (terminal.terminalName case final name? when name.isNotEmpty)
        (Icons.desktop_windows_outlined, strings.aboutDevice, name, 'device'),
    ];

    // Codes, not words: never a password, a token or a connection string —
    // the database's name, host and port and nothing that opens it.
    final technical = <_TechRow>[
      if (terminal.terminalId case final id? when id.isNotEmpty)
        _TechRow(strings.aboutDeviceId, id, copyable: true),
      if (host != null) ...[
        _TechRow(strings.aboutDatabase, config.databaseName),
        _TechRow(strings.aboutDatabaseHost, '$host:${config.databasePort}'),
      ],
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── The product ──────────────────────────────────────────────────
        const SizedBox(height: PosSpace.sm),
        const Center(
          child: XOrderLogo(key: Key('about-xorder-logo'), height: 60),
        ),
        const SizedBox(height: PosSpace.lg),
        Text(
          'XOrder POS',
          textAlign: TextAlign.center,
          style: PosText.ui(size: 26, weight: FontWeight.w800, color: pos.ink),
        ),
        const SizedBox(height: PosSpace.xs),
        Text(
          strings.aboutVersionLine(posAppVersion),
          key: const Key('about-version'),
          textAlign: TextAlign.center,
          style: PosText.ui(size: 15, color: pos.muted),
        ),
        const SizedBox(height: PosSpace.md),
        Center(
          child: Container(
            key: const Key('about-mode'),
            padding: const EdgeInsets.symmetric(
              horizontal: PosSpace.s10,
              vertical: PosSpace.xs,
            ),
            color: pos.accentSoft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  offline ? Icons.lan_outlined : Icons.cloud_outlined,
                  size: 14,
                  color: pos.accent,
                ),
                const SizedBox(width: PosSpace.xs),
                Text(
                  offline ? strings.modeOffline : strings.modeCloud,
                  style: PosText.ui(
                    size: 12,
                    weight: FontWeight.w700,
                    color: pos.ink,
                  ),
                ),
              ],
            ),
          ),
        ),

        // ── Whose till ───────────────────────────────────────────────────
        if (business.isNotEmpty) ...[
          const SizedBox(height: PosSpace.s24),
          Container(
            padding: const EdgeInsets.all(PosSpace.lg),
            decoration: BoxDecoration(
              border: Border.fromBorderSide(pos.hairline),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, (icon, label, value, key))
                    in business.indexed) ...[
                  if (i > 0) const SizedBox(height: PosSpace.s14),
                  Row(
                    key: Key('about-$key'),
                    children: [
                      Icon(icon, size: 20, color: pos.accent),
                      const SizedBox(width: PosSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              style: PosText.ui(size: 12, color: pos.muted),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: PosText.ui(
                                size: 15,
                                weight: FontWeight.w600,
                                color: pos.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],

        // ── For support ──────────────────────────────────────────────────
        if (technical.isNotEmpty) ...[
          const SizedBox(height: PosSpace.md),
          _TechnicalDetails(rows: technical),
        ],
      ],
    );
  }
}

class _TechRow {
  const _TechRow(this.label, this.value, {this.copyable = false});
  final String label;
  final String value;
  final bool copyable;
}

/// Closed until somebody asks: a cashier who opens About sees the product
/// and the shop, not a database host.
class _TechnicalDetails extends StatefulWidget {
  const _TechnicalDetails({required this.rows});
  final List<_TechRow> rows;

  @override
  State<_TechnicalDetails> createState() => _TechnicalDetailsState();
}

class _TechnicalDetailsState extends State<_TechnicalDetails> {
  bool _open = false;
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    setState(() => _copied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final pos = context.pos;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const Key('about-technical'),
            onTap: () => setState(() => _open = !_open),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: PosSize.minTouchTarget,
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 18, color: pos.muted),
                  const SizedBox(width: PosSpace.sm),
                  Expanded(
                    child: Text(
                      strings.aboutTechnical,
                      style: PosText.ui(
                        size: 13.5,
                        weight: FontWeight.w600,
                        color: pos.muted,
                      ),
                    ),
                  ),
                  Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: pos.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          Container(
            key: const Key('about-technical-rows'),
            padding: const EdgeInsets.symmetric(
              horizontal: PosSpace.lg,
              vertical: PosSpace.sm,
            ),
            color: pos.chipBg,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final row in widget.rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: PosSpace.xs),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          row.label,
                          style: PosText.ui(size: 12, color: pos.muted),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            // Left to right in both languages, wrapping at
                            // any character so a long id never pushes the
                            // dialog wider.
                            Expanded(
                              child: SelectableText(
                                row.value,
                                textDirection: TextDirection.ltr,
                                style: PosText.mono(size: 13, color: pos.ink),
                              ),
                            ),
                            if (row.copyable) ...[
                              const SizedBox(width: PosSpace.sm),
                              if (_copied)
                                Text(
                                  strings.aboutCopied,
                                  key: const Key('about-copied'),
                                  style: PosText.ui(
                                    size: 12,
                                    weight: FontWeight.w600,
                                    color: pos.ok,
                                  ),
                                )
                              else
                                IconButton(
                                  key: const Key('about-copy-id'),
                                  tooltip: strings.aboutCopyDeviceId,
                                  icon: Icon(
                                    Icons.copy_outlined,
                                    size: 18,
                                    color: pos.muted,
                                  ),
                                  style: IconButton.styleFrom(
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: PosBorders.radius,
                                    ),
                                  ),
                                  onPressed: () => _copy(row.value),
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
