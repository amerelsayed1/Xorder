import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xorder_waiter_link/xorder_waiter_link.dart';

import '../state.dart';
import '../strings.dart';
import '../theme.dart';
import 'item_sheet.dart';
import 'widgets.dart';

/// One table's check: the menu to add from, the lines, and "send to kitchen"
/// (design §5.4–5.5).
///
/// Every change is a request: the till applies it with its own ticket rules
/// and sends back the check it now holds, priced. Whatever is done while one is
/// on its way waits its turn (XORD-112, XORD-161), and the table stays open
/// until it is saved. A table changed on another device meanwhile comes back as
/// the current check and the waiter redoes the change (XORD-044) — nothing is
/// merged behind their back, and nothing is dropped without naming it.
///
/// On a phone the menu and the check are two tabs with a sticky bar under the
/// menu; on a tablet they sit side by side. The bar never sends: sending is a
/// decision taken while looking at the lines.
class CheckScreen extends ConsumerStatefulWidget {
  const CheckScreen({required this.table, super.key});

  final WaiterTable table;

  @override
  ConsumerState<CheckScreen> createState() => _CheckScreenState();
}

/// One thing the waiter did that is not on the till's check yet.
class _Change {
  const _Change(this.op) : line = null, ops = const [];

  /// What was saved for [line], as it read on the sheet.
  const _Change.line(WaiterLine this.line, this.ops) : op = null;

  /// An added item, or the guest count.
  final WaiterOp? op;
  final WaiterLine? line;
  final List<WaiterOp> ops;

  WaiterAdd? get add => switch (op) { final WaiterAdd a => a, _ => null };

  /// What to ask of the till, given the check it holds now.
  ///
  /// The sheet sends a difference, but the waiter saved a number: a tap that
  /// went ahead may have added to the line since, so the difference is taken
  /// again from what is there.
  List<WaiterOp> against(WaiterCheck check) {
    final line = this.line;
    if (line == null) return [?op];
    final now = check.lines.where((l) => l.isDraft && _lineId(l) == _lineId(line)).firstOrNull;
    return [
      for (final op in ops)
        if (op is WaiterChangeQuantity && now != null) ...[
          if (line.quantity + op.delta != now.quantity)
            WaiterChangeQuantity(lineKey: op.lineKey, lineId: op.lineId, delta: line.quantity + op.delta - now.quantity),
        ] else
          op,
    ];
  }
}

/// The till's id for a line, or its key from a server that sends none.
String _lineId(WaiterLine l) => l.id ?? l.key;

class _CheckScreenState extends ConsumerState<CheckScreen> with SingleTickerProviderStateMixin {
  WaiterCheck? _check;
  String? _error;
  bool _busy = false;

  /// What the waiter did and is not yet on the check, oldest first: items
  /// tapped (XORD-112), and notes, quantities, removals and the guest count
  /// (XORD-161: an allergy note saved during a request was dropped).
  ///
  /// Every tap is a round trip to the till, and a busy waiter taps the next
  /// item before the last one is back. The second tap used to be dropped with
  /// nothing on screen to say so — the waiter believed two teas were on the
  /// table and one was. Queued instead, and sent together as soon as the
  /// request ahead of them returns, against the version it returned: sent at
  /// once, each would carry the version the first one is about to change and
  /// the till would refuse the waiter's own second tap as "changed elsewhere".
  /// The alternative, blocking the menu while a request is out, still loses
  /// the tap — it just loses it on a greyed tile.
  final List<_Change> _pending = [];

  /// Whether [_pump] is running, so a request finishing elsewhere does not
  /// start a second one over the same queue.
  bool _pumping = false;

  /// Back was pressed with something still to save: the table closes itself
  /// when that is done, and stays open when it fails.
  bool _leaving = false;
  int? _category;
  String _query = '';
  late final TabController _tabs = TabController(length: 2, vsync: this);

  WaiterClient get _client => ref.read(waiterAppProvider.notifier).client;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final check = await _client.check(widget.table.id);
      if (mounted) {
        setState(() {
          _check = check;
          _error = null;
        });
      }
    } on WaiterLinkFailure catch (e) {
      await _fail(e);
    }
  }

  /// Say what went wrong. [lost] is what the waiter did that is not on the
  /// check because of it; it is said even when the app has to leave the table.
  Future<void> _fail(WaiterLinkFailure e, {List<_Change> lost = const []}) async {
    _leaving = false;
    final app = ref.read(waiterAppProvider.notifier);
    if (await app.absorb(e)) {
      if (mounted && lost.isNotEmpty) await _tellLost(e, lost);
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      return;
    }
    if (!mounted) return;
    final s = WaiterStrings.of(context);
    if (_check == null) {
      setState(() => _error = s.failure(e));
    } else if (lost.any((c) => c.add == null)) {
      unawaited(_tellLost(e, lost));
    } else {
      _say([s.failure(e), if (lost.isNotEmpty) s.itemsNotAdded(lost.length)].join(' '), danger: true);
    }
  }

  /// A note, a quantity, a removal or a guest count did not get through. It
  /// waits for an answer instead of fading: the note may be an allergy.
  Future<void> _tellLost(WaiterLinkFailure e, List<_Change> lost) {
    final s = WaiterStrings.of(context);
    // No readable answer: the change may be on the check all the same.
    final unsure = e.status == 0;
    final adds = lost.where((c) => c.add != null).length;
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const Key('not-saved'),
        scrollable: true,
        title: Text(unsure ? s.maybeNotSaved : s.notSaved),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.failure(e), style: WaiterText.body()),
            for (final change in lost)
              if (change.add == null)
                Padding(
                  padding: const EdgeInsets.only(top: WaiterSpace.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (change.line case final line?) Text(line.name.pick(arabic: s.arabic), style: WaiterText.itemTitle()),
                      for (final op in [?change.op, ...change.ops]) Text(_describe(s, change.line, op), style: WaiterText.body()),
                    ],
                  ),
                ),
            if (adds > 0)
              Padding(padding: const EdgeInsets.only(top: WaiterSpace.md), child: Text(s.itemsNotAdded(adds), style: WaiterText.body())),
            if (unsure)
              Padding(padding: const EdgeInsets.only(top: WaiterSpace.md), child: Text(s.checkBeforeRedo, style: WaiterText.body())),
          ],
        ),
        actions: [
          FilledButton(key: const Key('not-saved-ok'), onPressed: () => Navigator.pop(context), child: Text(s.understood)),
        ],
      ),
    );
  }

  static String _describe(WaiterStrings s, WaiterLine? line, WaiterOp op) => switch (op) {
    WaiterSetNote(:final note) => note.isEmpty ? s.noteRemoved : '${s.note}: $note',
    WaiterChangeQuantity(:final delta) => '${s.quantity}: ${(line?.quantity ?? 0) + delta}',
    WaiterRemoveLine() => s.removeLine,
    WaiterSetGuests(:final guests) => '${s.guestsLabel}: $guests',
    WaiterAdd() || WaiterSendRound() => '',
  };

  void _say(String message, {bool danger = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        backgroundColor: danger ? WaiterColors.danger : WaiterColors.ink,
      ));
  }

  /// Send [ops] against the check on screen. Null when the till took them,
  /// otherwise why not; the caller says it.
  Future<WaiterLinkFailure?> _apply(List<WaiterOp> ops) async {
    setState(() => _busy = true);
    try {
      final next = await _client.apply(tableId: widget.table.id, version: _check!.version, ops: ops);
      if (mounted) setState(() => _check = next);
      return null;
    } on WaiterCheckChanged catch (e) {
      if (mounted) setState(() => _check = e.current);
      return e;
    } on WaiterLinkFailure catch (e) {
      return e;
    } on WaiterWireError {
      // An answer this phone cannot read says nothing about what was saved.
      return const WaiterLinkFailure(WaiterError.badRequest, 0);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Queue [change] and send the queue when nothing else is out.
  void _enqueue(_Change change) {
    setState(() => _pending.add(change));
    _pump();
  }

  /// Send the queue in order until it is empty: items tapped one after the
  /// other in one request, any other change in its own. A failure drops the
  /// rest: those were made against a check that is not the one now on screen,
  /// and the waiter is told which did not go.
  Future<void> _pump() async {
    if (_pumping || _busy || _pending.isEmpty || _check == null) return;
    _pumping = true;
    try {
      while (mounted && _pending.isNotEmpty) {
        final adds = _pending.takeWhile((c) => c.add != null).length;
        final batch = _pending.sublist(0, adds == 0 ? 1 : adds);
        final ops = [for (final change in batch) ...change.against(_check!)];
        final failure = ops.isEmpty ? null : await _apply(ops);
        if (!mounted) return;
        if (failure == null) {
          setState(() => _pending.removeRange(0, batch.length));
          continue;
        }
        return await _afterRequest(failure);
      }
    } finally {
      _pumping = false;
    }
    _leaveWhenSaved();
  }

  void _leaveWhenSaved() {
    if (!mounted || !_leaving || _busy || _pending.isNotEmpty) return;
    _leaving = false;
    // Something was opened on top since: the waiter is still here.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    Navigator.of(context).pop();
  }

  /// Back, while something is still on its way to the till.
  void _waitToLeave() {
    _leaving = true;
    _say(WaiterStrings.of(context).savingThenClose);
  }

  Future<void> _add(WaiterProduct product, WaiterMenu menu) async {
    final groups = menu.groupsOf(product);
    if (groups.isEmpty) {
      _enqueue(_Change(WaiterAdd(productId: product.id)));
      return;
    }
    final choice = await ItemSheet.show(context, product: product, groups: groups, currency: menu.currency);
    if (choice == null || !mounted) return;
    _enqueue(
      _Change(WaiterAdd(productId: product.id, modifierIds: choice.modifierIds, quantity: choice.quantity, note: choice.note)),
    );
  }

  /// POS-BE-038: the waiter looked at a flagged diner round. Harmless to
  /// repeat; the reply is the table's check, which replaces the one on screen.
  Future<void> _checkRound(int round) async {
    if (_busy) return;
    WaiterLinkFailure? failure;
    setState(() => _busy = true);
    try {
      final next = await _client.checkRound(tableId: widget.table.id, round: round);
      if (mounted) setState(() => _check = next);
    } on WaiterLinkFailure catch (e) {
      failure = e;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _afterRequest(failure);
  }

  Future<void> _send() async {
    if (_busy || _pending.isNotEmpty) return;
    final failure = await _apply(const [WaiterSendRound()]);
    if (failure == null && mounted) _say(WaiterStrings.of(context).roundSent);
    await _afterRequest(failure);
  }

  /// A request that was not the queue's own is back: what was done meanwhile
  /// goes now, or is dropped and named with the failure.
  Future<void> _afterRequest(WaiterLinkFailure? failure) async {
    if (!mounted) return;
    if (failure == null) {
      await _pump();
      return _leaveWhenSaved();
    }
    final lost = List<_Change>.of(_pending);
    setState(_pending.clear);
    await _fail(failure, lost: lost);
  }

  /// Lines with a change still on its way: they show the old text until the
  /// till answers, so they say so and are not opened again on it.
  Set<String> get _saving => {
    for (final change in _pending)
      if (change.line case final line?) _lineId(line),
  };

  Future<void> _editLine(WaiterLine line) async {
    if (_saving.contains(_lineId(line))) return;
    if (!line.isDraft) {
      _say(WaiterStrings.of(context).lineSent);
      return;
    }
    final ops = await LineSheet.show(context, line: line);
    if (ops != null && ops.isNotEmpty && mounted) _enqueue(_Change.line(line, ops));
  }

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final menu = ref.watch(menuProvider);
    final check = _check;
    final liveLines = check?.lines.where((l) => l.stage != WaiterLineStage.voided).length ?? 0;
    final subtitle = dotJoin([widget.table.area, if (check?.guests != null) s.guests(check!.guests!)]);

    final Widget body;
    if (_error != null && check == null) {
      body = EmptyState(_error!, actionLabel: s.retry, onAction: _load);
    } else if (check == null || !menu.hasValue) {
      body = menu.hasError
          ? EmptyState(
              menu.error is WaiterLinkFailure ? s.failure(menu.error! as WaiterLinkFailure) : s.tillProblem,
              actionLabel: s.retry,
              onAction: () => ref.invalidate(menuProvider),
            )
          : const Center(child: CircularProgressIndicator());
    } else {
      final menuPane = _MenuPane(
        menu: menu.requireValue,
        category: _category,
        query: _query,
        onCategory: (c) => setState(() => _category = c),
        onQuery: (q) => setState(() => _query = q),
        onProduct: (p) => _add(p, menu.requireValue),
        onCheck: _onCheck(check, _pending),
        // Always: a tap while a request is out is queued, not refused.
        enabled: true,
      );
      body = LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= WaiterSpace.tabletMin) {
            return Row(children: [
              Expanded(child: menuPane),
              const VerticalDivider(width: 1),
              SizedBox(
                width: WaiterSpace.checkPane,
                child: _CheckPane(check: check, busy: _busy || _pending.isNotEmpty, saving: _saving, onSend: _send, onLine: _editLine, onRoundChecked: _checkRound),
              ),
            ]);
          }
          void toCheck() => _tabs.animateTo(1);
          return Column(children: [
            Material(
              color: WaiterColors.surface,
              child: TabBar(
                controller: _tabs,
                tabs: [
                  Tab(height: WaiterSpace.touch, text: s.menu),
                  Tab(key: const Key('check-tab'), height: WaiterSpace.touch, text: s.checkTab(liveLines)),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  Column(children: [
                    Expanded(child: menuPane),
                    if (!check.isEmpty) _CheckBar(check: check, onOpen: toCheck),
                  ]),
                  _CheckPane(check: check, busy: _busy || _pending.isNotEmpty, saving: _saving, onSend: _send, onLine: _editLine, onRoundChecked: _checkRound, onOpenMenu: () => _tabs.animateTo(0)),
                ],
              ),
            ),
          ]);
        },
      );
    }

    final screen = Scaffold(
      appBar: AppBar(
        toolbarHeight: scaledExtent(context, kToolbarHeight),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TableName(widget.table.label, style: WaiterText.mono(size: 18, weight: FontWeight.w700)),
            if (subtitle.isNotEmpty)
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: WaiterText.meta()),
          ],
        ),
        actions: [
          if (check != null)
            IconButton(
              tooltip: s.guestsLabel,
              icon: const Icon(Icons.people_outline),
              onPressed: _busy ? null : () => _editGuests(check),
            ),
          IconButton(tooltip: s.refresh, icon: const Icon(Icons.refresh), onPressed: _busy ? null : _load),
        ],
      ),
      body: SafeArea(child: body),
    );
    return PopScope(
      canPop: !_busy && _pending.isEmpty,
      onPopInvokedWithResult: (left, _) {
        if (!left) _waitToLeave();
      },
      child: screen,
    );
  }

  /// How many of each product are on the check (voided lines aside), so the
  /// menu shows what the waiter has already picked for this table.
  ///
  /// Taps still queued count too, so the tile answers the second tap at once
  /// rather than after the round trip; a failure takes them off again and
  /// says so.
  static Map<int, int> _onCheck(WaiterCheck check, List<_Change> pending) {
    final counts = <int, int>{};
    for (final l in check.lines) {
      final id = l.productId;
      if (id == null || l.stage == WaiterLineStage.voided) continue;
      counts[id] = (counts[id] ?? 0) + l.quantity;
    }
    for (final add in pending.map((c) => c.add).nonNulls) {
      counts[add.productId] = (counts[add.productId] ?? 0) + add.quantity;
    }
    return counts;
  }

  Future<void> _editGuests(WaiterCheck check) async {
    final s = WaiterStrings.of(context);
    var n = check.guests ?? widget.table.seats ?? 2;
    final chosen = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          scrollable: true,
          title: Text(s.guestsLabel),
          content: QuantityStepper(value: n, onChanged: (v) => set(() => n = v)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, n), child: Text(s.save)),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != check.guests && mounted) _enqueue(_Change(WaiterSetGuests(chosen)));
  }
}

class _MenuPane extends StatelessWidget {
  const _MenuPane({
    required this.menu,
    required this.category,
    required this.query,
    required this.onCategory,
    required this.onQuery,
    required this.onProduct,
    required this.onCheck,
    required this.enabled,
  });

  final WaiterMenu menu;
  final int? category;
  final String query;
  final ValueChanged<int?> onCategory;
  final ValueChanged<String> onQuery;
  final ValueChanged<WaiterProduct> onProduct;

  /// Product id → quantity already on the check.
  final Map<int, int> onCheck;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final q = query.trim().toLowerCase();
    // A search looks across every category: a waiter typing "tea" wants tea,
    // whichever chip was left selected.
    final products = [
      for (final p in q.isEmpty && category != null ? menu.inCategory(category!) : menu.products)
        if (q.isEmpty || p.name.en.toLowerCase().contains(q) || (p.name.ar?.contains(q) ?? false)) p,
    ];
    Widget chip(String label, int? id) {
      final selected = q.isEmpty && category == id;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: WaiterSpace.sm),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => onCategory(id),
          side: BorderSide(color: selected ? WaiterColors.accent : WaiterColors.lineStrong, width: selected ? 2 : 1),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(WaiterSpace.md, WaiterSpace.sm, WaiterSpace.md, 0),
          child: SizedBox(
            height: WaiterSpace.touch,
            child: TextField(
              key: const Key('menu-search'),
              onChanged: onQuery,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: s.searchMenu,
                prefixIcon: const Icon(Icons.search, color: WaiterColors.muted),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: WaiterSpace.md, vertical: WaiterSpace.md),
              ),
            ),
          ),
        ),
        SizedBox(
          height: WaiterSpace.touch + WaiterSpace.sm,
          child: ListView(
            scrollDirection: Axis.horizontal,
            // 4 above and below leaves each chip the 48 a thumb needs.
            padding: const EdgeInsets.symmetric(horizontal: WaiterSpace.md, vertical: WaiterSpace.xs),
            children: [
              chip(s.allItems, null),
              for (final c in menu.categories) chip(c.name.pick(arabic: s.arabic), c.id),
            ],
          ),
        ),
        Expanded(
          child: products.isEmpty
              ? EmptyState(s.noMatches)
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(WaiterSpace.md, 0, WaiterSpace.md, WaiterSpace.md),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: WaiterSpace.productTileMaxExtent,
                    mainAxisExtent: scaledExtent(context, WaiterSpace.productTile),
                    crossAxisSpacing: WaiterSpace.productGutter,
                    mainAxisSpacing: WaiterSpace.productGutter,
                  ),
                  itemCount: products.length,
                  itemBuilder: (context, i) => _ProductTile(
                    product: products[i],
                    currency: menu.currency,
                    onCheck: onCheck[products[i].id] ?? 0,
                    enabled: enabled,
                    onTap: onProduct,
                  ),
                ),
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.currency,
    required this.onCheck,
    required this.enabled,
    required this.onTap,
  });

  final WaiterProduct product;
  final WaiterCurrency currency;

  /// How many of this product are on the check; above zero the tile reads as
  /// selected — accent fill, emphasised border and the count.
  final int onCheck;
  final bool enabled;
  final ValueChanged<WaiterProduct> onTap;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final p = product;
    final selected = onCheck > 0;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? WaiterColors.accentSoft : (p.available ? WaiterColors.surface : WaiterColors.page),
        shape: Border.fromBorderSide(
          BorderSide(color: selected ? WaiterColors.accent : WaiterColors.lineStrong, width: selected ? 2 : 1),
        ),
        child: InkWell(
          key: Key('product-${p.id}'),
          onTap: enabled && p.available ? () => onTap(p) : null,
          child: Padding(
            padding: EdgeInsets.all(selected ? WaiterSpace.md - 1 : WaiterSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          p.name.pick(arabic: s.arabic),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: WaiterText.itemTitle(color: p.available ? WaiterColors.ink : WaiterColors.muted),
                        ),
                      ),
                      if (selected) ...[
                        const SizedBox(width: WaiterSpace.sm),
                        Container(
                          key: Key('product-${p.id}-count'),
                          color: WaiterColors.accent,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text('$onCheck×', style: WaiterText.mono(size: 13, weight: FontWeight.w700, color: WaiterColors.ink)),
                        ),
                      ],
                    ],
                  ),
                ),
                if (p.available)
                  MoneyText(currency, p.priceMinor, style: WaiterText.price(color: WaiterColors.body))
                else
                  Text(s.unavailable, style: WaiterText.meta()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Under the menu on a phone: the total, how much is not sent, and the way to
/// the check. It never sends.
class _CheckBar extends StatelessWidget {
  const _CheckBar({required this.check, required this.onOpen});

  final WaiterCheck check;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final drafts = check.lines.where((l) => l.isDraft).length;
    final live = check.lines.where((l) => l.stage != WaiterLineStage.voided).length;
    return BottomBar(
      padding: const EdgeInsets.symmetric(horizontal: WaiterSpace.lg, vertical: WaiterSpace.sm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: WaiterSpace.checkBar - 2 * WaiterSpace.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MoneyText(check.currency, check.totalMinor, style: WaiterText.barTotal()),
                  if (drafts > 0) Text(s.notSentCount(drafts), style: WaiterText.meta(color: WaiterColors.warn)),
                ],
              ),
            ),
            const SizedBox(width: WaiterSpace.md),
            OutlinedButton(
              key: const Key('check-bar-open'),
              onPressed: onOpen,
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: drafts > 0 ? WaiterColors.accent : WaiterColors.lineStrong, width: drafts > 0 ? 2 : 1),
              ),
              child: Text(s.checkTab(live)),
            ),
          ],
        ),
      ),
    );
  }
}

/// The lines, grouped: what is not sent yet first, then each round newest
/// first; then the totals and the one action.
class _CheckPane extends StatelessWidget {
  const _CheckPane({
    required this.check,
    required this.busy,
    required this.saving,
    required this.onSend,
    required this.onLine,
    required this.onRoundChecked,
    this.onOpenMenu,
  });

  final WaiterCheck check;
  final bool busy;

  /// Lines whose last change is still on its way.
  final Set<String> saving;
  final VoidCallback onSend;
  final ValueChanged<WaiterLine> onLine;
  final ValueChanged<int> onRoundChecked;
  final VoidCallback? onOpenMenu;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final drafts = check.lines.where((l) => l.isDraft).toList();
    final rounds = <int?, List<WaiterLine>>{};
    for (final l in check.lines) {
      if (!l.isDraft) (rounds[l.round] ??= []).add(l);
    }
    final roundKeys = rounds.keys.toList()
      ..sort((a, b) => (b ?? 0).compareTo(a ?? 0));

    final flagged = [
      for (final r in check.roundsToCheck)
        _RoundToCheck(round: r, busy: busy, onChecked: () => onRoundChecked(r.round)),
    ];
    final empty = check.lines.isEmpty
        ? EmptyState(s.emptyCheck, actionLabel: onOpenMenu == null ? null : s.openMenu, onAction: onOpenMenu)
        : null;
    final lines = [
      if (drafts.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(WaiterSpace.lg, WaiterSpace.sm, WaiterSpace.lg, 0),
          child: SectionHeader(s.notSentHeader, count: drafts.length, color: WaiterColors.warn),
        ),
        for (final l in drafts) _LineTile(line: l, saving: saving.contains(_lineId(l)), currency: check.currency, onTap: () => onLine(l)),
      ],
      for (final r in roundKeys) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(WaiterSpace.lg, WaiterSpace.sm, WaiterSpace.lg, 0),
          child: SectionHeader(r == null ? s.voided : s.sent(r), count: rounds[r]!.length),
        ),
        for (final l in rounds[r]!) _LineTile(line: l, saving: saving.contains(_lineId(l)), currency: check.currency, onTap: () => onLine(l)),
      ],
    ];
    final totals = Padding(
      padding: const EdgeInsets.fromLTRB(WaiterSpace.lg, WaiterSpace.md, WaiterSpace.lg, WaiterSpace.sm),
      child: Column(
        children: [
          _TotalRow(s.subtotal, check.currency, check.subtotalMinor),
          if (check.discountMinor != 0) _TotalRow(s.discount, check.currency, -check.discountMinor),
          if (check.serviceMinor != 0) _TotalRow(s.service, check.currency, check.serviceMinor),
          if (check.taxMinor != 0) _TotalRow(s.tax, check.currency, check.taxMinor),
          _TotalRow(s.total, check.currency, check.totalMinor, strong: true),
        ],
      ),
    );

    return ColoredBox(
      color: WaiterColors.surface,
      child: LayoutBuilder(
        builder: (context, constraints) => Column(
          children: [
            // A phone on its side, or a keyboard up beside the menu: no room to
            // hold the totals still, so they scroll with the lines.
            if (constraints.maxHeight < scaledExtent(context, WaiterSpace.shortPane))
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: WaiterSpace.md),
                  children: [...flagged, ?empty, ...lines, const Divider(), totals],
                ),
              )
            else ...[
              ...flagged,
              Expanded(
                child: empty ?? ListView(padding: const EdgeInsets.only(bottom: WaiterSpace.md), children: lines),
              ),
              const Divider(),
              totals,
            ],
            BottomBar(
              child: PrimaryCta(
                key: const Key('send'),
                label: s.sendRoundCount(drafts.length),
                busy: busy,
                onPressed: drafts.isNotEmpty ? onSend : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A diner round flagged "needs a check" (POS-BE-038): what is unusual about
/// it, and the button that says someone looked.
class _RoundToCheck extends StatelessWidget {
  const _RoundToCheck({required this.round, required this.busy, required this.onChecked});

  final WaiterRoundToCheck round;
  final bool busy;
  final VoidCallback onChecked;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    return Container(
      key: Key('round-to-check-${round.round}'),
      width: double.infinity,
      decoration: const BoxDecoration(
        color: WaiterColors.warnSoft,
        border: Border(bottom: BorderSide(color: WaiterColors.warn)),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(WaiterSpace.lg, WaiterSpace.sm, WaiterSpace.sm, WaiterSpace.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dotJoin([s.roundsToCheckTitle, s.roundToCheck(round.round)]),
                  style: WaiterText.meta(color: WaiterColors.ink),
                ),
                for (final code in round.reasons)
                  Text(s.roundCheckReason(code), style: WaiterText.meta(color: WaiterColors.body)),
              ],
            ),
          ),
          SizedBox(
            height: WaiterSpace.touch,
            child: TextButton(
              key: Key('round-checked-${round.round}'),
              style: TextButton.styleFrom(
                backgroundColor: WaiterColors.ink,
                foregroundColor: WaiterColors.surface,
                shape: const RoundedRectangleBorder(),
              ),
              onPressed: busy ? null : onChecked,
              child: Text(s.markRoundChecked),
            ),
          ),
        ],
      ),
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.saving, required this.currency, required this.onTap});

  final WaiterLine line;
  final bool saving;
  final WaiterCurrency currency;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = WaiterStrings.of(context);
    final voided = line.stage == WaiterLineStage.voided;
    final sent = line.stage == WaiterLineStage.sent;
    final strike = voided ? TextDecoration.lineThrough : null;
    final ink = voided ? WaiterColors.muted : (sent ? WaiterColors.body : WaiterColors.ink);
    return InkWell(
      onTap: voided ? null : onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: WaiterSpace.touch),
        // Unsent lines are marked: they are the ones the waiter can still change.
        decoration: BoxDecoration(
          border: BorderDirectional(
            bottom: const BorderSide(color: WaiterColors.line),
            start: BorderSide(color: line.isDraft ? WaiterColors.accent : Colors.transparent, width: 4),
          ),
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(WaiterSpace.md, WaiterSpace.s10, WaiterSpace.lg, WaiterSpace.s10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              constraints: const BoxConstraints(minWidth: 36),
              padding: const EdgeInsetsDirectional.only(end: WaiterSpace.xs),
              child: Text('${line.quantity}×', style: WaiterText.mono(size: 15, color: ink)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.name.pick(arabic: s.arabic), style: WaiterText.itemTitle(color: ink, decoration: strike)),
                  if (line.modifiers.isNotEmpty)
                    Text(line.modifiers.map((m) => m.pick(arabic: s.arabic)).join(s.listSeparator), style: WaiterText.meta(color: WaiterColors.body)),
                  if (line.note != null) Text('“${line.note}”', style: WaiterText.meta(color: WaiterColors.warn)),
                  if (saving) Text(s.savingChange, style: WaiterText.meta(color: WaiterColors.ink)) else if (line.isDraft) Text(s.notSentYet, style: WaiterText.meta(color: WaiterColors.warn)),
                  if (voided) Text(s.voided, style: WaiterText.meta()),
                ],
              ),
            ),
            const SizedBox(width: WaiterSpace.sm),
            MoneyText(currency, line.totalMinor, style: WaiterText.price(color: ink, decoration: strike)),
          ],
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(this.label, this.currency, this.minor, {this.strong = false});
  final String label;
  final WaiterCurrency currency;
  final int minor;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            label,
            style: strong ? WaiterText.ui(size: 16, weight: FontWeight.w700) : WaiterText.body(),
          ),
        ),
        MoneyText(currency, minor, style: strong ? WaiterText.total() : WaiterText.price(color: WaiterColors.body)),
      ],
    ),
  );
}
