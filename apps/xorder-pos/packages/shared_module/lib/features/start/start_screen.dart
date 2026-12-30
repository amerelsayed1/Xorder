import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/labels.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/tokens.dart';
import '../../core/ui/widgets/item_name.dart' show scriptDirectionOf;
import '../../core/ui/widgets/pos_widgets.dart';
import '../admin_mode/back_office_contract.dart' show ManagementPane;
import '../../domain/repositories/repositories.dart';
import '../licensing/domain/license.dart';
import '../shift/presentation/shift_dialogs.dart';
import 'database_unavailable.dart';

/// Start screen — whose till this is, and signing in.
///
/// Full-screen shell ground, one centred column at most 520 wide: the
/// business's logo, its name and the sign-in button, then whatever warnings
/// apply (owner, 29 Dec 2026). The branch, the till, the version and XOrder's
/// mark are the status bar's, right below. Tap or Enter signs in (name and
/// PIN). **Signing in does not open a shift**: that is a
/// button on Home, for whoever may (pos-signin-first-home), so a manager can
/// close the day without ever opening a drawer.
class StartScreen extends ConsumerStatefulWidget {
  const StartScreen({
    super.key,
    required this.onStart,
    required this.onManageLicence,
    required this.onManage,
  });

  final VoidCallback onStart;
  final VoidCallback onManageLicence;

  /// A back-office pane, for the warnings that point at one — E-receipts from
  /// a filing problem. The way into the back office itself is the window's
  /// bar and F8, not this screen; backups are said inside it.
  final void Function(ManagementPane pane) onManage;

  @override
  ConsumerState<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends ConsumerState<StartScreen> {
  @override
  void initState() {
    super.initState();
    // Re-read the licence every time this screen is reached, rather than
    // trusting a value cached for the life of the process. This screen is the
    // gate for opening a shift, so a renewal applied five minutes ago has to be
    // visible here without restarting the till.
    Future.microtask(() => ref.invalidate(licenceEntitlementProvider));
    // On a main device, share the licence with its tablets. Here because this
    // is where every main device arrives — after setup, after a renewal, and
    // on the first boot of one installed before tablets could be children.
    // A no-op on a child and on a one-terminal licence; never throws.
    Future.microtask(() => ref.read(siteLicencePublisherProvider).publish());
    // The staff list this screen's sign-in reads is the platform's: a
    // cashier added there should be able to start a shift here without a
    // restart — see the lock screen.
    Future.microtask(() => ref.read(cloudSyncProvider)?.nudge());
  }

  /// Sign in, then go to Home (or straight to selling, for a branch that sells
  /// one way with a shift already open — the router decides).
  ///
  /// **Not gated by the licence.** An expired licence blocks opening the *next
  /// shift*, which is Home's button; a manager must still be able to get in to
  /// cash up, reprint and close the day.
  Future<void> _signIn() async {
    final signedIn = await SignInDialog.show(context);
    if (signedIn && mounted) widget.onStart();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    // Watched though no longer shown, so the menu is loading while the shift
    // is opened rather than after the till is already on screen.
    ref.watch(catalogProvider);
    // The same for the order types: whether this shift goes to the home screen
    // or straight to selling depends on them (pos-home-screen).
    ref.watch(orderTypeConfigProvider);
    ref.watch(branchesProvider);
    // The one place the licence actually gates anything: opening a shift.
    // Never mid-service, and never cash-up — see LicenseEntitlement.
    final licence = ref.watch(licenceEntitlementProvider).valueOrNull;

    return Scaffold(
      backgroundColor: context.pos.shell,
      body: session.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: context.pos.accent),
        ),
        error: (error, _) => DatabaseUnavailable(
          error: error,
          onRetry: () => forgetTillDatabaseReads(ref.invalidate),
        ),
        data: (data) => Shortcuts(
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          },
          child: Actions(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  _signIn();
                  return null;
                },
              ),
            },
            child: Focus(
              autofocus: true,
              // Centred while it fits, scrolled when it does not: a long name
              // with every warning up is taller than a 768-pixel screen. The
              // bar stays in sight then, so nobody misses a warning below.
              child: LayoutBuilder(
                builder: (context, constraints) => RawScrollbar(
                  thumbVisibility: true,
                  radius: Radius.zero,
                  // The palette's own: Material's is near black on the dark
                  // shell, and this bar is what says there is more below.
                  thumbColor: context.pos.shellMuted,
                  // Ours only: a desktop draws a second one by default.
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(scrollbars: false),
                    child: SingleChildScrollView(
                      primary: true,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: PosSpace.s24,
                              ),
                              child: _body(context, data, licence),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    PosSession session,
    LicenseEntitlement? licence,
  ) {
    final strings = context.strings;

    // No licence loaded yet is treated as permitted: a slow read must not look
    // like a lapsed licence.
    final blocked = licence != null && !licence.canOpenShift;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: StartLogo()),
        // The name stays under the logo: it is what the receipt and every other
        // screen call the business, and a logo may be a bare symbol. It reads
        // in its own script's direction, whatever language the till is in.
        Text(
          session.tenantName.toUpperCase(),
          textAlign: TextAlign.center,
          textDirection: scriptDirectionOf(session.tenantName),
          style: PosText.ui(
            size: 34,
            weight: FontWeight.w800,
            color: context.pos.shellText,
          ),
        ),
        const SizedBox(height: PosSpace.s32),
        PosButton(
          key: const Key('start-sign-in'),
          label: strings.signIn,
          height: 72,
          alignLeft: true,
          background: context.pos.accent,
          foreground: Colors.white,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          padding: const EdgeInsets.symmetric(horizontal: PosSpace.xl),
          trailing: KeyChip(strings.enterKeyCap, onShell: true),
          onPressed: _signIn,
        ),
        // The warnings come after the button, so the logo, the name and the
        // button keep their places, and signing in stays on screen, whatever
        // else there is to say.
        //
        // For as long as a technician's "encryption off" is in force, on the
        // screen every shift starts from: an override nobody can see is an
        // override nobody remembers to undo.
        if (ref.watch(deploymentProvider).isInsecureLan) ...[
          const SizedBox(height: PosSpace.lg),
          Container(
            key: const Key('start-insecure-lan'),
            padding: const EdgeInsets.all(PosSpace.md),
            decoration: BoxDecoration(
              color: context.pos.offlinePillBg,
              border: Border.all(color: context.pos.warn),
            ),
            child: Text(
              strings.insecureLanWarning,
              textAlign: TextAlign.center,
              style: PosText.ui(
                size: 12.5,
                color: context.pos.offlinePillText,
                height: 1.5,
              ),
            ),
          ),
        ],
        if (ref.watch(terminalRejectedProvider)) ...[
          const SizedBox(height: PosSpace.lg),
          _terminalRejectedBanner(pos: context.pos),
        ],
        if (licence?.needsAttention ?? false) ...[
          const SizedBox(height: PosSpace.lg),
          _licenceBanner(licence!, pos: context.pos),
          const SizedBox(height: PosSpace.md),
          PosButton(
            label: blocked ? strings.renewLicence : strings.manageLicence,
            background: blocked ? context.pos.accent : context.pos.shellCard,
            foreground: blocked ? Colors.white : context.pos.shellText,
            onPressed: widget.onManageLicence,
          ),
        ],
        if (etaProblemText(strings, ref.watch(etaFilingProblemProvider))
            case final problem?) ...[
          const SizedBox(height: PosSpace.lg),
          Container(
            key: const Key('start-eta-problem'),
            padding: const EdgeInsets.all(PosSpace.md),
            decoration: BoxDecoration(
              color: context.pos.shellDangerBg,
              border: Border.all(color: context.pos.danger),
            ),
            child: Text(
              problem,
              textAlign: TextAlign.center,
              style: PosText.ui(
                size: 12.5,
                color: context.pos.shellDangerText,
                height: 1.5,
              ),
            ),
          ),
          const SizedBox(height: PosSpace.md),
          PosButton(
            key: const Key('start-eta-open'),
            label: strings.etaOpenPane,
            background: context.pos.shellCard,
            foreground: context.pos.shellText,
            onPressed: () => widget.onManage(ManagementPane.eta),
          ),
        ],
      ],
    );
  }

  /// The platform has stopped recognising this till.
  ///
  /// Ranked above the licence banner on purpose: a licence warning is about
  /// permission to sell, this is about the till being orphaned from the
  /// platform entirely, and the operator can act on it (re-pair) without
  /// anyone's approval. The pending count is named explicitly — the whole
  /// failure mode this fixes is a queue growing where nobody looks.
  Widget _terminalRejectedBanner({required PosPalette pos}) {
    final strings = context.strings;
    final queued = ref.watch(pendingSyncCountProvider).valueOrNull ?? 0;

    return Container(
      padding: const EdgeInsets.all(PosSpace.md),
      decoration: BoxDecoration(
        color: pos.shellDangerBg,
        border: Border.all(color: pos.danger),
      ),
      child: Column(
        children: [
          Text(
            strings.terminalRejectedTitle,
            textAlign: TextAlign.center,
            style: PosText.ui(
              size: 13,
              weight: FontWeight.w700,
              color: pos.shellDangerText,
            ),
          ),
          const SizedBox(height: PosSpace.sm),
          Text(
            strings.terminalRejectedBody,
            textAlign: TextAlign.center,
            style: PosText.ui(
              size: 12.5,
              color: pos.shellDangerText,
              height: 1.5,
            ),
          ),
          if (queued > 0) ...[
            const SizedBox(height: PosSpace.sm),
            Text(
              strings.terminalRejectedQueued.replaceFirst('{count}', '$queued'),
              textAlign: TextAlign.center,
              style: PosText.mono(
                size: 12,
                weight: FontWeight.w600,
                color: pos.shellDangerText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _licenceBanner(LicenseEntitlement licence, {required PosPalette pos}) {
    final severe = !licence.canOpenShift;

    return Container(
      padding: const EdgeInsets.all(PosSpace.md),
      decoration: BoxDecoration(
        color: severe ? pos.shellDangerBg : pos.offlinePillBg,
        border: Border.all(color: severe ? pos.danger : pos.warn),
      ),
      child: Text(
        licence.notice?.text(context.strings) ?? '',
        textAlign: TextAlign.center,
        style: PosText.ui(
          size: 12.5,
          color: severe ? pos.shellDangerText : pos.offlinePillText,
          height: 1.5,
        ),
      ),
    );
  }
}

/// The business's own logo at the top of the start screen, at most 200 × 110,
/// with the gap to the name below it.
///
/// **Nothing at all without a logo.** XOrder's mark used to stand here too; it
/// is in the status bar now (owner, 29 Dec 2026), so a business with no logo
/// starts at its name and the gap goes with the picture.
///
/// **It cannot fail the screen.** The logo is read from the till's own database
/// (`businessLogoProvider`, which never throws) and drawn from memory, so there
/// is no network and nothing to wait for; stored bytes that will not decode are
/// the same as no logo. The sign-in button below does not depend on any of it.
class StartLogo extends ConsumerWidget {
  const StartLogo({super.key});

  static const maxSize = Size(200, 110);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logo = ref.watch(businessLogoProvider).valueOrNull;
    if (logo == null) return const SizedBox.shrink();

    // Drawn as it is, with no plate behind it (owner, 26 Oct 2026): the white
    // box around a logo that has its own background looked like a frame on the
    // screen. A transparent PNG with a dark mark is faint on the dark theme;
    // the Settings card still previews on a plate for that reason.
    return Image.memory(
      logo.bytes,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      // Decode at about twice the size it is drawn, not at the pixel size of a
      // 4000-pixel upload.
      cacheWidth: maxSize.width.toInt() * 2,
      // The gap is part of the picture: it appears with the first frame, so a
      // logo that never decodes leaves none.
      frameBuilder: (context, child, frame, _) => frame == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: PosSpace.xl),
              child: ConstrainedBox(
                key: const Key('start-business-logo'),
                constraints: BoxConstraints.loose(maxSize),
                child: child,
              ),
            ),
      errorBuilder: (context, error, stack) => const SizedBox.shrink(),
    );
  }
}
