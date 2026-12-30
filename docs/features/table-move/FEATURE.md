# Change table moves an order already sent (XORD-160)
Approved by the owner on 2026-12-29. Cloud till and server. Not committed, not released.

- **BR-1** "Change table" moves the whole bill: rounds, unsent items, discounts, guest count, waiting WhatsApp orders, bill requests and guests' phones.
- **BR-2** Anyone who can take orders on the till may do it. It is recorded in the activity log.
- **BR-3** A table with an order, unsent items or a waiting order is refused, and nothing moves. A table that was only scanned is free; those phones join the moved bill.
- **BR-4** With no connection, or on a server without this change, the till says the order was not moved and it stays on its table.
- **BR-5** "Sell without a table" is refused on the cloud till once a round has been sent.
- **BR-6** Orders with nothing sent, and the Offline till, move as before.
- **BR-7** The dashboard's close table action must name the bill and version it saw; a bill that moved, grew or was replaced is refused (XORD-184). No current screen uses this action.

## Limits
- The kitchen is not told: tickets already printed show the old table.
- No merging or splitting of tables, and no move from the waiter app.
- Settle and void locks on PostgreSQL: see XORD-189.
