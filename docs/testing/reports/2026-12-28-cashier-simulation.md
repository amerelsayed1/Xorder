# Cashier simulation — cloud till, local stack — 2026-12-28

Scope: one compressed shift on the local Docker stack (restaurant 2 "elmenzlawy", till 7 "كاشير البار", cloud shift 7), driven through the real macOS cloud till with computer use. Branch `feat/floor-sections-timers` at `456542f0`. Signed in as the owner (`elmenzlawy`, RESTAURANT_ADMIN) because no cashier account named Ahmed exists; the owner bypasses every capability, so **no cashier permission gate was tested**.

## What was done (5 orders, about 11 real minutes)
| # | Order | Type | Total | Tender |
|---|---|---|---|---|
| 000011 | 2 kofta sandwich, soft drink | takeaway | 210.00 | cash 500, change 290 |
| 000012 | 3 shish tawook sandwich, 2 fries | takeaway | 385.00 | card |
| 000013 | Table 3, two rounds (family grill, drinks, salads, tahini; 2 lemon mint no ice) | dine-in | 1,848.00 | cash 1,000 + card 848 |
| 000014 | Table 7, half-kilo kebab, 2 mango (an unsent lamb-chops line removed) | dine-in | 828.80 | cash 1,000, change 171.20 |
| 000015 | half chicken, rice, 2 bread, test customer | delivery | 295.00 | cash exact |

Shift: float 500; close was a blind count, 2,833.00 counted against 2,833.80 expected, variance −0.80 with a note. The −0.80 is the harness's doing (it could not type a decimal point), not the till's.

**Cloud check (local DB):** orders 28–32 on shift 7, subtotal/VAT/total match every receipt; tenders match (order 29: cash 100,000 + card 84,800 minor); order 29 has 2 rounds; order 32 carries customer id 3; shift 7 closed with counted 283,300, expected 283,380, variance −80, reason saved.

**Not executed:** line void, refund, pay-in/pay-out (each needs a supervisor PIN; the PIN was to be used once, for sign-in), InstaPay, park, discount, change table.

## Findings
| ID | Severity | Finding | Evidence |
|---|---|---|---|
| F1 | High (money/order) | With a seated table ticket that has a **sent** round on screen, the top-bar تيك أواي switch keeps the sent lines on a takeaway ticket, drops the table and the 12% service, and offers Collect (740.00 instead of the table's 828.80). The table's stored check stayed intact. Collecting the copy, which has the same ticket id, was **not tried**. | `TicketEngine.setOrderType` only clears the table (`apps/xorder-pos/packages/shared_module/lib/domain/services/ticket_engine.dart:630`); caller `features/sale/widgets/pos_top_bar.dart:214`. Escape or the Tables button parks the ticket first and is safe. |
| F8 | High (money) | An item refund adds VAT on top of a VAT-inclusive price: a soft drink sold at 30.00 is offered back as **33.68**. Not executed; whether the server accepts 33.68 is UNVERIFIED. A refund that clears the order uses a separate path (`_remainder`) and was not tested. | `refund_engine.dart:363-368`: `total = subtotal - discount + service + vat`, with VAT pro-rated from an inclusive order (order 000011: subtotal 210, VAT 25.79, total 210). |
| F5 | Medium (UX) | A sent line can be voided only by selecting it and pressing forward-Delete. There is no on-screen control and the selection highlight is faint. On a Mac the key marked delete is Backspace, so Fn+Delete is needed. | `features/sale/sale_screen.dart:754` |
| F6 | Medium | Void takes the whole line (2 × mango, 120); you cannot void 1 of 2. It asks for a manager PIN even when the signed-in user is the owner. | Void dialog |
| F10 | Medium (UX) | Pay-in and pay-out exist only as F11/F12, with no button. On a Mac these are media keys. | `sale_screen.dart:761-764` |
| F7 | Medium | Delivery asks for no customer, address or fee and has no pay-on-delivery. A customer attached to the order reaches the cloud but is not printed on the slip. Check the known gaps in `docs/domain/FOOD_SERVICE_DOMAIN.md` §3 before treating the missing address and fee as defects. | Receipt 000015; `orders.customer_id` = 3 |
| F9 | Low | The refund sheet shows item names in English in the Arabic UI. | Refund sheet |
| F3 | Config | One "بدون" group (no onion / no chili / no ice) is attached to every item, fries and drinks included. | Menu data |
| F4 | Config | Tender names "Cash" and "Card" print in English on the Arabic slip and payment screen. | Tender types |
| F2 | Low (UX) | A second quick tap on an item tile lands on a checkbox in the options sheet (it ticked extra tahini, +10). | — |

Already known: "New sale" returns to the table map (XORD-135), which explains one stray trip to the floor.

## Correct and reassuring
Totals, the 12% service on dine-in only, and inclusive 14% VAT were right on every ticket. Split tender, change due, rounds, removing an unsent line, the blind close and the variance reason all worked, and so did the cloud sync of orders, tenders, rounds and the shift. "Open drawer" is a logged no-sale open. The new pos-replace-till-on-setup flow left a working till.

## Second shift (with PIN 1234 for approvals) — in progress
- Shift #0002 opened (float 500). Table 1: 2 mango + quarter-kilo grilled kofta, round sent, 425.60.
- **F15 (High, blocker): no one on a cloud till can approve voiding a sent item.** The owner's PIN (correct, same one that signed in) is answered "wrong PIN, 4 attempts left". Cause: the void dialog needs `order.item.delete_after_send` (`PosCapability.orderItemVoid`, `apps/xorder-pos/packages/shared_module/lib/features/sale/widgets/line_void_dialog.dart:112`), but the platform sends `pos.void`, which `PosCapability.canonical` maps only to `order.void` (`domain/models/permissions.dart:280`). Nothing in `_implied` (line 317) carries the item void, unlike the drawer fix (`pos.cash_movement` → `cash.open_without_sale`). The owner's synced capabilities (local DB, user 8) include `pos.void` but nothing for item voids. The refusal is shown below the visible part of the dialog (scroll needed), so a cashier just sees the PIN clear.
- Paused: the till window went to another Space while Claude's window is full screen.
- **F16 (High, cloud till): "Change table" moves the bill only on the till and then traps the cashier.** Table 1 (cloud order 33, 425.60, open visit 22 on `dining_tables` 17 "Table 1") was moved to Table 5 with "تغيير الطاولة". The till showed Table 5 with lines intact, but the cloud still has order 33 and visit 22 on Table 1 (no new `pos_table_ops` row for Table 5). Pressing Tables then refuses to park: "تم تعديل الطاولة Table 5 من جهاز آخر، فلم يُحفظ هذا الطلب فوقها…" (changed on another device), though this is the only till. `moveTo` (`app/providers.dart:2150`) only releases the old local parking and attaches the new table; the platform-held check (`apps/xorder_pos_cloud/lib/data/cloud/platform_parked_store.dart`) is never moved. State left: order 33 open on the cloud, unpaid.
- **F17 (Gap): no merge of two tables into one bill** (no merge, join or split-bill code or strings in the till). Moving onto an occupied table is refused by design (`moveTo` returns false when another ticket sits there). Not exercised in the UI, because F16 blocked leaving Table 5.
- Paused again: the till window left the user's desktop (it is off-Space whenever a full-screen app is in front).

### Shift 2 — results (resumed 15:00, closed 15:09)

| Step | What Ahmed did | Till | Cloud |
|---|---|---|---|
| Change table | Table 1 → Table 5, then back to Table 1 | Moved; leaving Table 5 refused ("changed on another device"); paying on Table 5 failed "لم تُسجَّل الدفعة" | Order 33 stayed on `dining_tables` 17 (Table 1) throughout (F16) |
| Merge | Table 3 (33.60, sent) "change table" onto occupied Table 2 | Refused: "الطاولة Table 2 عليها طلب بالفعل — اختر طاولة فارغة"; Escape from the picker drops to Home, not back to the ticket | — (F17: no merge exists) |
| InstaPay | Table 1, 425.60 full | Receipt MAIN-2026-000016 | order 33 COMPLETED, tender 7 = 42560 |
| Card | Table 3, 33.60 | Receipt MAIN-2026-000017 | order 35, tender 6 = 3360 |
| Split | Table 2, 20 cash + 13.60 InstaPay | Receipt MAIN-2026-000018, both tenders printed | order 34, tender 5 = 2000 + tender 7 = 1360 |
| Refund | 1 × mango juice (60) from 000016, reason customer complaint, back to InstaPay | Offered **75.45** (F8: correct is 67.20); no PIN asked (owner); toast "refunded 75.45" | **422** `lines.0: This line is not on that order.`; no `pos_refunds` row; till shows "1 محجوزة" (F18) |
| Pay-out | F12 (needed full-screen control), 50, "supplier", note "bread supplier" | Recorded, no PIN asked (owner) | `pos_cash_movements` 3: out 5000 supplier |
| Close | Counted 470 | Expected 470.00 = 500 + 20 − 50; variance 0.00; tender split Card 33.60, Cash 20, InstaPay 439.20 (includes the unsynced refund) | `pos_shifts` 8 closed, counted 47000, expected 47000, variance 0 |

- **F18 (High/blocker, cloud API ↔ till): a dine-in order can never be refunded.** Lines sent through table rounds (`/api/pos/tables/{id}/ops` then `/settle`) are stored with `order_items.client_line_id = NULL` (orders 29, 30, 33, 34, 35; takeaway orders 28, 31, 32 have them). The till's refund sends `client_line_id` (`"15"`), and `PosRefundService.php:263-279` looks lines up only by `order_item_id` or `client_line_id`, so it answers 422. The till still tells the cashier the money was refunded and parks the refund as "held": the customer would get 75.45 back while the cloud shows the order unrefunded.
- **F19 (Medium): Escape in the change-table picker leaves to Home** instead of returning to the open ticket (the ticket stays parked on its table, nothing lost).
- **F14 confirmed in shift 2:** refund and pay-out both ran without any approval prompt because the only account is the owner; the supervisor-PIN flow for those could not be exercised. A real cashier account is needed to test approvals.
- Lock after inactivity worked: the till locked while unattended, showed "order saved", and unlocked with the PIN.
