# Till: the open bill follows its table (XORD-180)
Asked for by the owner on 2026-12-29. Both tills. Not committed, not released.

- **BR-1** A bill another device has changed cannot be paid, saved, voided or moved from the old copy. Nothing is recorded or removed, and the message says the table changed.
- **BR-2** A bill the cashier has not edited updates by itself within one table read (5 seconds) and says what changed.
- **BR-3** If the cashier has edits of their own, the bill stays as it is, a strip says it changed, and payment is blocked. "Update bill" loads the latest bill and adds the cashier's own new items.
- **BR-4** The amount never changes under an open payment window. The window says the table changed and stops the collection.
- **BR-5** "Round sent to kitchen" shows only once the round is saved. A refused round goes back to unsent; items tapped meanwhile stay.
- **BR-6** If the table was closed elsewhere, the strip says so and offers "Clear bill".
- **BR-7** Held bills follow the same rules.

## Limits
- "Update bill" drops the cashier's own voids, hand-set prices, notes and discounts. The strip says other changes are not kept.
- After a payment that got no answer, an identical item added by a waiter can be taken for the cashier's own.
- Every till in a branch needs the update: an old till can still take a short payment.
