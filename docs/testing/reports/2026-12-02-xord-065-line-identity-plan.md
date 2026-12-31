# XORD-065 (and the rest of XORD-067): give each ticket line its own identity — plan for approval

**Status:** approved by the owner 2026-12-15 ("Yes, start XORD-065"); implementation started 2026-12-15, uncommitted. Order-integrity change (CLAUDE.md: ask before risky order-state changes).

**Corrections found on 2026-12-15, before the first edit:**
- Settlement also addressed lines by key: `postgres_orders_repository.dart` `_insertLines` built `ids[line.key]` (last line with a key wins), and `_insertLineEvents` / `_insertDiscounts` looked the `order_line_id` up through it. With two rounds of one dish, a void event or a line discount was written against the wrong line row. The claim that events already link through `order_line_id` held only for distinct keys. Fix: `TicketLineEvent.lineId` and `AppliedDiscount.lineId`, rows looked up by line id; `line_key` columns and the key uploaded to the cloud are unchanged.
- Totals, discount repricing and the receipt also matched discounts to lines by key (`Ticket.totals`, `discountOnLine`, engine `_baseOf` / `_orderDiscountBase` / `_repriced`, `receipt_data.dart`). A discount on round 2 priced against round 1. Fix: `Ticket.lineOf(discount)` (by id; a discount with no id, from an older payload, falls back to the first chargeable line with its key).
- Cloud-till tables rebuild their `TicketLine`s on every platform read (`platform_parked_store.dart` `_lineFrom`), so a random id would change each refresh. The platform already sends a stable per-line `key` (`s<order item id>` for sent lines, `WaiterCheckService.php`), so a platform line's id is `p:<that key>`.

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

## As built (2026-12-15, uncommitted)

- **Model:** `TicketLine.id` (made in the constructor, carried by `copyWith` and the note rebuild); `TicketLineEvent.lineId`; `AppliedDiscount.lineId`. `Ticket.lineFor(ref, prefer:)` resolves an id, or a key that names one line (several with the key and more than one eligible: **refused**, not guessed); `Ticket.lineOf(discount)` places a discount by id, or (older payload, no id) on the first charged line of its key; `Ticket.discountOn(line)`.
- **Engine:** `changeQuantity`, `removeLine`, `cancelLine`, `voidLine`, `setLineNote`, `overridePrice`, `clearPriceOverride`, `applyLineDiscount`, `applyCustomDiscount`, `removeDiscount`, `approveDiscount`, and discount repricing all act on one line by id. Draft merging still uses the key (plus note), unchanged.
- **Settlement:** rows looked up by line id; an event whose line never became a row (cancelled draft) gets NULL `order_line_id`; the key is used only for an event with no id. `line_key` columns and the upload to the cloud are unchanged.
- **Parked tickets:** `id` on lines, `line_id` on events and discounts; a payload without ids gets `legacy-<position>`, the same on every read.
- **Cloud tables:** a platform line's id is `p:<platform key>` (stable across reads); each echoed discount is tied to its own line.
- **UI:** cart selection, note, quantity, void flow, price override and discount sheet pass the line id.
- **Waiter link:** additive `id` on check lines, `line_id` on line ops (`docs/features/waiter-app/API.md`).
- **Not changed (residual):** a reprint's merge rule matches stored discounts to lines by key (`receipt_data.dart` reprint path), so an undiscounted twin round prints as its own row; amounts are unaffected and refunds do not use it.
- **Found, not fixed here:** a single sent-line void on a **cloud** table has no platform op and the platform check carries no per-line void (`platform_parked_store.dart` `_lineFrom`, ops builder) — filed as XORD-143.
