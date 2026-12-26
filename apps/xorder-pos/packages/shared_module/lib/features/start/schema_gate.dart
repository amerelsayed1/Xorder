import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/schema_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/pos_widgets.dart';
import '../../domain/models/schema_check.dart';

/// Where a till stops while this build and its database disagree on the
/// schema (XORD-075): which side to update, and nothing that sells.
///
/// The router sends the till here (`PosRoutes.schema`) from every screen
/// but the back office, and back to Start once the answer is current; see
/// `schemaGate` in `routerProvider` for why it is a route. The back office
/// stays reachable through the Admin Mode chord, because its door is where
/// a till brings a database up to its build.
class SchemaScreen extends ConsumerWidget {
  const SchemaScreen({super.key});

  static const screenKey = Key('schema-gate');
  static const versionsKey = Key('schema-gate-versions');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final found = ref.watch(schemaCheckProvider).valueOrNull;
    if (found == null || found.isCurrent) {
      // The first answer is still on its way, or the router is about to take
      // the till back to Start.
      return ColoredBox(
        color: context.pos.shell,
        child: Center(
          child: CircularProgressIndicator(color: context.pos.accent),
        ),
      );
    }
    return _OutOfStep(
      check: found,
      onCheckAgain: () => ref.invalidate(schemaCheckProvider),
    );
  }
}

class _OutOfStep extends StatelessWidget {
  const _OutOfStep({required this.check, required this.onCheckAgain});

  final SchemaCheck check;
  final VoidCallback onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final pos = context.pos;
    final (title, body) = switch (check.agreement) {
      SchemaAgreement.tillBehind => (
        strings.schemaTillBehindTitle,
        strings.schemaTillBehindBody,
      ),
      SchemaAgreement.databaseBehind => (
        strings.schemaDatabaseBehindTitle,
        strings.schemaDatabaseBehindBody,
      ),
      // Never drawn: the gate lets a current till through. Named so a new
      // agreement is a compile error here rather than a blank screen.
      SchemaAgreement.current => ('', ''),
    };

    return ColoredBox(
      key: SchemaScreen.screenKey,
      color: pos.shell,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(PosSpace.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: PosText.ui(
                    size: 22,
                    weight: FontWeight.w700,
                    color: pos.shellText,
                  ),
                ),
                const SizedBox(height: PosSpace.md),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: PosText.ui(
                    size: 14,
                    color: pos.shellText,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: PosSpace.s28),
                PosButton(
                  label: strings.schemaCheckAgain,
                  height: 56,
                  background: pos.accent,
                  foreground: Colors.white,
                  onPressed: onCheckAgain,
                ),
                const SizedBox(height: PosSpace.s28),
                // For whoever they call: two numbers, mono and left to right
                // in both languages.
                Text(
                  strings.schemaVersions(
                    check.databaseVersion,
                    check.tillVersion,
                  ),
                  key: SchemaScreen.versionsKey,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: PosText.mono(size: 11, color: pos.shellMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
