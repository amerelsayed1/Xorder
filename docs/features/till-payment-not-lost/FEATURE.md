# Till: a payment is never lost in silence (XORD-157, XORD-158)
Asked for by the owner on 2026-12-29. Not committed, not released.

- **BR-1** When a table bill was already paid on the platform (first answer lost), the till records the payment the platform holds, whatever was tendered the second time, and tells the cashier to give the second payment back.
- **BR-2** If that bill was edited in between and the totals differ, nothing is recorded, nothing more may be collected, and a manager is asked for.
- **BR-3** A card, wallet or other non-cash payment that did not save stays on the bill with its approval number. The till says not to charge again and offers "Save payment again". Taking it off needs `payment.remove`.
- **BR-4** Cash that did not save goes back to before the payment, as before.
- **BR-5** If the bill cannot keep the payment (table changed elsewhere, order waiting on the dashboard), a message names the payment and its number before it leaves the screen.
- **BR-6** Voiding or clearing a bill that carries such a payment names it first. It does not refund it.

Both tills have BR-3 to BR-6. BR-1 and BR-2 are cloud till tables only.

## Not covered
- The till or the app restarts before the payment saves: the payment on the bill is forgotten, and a table paid on the platform has no sale on the till (XORD-106).
- The till cannot ask the bank terminal whether a card was charged.
- An approval number that differs on the retry is not noticed: the platform does not return it.
