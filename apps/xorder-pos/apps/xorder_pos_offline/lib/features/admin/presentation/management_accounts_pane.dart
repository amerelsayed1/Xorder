import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_module/app/providers.dart';
import 'package:shared_module/core/l10n/app_strings.dart';
import 'package:shared_module/core/ui/theme.dart';
import 'package:shared_module/core/ui/tokens.dart';
import 'package:shared_module/core/ui/widgets/mono_amount.dart';
import 'package:shared_module/core/ui/widgets/pos_widgets.dart';
import 'package:shared_module/domain/models/financial_account.dart';
import 'package:shared_module/domain/models/permissions.dart';
import 'package:shared_module/domain/models/shift.dart';
import 'package:shared_module/domain/models/tender_method.dart';
import 'package:shared_module/domain/repositories/admin_repositories.dart';
import 'package:shared_module/domain/repositories/repositories.dart' show PosBranch;
import 'package:shared_module/features/admin_mode/admin_messages.dart';
import 'admin_pane_bits.dart';
import 'financial_account_dialog.dart';

/// Finance › Accounts (XORD-015, stage 1): where the business keeps its money,
/// which accounts each payment method may pay into, and which of them is its
/// default (payment-method-multiple-accounts).
///
/// **Nothing is booked to an account.** No sale, refund, shift or report reads
/// any of this yet; the pane says so, because an owner who sees "Bank — CIB"
/// next to "Card" will reasonably assume the card takings are being tracked
/// there, and they are not until stage 2.
///
/// Authored here on an offline till only. On a cloud till the platform is the
/// author: `BootstrapSeeder` replaces these rows from the bundle, so an account
/// made here would last until the next sync. The pane lists them, operates
/// nothing and says where they come from — the same rule and the same notice as
/// the payment methods. Absent rather than disabled: no button that lies.
class ManagementAccountsPane extends ConsumerStatefulWidget {
  const ManagementAccountsPane({required this.admin, super.key});

  /// The person in Admin Mode.
  final PosStaff admin;

  /// Read off the pane itself, like Settlements, so the bar can never ask less
  /// than the pane does. The repository refuses without it too.
  static const requires = {PosCapability.financeAccounts};

  @override
  ConsumerState<ManagementAccountsPane> createState() =>
      _ManagementAccountsPaneState();
}

class _ManagementAccountsPaneState
    extends ConsumerState<ManagementAccountsPane> {
  bool _busy = false;
  String? _note;

  void _reload() {
    ref
      ..invalidate(financialAccountsProvider)
      ..invalidate(tenderAccountDefaultsProvider)
      ..invalidate(tenderAccountLinksProvider);
  }

  Future<void> _edit(
    FinancialAccount? account,
    List<PosBranch> branches,
  ) async {
    final repository = ref.read(financialAccountsAdminRepositoryProvider);
    if (repository == null) return;

    // A refused rule reopens the dialog on what was typed, with the reason
    // inside it, instead of closing it and making the person retype.
    var draft = account;
    String? notice;
    while (true) {
      final edited = await FinancialAccountDialog.show(
        context,
        account: draft,
        branches: branches,
        notice: notice,
      );
      if (edited == null || !mounted) return;

      setState(() => _busy = true);
      final AdminResult<FinancialAccount> result;
      try {
        result = await repository.saveAccount(edited, by: widget.admin);
      } finally {
        // Whatever happened, the pane must not stay locked.
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted) return;

      if (result.succeeded) {
        setState(() => _note = null);
        _reload();
        return;
      }

      final refusal = result.refusal!;
      // Only a broken rule is worth another go in the dialog; anything else
      // (not allowed, no credential, edited elsewhere) is said on the pane.
      if (refusal is! AccountRefused) {
        setState(() => _note = AdminText.refusal(context.strings, refusal));
        return;
      }
      draft = edited;
      notice = AdminText.refusal(context.strings, refusal);
    }
  }

  Future<void> _setDefault(
    TenderMethod method,
    int? branchId,
    int? accountId,
  ) async {
    final repository = ref.read(financialAccountsAdminRepositoryProvider);
    if (repository == null || _busy) return;

    setState(() => _busy = true);
    final AdminResult<TenderAccountDefault?> result;
    try {
      result = await repository.setDefault(
        tenderTypeId: method.id,
        branchId: branchId,
        accountId: accountId,
        by: widget.admin,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;

    setState(() {
      _note = result.succeeded
          ? null
          : AdminText.refusal(context.strings, result.refusal!);
    });
    if (result.succeeded) _reload();
  }

  /// Replace the set of accounts [method] may pay into, [shown] being the set
  /// on screen.
  Future<void> _setLinks(
    TenderMethod method,
    Set<int> shown,
    List<int> accountIds,
  ) async {
    final repository = ref.read(financialAccountsAdminRepositoryProvider);
    if (repository == null || _busy) return;

    setState(() => _busy = true);
    final AdminResult<List<TenderAccountLink>> result;
    try {
      result = await repository.setLinks(
        tenderTypeId: method.id,
        expected: shown,
        accountIds: accountIds,
        by: widget.admin,
      );
      if (mounted) {
        // Refused or not, show what is stored now, and stay busy until it is
        // here: the next press is built on it. A failed read is said by the
        // pane itself.
        _reload();
        await ref
            .read(tenderAccountLinksProvider.future)
            .then<void>((_) {}, onError: (_) {});
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;

    setState(() {
      _note = result.succeeded
          ? null
          : AdminText.refusal(context.strings, result.refusal!);
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final palette = context.pos;
    final authors = ref.watch(financialAccountsAdminRepositoryProvider) != null;
    final branches =
        ref.watch(accountBranchesProvider).asData?.value ?? const <PosBranch>[];
    final accountsAsync = ref.watch(financialAccountsProvider);
    final defaults =
        ref.watch(tenderAccountDefaultsProvider).asData?.value ?? const [];
    // Null until read, or when the read failed: "none linked" is an answer,
    // and must not be given for either.
    final linksAsync = ref.watch(tenderAccountLinksProvider);
    final links = linksAsync.asData?.value;
    final methods = [
      for (final m
          in ref.watch(tenderTypesAllProvider).asData?.value ??
              const <TenderMethod>[])
        if (m.isActive) m,
    ];

    return ListView(
      padding: const EdgeInsets.all(PosSpace.xl),
      children: [
        if (!authors) ...[
          PlatformOwnedNotice(text: strings.accountsComeFromPlatform),
          const SizedBox(height: PosSpace.xl),
        ],
        PaneSection(
          title: strings.paneFinanceAccounts,
          hint: strings.financeAccountsBlurb,
        ),
        ...accountsAsync.when(
          loading: () => const [SizedBox(height: 40)],
          error: (error, _) => [
            Text('$error', style: PosText.ui(size: 13, color: palette.danger)),
          ],
          data: (accounts) => [
            if (accounts.isEmpty) ...[
              Text(
                strings.accountsNone,
                key: const Key('accounts-none'),
                style: PosText.ui(
                  size: 13.5,
                  weight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: PosSpace.xs),
              Text(
                strings.accountsNoneHint,
                style: PosText.ui(size: 12.5, color: palette.muted),
              ),
            ],
            for (final account in accounts)
              _AccountRow(
                account: account,
                branches: branches,
                onEdit: authors && !_busy
                    ? () => _edit(account, branches)
                    : null,
              ),
            if (_note != null) ...[
              const SizedBox(height: PosSpace.md),
              Text(
                _note!,
                key: const Key('accounts-note'),
                style: PosText.ui(size: 12.5, color: palette.danger),
              ),
            ],
            if (authors) ...[
              const SizedBox(height: PosSpace.md),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: PosButton(
                  key: const Key('account-new'),
                  label: strings.accountsAdd,
                  border: Border.fromBorderSide(palette.resting),
                  onPressed: _busy ? null : () => _edit(null, branches),
                ),
              ),
            ],
            const SizedBox(height: PosSpace.xl),
            PaneSection(
              title: strings.accountsDefaultsTitle,
              hint: strings.accountsDefaultsHint,
            ),
            if (methods.isEmpty)
              Text(
                strings.accountsNoMethods,
                style: PosText.ui(size: 12.5, color: palette.muted),
              ),
            if (linksAsync.hasError)
              Text(
                '${linksAsync.error}',
                key: const Key('links-error'),
                style: PosText.ui(size: 13, color: palette.danger),
              ),
            if (links != null)
              for (final method in methods)
                _DefaultsRow(
                  method: method,
                  accounts: [
                    for (final a in accounts)
                      if (a.isActive) a,
                  ],
                  allAccounts: accounts,
                  defaults: defaults,
                  linkedIds: AccountRules.linkedAccountIds(
                    links,
                    tenderTypeId: method.id,
                  ),
                  branches: branches,
                  authors: authors,
                  onPick: authors && !_busy
                      ? (branch, id) => _setDefault(method, branch, id)
                      : null,
                  onLink: authors && !_busy
                      ? (shown, ids) => _setLinks(method, shown, ids)
                      : null,
                ),
          ],
        ),
      ],
    );
  }
}

/// One account, as the pane lists them.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.account,
    required this.branches,
    required this.onEdit,
  });

  final FinancialAccount account;
  final List<PosBranch> branches;

  /// Null while saving, and on a terminal whose accounts belong to the
  /// platform.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final palette = context.pos;

    final where = account.branchId == null
        ? strings.accountAllBranches
        : branches
                  .where((b) => b.id == account.branchId)
                  .map((b) => b.name)
                  .firstOrNull ??
              '#${account.branchId}';

    return InkWell(
      key: Key('account-${account.id}'),
      onTap: onEdit,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: PosSpace.sm),
        decoration: BoxDecoration(
          border: BorderDirectional(bottom: palette.hairline),
        ),
        child: Opacity(
          // A switched-off account stays listed, greyed: whoever turned it off
          // needs a way to turn it back on.
          opacity: account.isActive ? 1 : 0.5,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  account.name,
                  style: PosText.ui(size: 13.5, color: palette.ink),
                ),
              ),
              if (!account.isActive)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: PosSpace.sm),
                  child: Text(
                    strings.tenderRetired,
                    style: PosText.ui(size: 11.5, color: palette.muted),
                  ),
                ),
              Text(
                '${accountKindName(strings, account.kind)} · $where',
                style: PosText.ui(size: 12, color: palette.muted),
              ),
              if (account.referenceLabel != null) ...[
                const SizedBox(width: PosSpace.sm),
                MonoCode(account.referenceLabel!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Where one payment method pays in: the accounts it may use, then which of
/// them is the default — for the business and, when there is more than one
/// branch, per branch.
class _DefaultsRow extends StatelessWidget {
  const _DefaultsRow({
    required this.method,
    required this.accounts,
    required this.allAccounts,
    required this.defaults,
    required this.linkedIds,
    required this.branches,
    required this.authors,
    required this.onPick,
    required this.onLink,
  });

  final TenderMethod method;

  /// Active accounts, the ones that can be chosen.
  final List<FinancialAccount> accounts;

  /// All of them, so a choice that has since been switched off still shows by
  /// name rather than as a missing selection.
  final List<FinancialAccount> allAccounts;
  final List<TenderAccountDefault> defaults;

  /// The accounts this method may pay into. Its default is one of them.
  final Set<int> linkedIds;
  final List<PosBranch> branches;

  /// Whether this till may author at all. False is the answer in words, with
  /// nothing to press.
  final bool authors;

  /// Null when this till may not author, and while a save is running.
  final void Function(int? branchId, int? accountId)? onPick;

  /// Saves the method's whole set of accounts, with the set it was built on.
  /// Null as for [onPick].
  final void Function(Set<int> shown, List<int> accountIds)? onLink;

  int? _current(int? branchId) => defaults
      .where((d) => d.tenderTypeId == method.id && d.branchId == branchId)
      .map((d) => d.accountId)
      .firstOrNull;

  /// The accounts the method may use, and the ones that can be added.
  Widget _links(BuildContext context) {
    final strings = context.strings;
    final palette = context.pos;

    // From every account, so one that was since switched off still shows.
    final linked = [
      for (final a in allAccounts)
        if (linkedIds.contains(a.id)) a,
    ];
    final addable = [
      for (final a in accounts)
        if (!linkedIds.contains(a.id) &&
            AccountRules.linkProblem(a, method: method.kind) == null)
          a,
    ];

    // A branch's own account says whose it is: it is offered there only.
    String named(FinancialAccount a) {
      final branch = branches.where((b) => b.id == a.branchId).firstOrNull;
      return branch == null ? a.name : '${a.name} · ${branch.name}';
    }

    if (!authors) {
      return Padding(
        padding: const EdgeInsets.only(top: PosSpace.xs),
        child: Text(
          '${strings.accountsLinked}: '
          '${linked.isEmpty ? strings.accountsNoneLinked : linked.map(named).join(strings.languageCode == 'ar' ? '، ' : ', ')}',
          key: Key('links-text-${method.id}'),
          style: PosText.ui(size: 12.5, color: palette.body),
        ),
      );
    }

    Widget linkedChip(FinancialAccount a) {
      final isDefault = defaults.any(
        (d) => d.tenderTypeId == method.id && d.accountId == a.id,
      );
      final matches = AccountRules.fits(method.kind, a.kind);
      final label = matches
          ? named(a)
          : '${named(a)} · ${strings.accountsNotMatching}';

      // The default cannot be removed until another is chosen, so it carries
      // the word and no control.
      if (isDefault) {
        return Container(
          key: Key('linked-${method.id}-${a.id}'),
          constraints: const BoxConstraints(minHeight: PosSize.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: PosSpace.s14,
            vertical: PosSpace.sm,
          ),
          decoration: BoxDecoration(
            border: matches
                ? Border.fromBorderSide(palette.resting)
                : Border.all(color: palette.danger),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  '$label · ${strings.accountsIsDefault}',
                  style: PosText.ui(
                    size: 13.5,
                    color: matches ? palette.ink : palette.danger,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      return Tooltip(
        message: strings.accountsUnlink(a.name),
        child: PosButton(
          key: Key('unlink-${method.id}-${a.id}'),
          label: label,
          foreground: matches ? null : palette.danger,
          border: Border.fromBorderSide(palette.resting),
          trailing: Icon(Icons.close, size: 16, color: palette.muted),
          onPressed: onLink == null
              ? null
              : () => onLink!(linkedIds, [
                  for (final id in linkedIds)
                    if (id != a.id) id,
                ]),
        ),
      );
    }

    Widget row(String label, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: PosSpace.xs),
      child: Wrap(
        spacing: PosSpace.sm,
        runSpacing: PosSpace.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, style: PosText.ui(size: 12.5, color: palette.muted)),
          ...children,
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(strings.accountsLinked, [
          for (final a in linked) linkedChip(a),
          if (linked.isEmpty)
            Text(
              strings.accountsNoneLinked,
              key: Key('links-none-${method.id}'),
              style: PosText.ui(size: 12.5, color: palette.body),
            ),
        ]),
        if (addable.isNotEmpty)
          row(strings.accountsLinkAdd, [
            for (final a in addable)
              PosButton(
                key: Key('link-${method.id}-${a.id}'),
                label: '+ ${named(a)}',
                border: Border.fromBorderSide(palette.resting),
                onPressed: onLink == null
                    ? null
                    : () => onLink!(linkedIds, [...linkedIds, a.id]),
              ),
          ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.strings;
    final palette = context.pos;

    Widget scope({
      required int? branchId,
      required String label,
      required List<FinancialAccount> choices,
      required String noneLabel,
    }) {
      final current = _current(branchId);
      final currentAccount = allAccounts
          .where((a) => a.id == current)
          .firstOrNull;
      final currentName = currentAccount?.name;

      // **Only accounts of a kind this method pays into** (owner, 26 Oct 2026):
      // cash into a cash account, a card into a bank, a wallet into a wallet.
      final ofKind = [
        for (final a in choices)
          if (AccountRules.fits(method.kind, a.kind)) a,
      ];
      // And only the ones linked to it: the default is chosen among those.
      final fitting = [
        for (final a in ofKind)
          if (linkedIds.contains(a.id)) a,
      ];
      // A pairing saved before the rule is kept and shown as not matching, never
      // cleared behind anybody's back; it is replaced by a fitting account, or
      // by none.
      final mismatch =
          currentAccount != null &&
          !AccountRules.fits(method.kind, currentAccount.kind);
      final needed = AccountRules.kindsFor(method.kind);

      Widget chip(int? id, String text) {
        final selected = current == id;
        return PosButton(
          key: Key('default-${method.id}-${branchId ?? 'all'}-${id ?? 'none'}'),
          label: text,
          background: selected ? palette.ink : Colors.transparent,
          foreground: selected ? Colors.white : null,
          border: Border.fromBorderSide(palette.resting),
          onPressed: onPick == null || selected
              ? null
              : () => onPick!(branchId, id),
        );
      }

      // Read-only (cloud): the answer in words, no chips to press.
      if (!authors) {
        return Padding(
          padding: const EdgeInsets.only(top: PosSpace.xs),
          child: Wrap(
            spacing: PosSpace.xs,
            children: [
              Text(
                '$label: ${currentName ?? noneLabel}',
                key: Key('default-text-${method.id}-${branchId ?? 'all'}'),
                style: PosText.ui(size: 12.5, color: palette.body),
              ),
              if (mismatch)
                Text(
                  '· ${strings.accountsNotMatching}',
                  key: Key(
                    'default-mismatch-${method.id}-${branchId ?? 'all'}',
                  ),
                  style: PosText.ui(size: 12.5, color: palette.danger),
                ),
            ],
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(top: PosSpace.xs),
        child: Wrap(
          spacing: PosSpace.sm,
          runSpacing: PosSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: PosText.ui(size: 12.5, color: palette.muted)),
            chip(null, noneLabel),
            if (mismatch)
              Container(
                key: Key(
                  'default-mismatch-${method.id}-${branchId ?? 'all'}',
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: PosSpace.md,
                  vertical: PosSpace.sm,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: palette.danger),
                ),
                child: Text(
                  '${currentAccount.name} · ${strings.accountsNotMatching}',
                  style: PosText.ui(size: 12.5, color: palette.danger),
                ),
              ),
            for (final a in fitting) chip(a.id, a.name),
            if (ofKind.isNotEmpty && linkedIds.isEmpty && branchId == null)
              Text(
                key: Key('default-link-first-${method.id}'),
                strings.accountsLinkFirst,
                style: PosText.ui(size: 12, color: palette.muted),
              ),
            if (ofKind.isEmpty && needed != null)
              Text(
                key: Key('default-none-fit-${method.id}-${branchId ?? 'all'}'),
                strings.accountsNoMatchingKind(
                  [for (final kind in needed) accountKindName(strings, kind)]
                      .join(' / '),
                ),
                style: PosText.ui(size: 12, color: palette.muted),
              ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(vertical: PosSpace.sm),
      decoration: BoxDecoration(
        border: BorderDirectional(bottom: palette.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            method.displayName(strings.languageCode),
            style: PosText.ui(size: 13.5, color: palette.ink),
          ),
          _links(context),
          // A business-wide default must be an account the whole business
          // shares; a branch's own account can only serve that branch.
          scope(
            branchId: null,
            label: branches.length > 1
                ? strings.accountsPaysIntoAll
                : strings.accountsPaysInto,
            choices: [
              for (final a in accounts)
                if (a.branchId == null) a,
            ],
            noneLabel: strings.accountsNoAccount,
          ),
          if (branches.length > 1)
            for (final branch in branches)
              scope(
                branchId: branch.id,
                label: branch.name,
                choices: [
                  for (final a in accounts)
                    if (a.branchId == null || a.branchId == branch.id) a,
                ],
                noneLabel: strings.accountsSameAsAll,
              ),
        ],
      ),
    );
  }
}
