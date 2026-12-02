# XORD-065 (and the rest of XORD-067): give each ticket line its own identity — plan for approval

**Status:** proposed 2026-12-02, **not started**, awaiting the owner's go. Order-integrity change (CLAUDE.md: ask before risky order-state changes).

## Problem, verified in the source

A `TicketLine` has no identity of its own. `TicketLine.key` is `productId:sortedModifierIds` (`packages/shared_module/lib/domain/models/ticket.dart`, `keyFor`). It was meant for merging quantities, but every line act uses it as the line's address:

| Where | What happens with two lines of one key |
|---|---|
| `TicketEngine.voidLine` | marks **every** line with the key voided (XORD-065: void the round-2 burger, round 1's two go too) |
| `cancelLine`, `setLineNote`, reprice (`:858/900`), `:931/939`, `:972`, line discount (`:1072`) | first match or all matches, depending on the function |
| `sale_screen.dart` `_selectedLineKey`, `cart_panel.dart` `isSelected: line.key == selectedLineKey` | selecting one row highlights every row of that item; the cashier cannot point at the round-2 one |
| `LineVoidFlow.run(lineKey:)` | resolves the key to the **first** line, so even a fixed engine would be handed the wrong line |
| `Ticket.discountOnLine(key)`, discounts' `lineKey` | a line discount follows the key, not the line |
| Waiter wire `WaiterChangeQuantity/RemoveLine/SetNote(lineKey)` (`xorder_waiter_link/lib/src/wire.dart:738-740`) | same ambiguity from the handheld |

Two lines share a key whenever the same item and options are sent in two rounds (`sendRound` keeps rounds apart), or sit as two drafts with different notes (`addLine` merges only on key **and** note).

## Proposed change

1. **`TicketLine.id`** — a string made when the line is created (`addLine`, `addComboLine`, split, move), carried by `copyWith` and by `setLineNote`'s rebuild. `key` stays exactly as it is, for merging and for grouping on receipts and reports.
2. **Engine acts take `lineId`** instead of `lineKey`: void, cancel, quantity, note, reprice, line discount, events. Merge rules are unchanged (a new draft of an existing draft key+note still merges into that line, keeping its id).
3. **UI selects by id**: `_selectedLineId`, `cart_panel` `isSelected: line.id == selectedLineId`, `LineVoidFlow.run(lineId:)`, discount sheet and price override.
4. **Persistence, no migration:**
   - parked tickets are JSON (`parked_ticket_codec.dart`): write `id` on each line; reading a ticket parked by an older build gives its lines ids made from their position (`legacy-<n>`), so open tables survive the upgrade;
   - `pos_order_lines.line_key` and `pos_order_line_events.line_key` keep storing `key` (reports, receipts and XORD-038's round merge group on it). Events already link a line through `order_line_id`.
   - discounts: keep `lineKey` in the stored shape, add `lineId`; a discount read without `lineId` attaches to the first line with that key (today's behaviour).
5. **Waiter link (additive, both directions):** the check sent to the handheld gains `id` per line; ops accept `id` and fall back to `line` (key, first draft) from a handheld that predates it. The handheld sends `id` when it has one. An old handheld against a new till keeps working; a new handheld against an old till sends both.
6. **Cloud till / platform:** no change expected. Platform table lines have their own ids (`platform_parked_store.dart` maps them); to be confirmed while building — **UNVERIFIED**.

## Tests (written first, each must fail on today's code)

- Engine: 2 burgers in round 1 + 1 in round 2, void round 2 → only it is voided, totals and waste count 1. Same for cancel of a draft twin of a sent line, note, reprice, line discount.
- Engine: two drafts, same item, different notes → note/quantity/cancel touch one.
- Codec: a ticket parked by the old format reads, gets ids, and round-trips.
- Widget: in the cart, tap the round-2 row → only that row is selected, and Void voids that row.
- Waiter link: an op with `id` hits one line; an op with only `line` behaves as before.
- Whole suites on both engines: `scripts/check.sh` (once its analyzer step is settled) or each member's `flutter test` with `POS_PG_HOST` + `--concurrency=1`, and `POS_TEST_ENGINE=sqlite`.

## Impact and risk

- Venues: restaurants and cafés with table service (multiple rounds) gain the most. Counter cafés, food trucks and cloud kitchens rarely send two rounds, so they see no change.
- Risk: the change spans the engine, the sale screen, the codec and the waiter wire. Mitigated by the fallbacks above and by keeping `key` unchanged everywhere it is stored.
- Size: roughly 2–3 days with tests. One commit per layer (model+engine, UI, codec, waiter wire).

## Decision needed

Approve the approach above (line id, no migration, additive waiter-wire field), or choose the smaller stop-gap: void and cancel take the selected line's **round** as well as its key. That stop-gap fixes the reported void case only and leaves selection, discounts and the two-drafts case wrong.
