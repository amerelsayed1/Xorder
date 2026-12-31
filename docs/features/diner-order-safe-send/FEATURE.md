# Diner order: sent once, confirmed honestly (XORD-155, XORD-156)
Status: built 2026-12-29 on the owner's go ("start with the duplicate orders and early 'received' fixes"). Not committed, not deployed; the migration has run only on test databases. Verified against: working tree on `e8df7abc`.

## Problem
- A guest whose connection dropped after the restaurant got the order was told "not placed, try again". Trying again made a second order, or doubled the table's bill.
- The guest saw "received", and the basket emptied, before the server had answered. A refusal could be missed.

## Rules
- **BR-1** Every try of one basket carries the same key until the server confirms it. The same basket with the same key is one order, whatever the number of tries.
- **BR-2** The key is kept on the phone for 30 minutes after the last try, over a page reload. After that the same dishes are a new order.
- **BR-3** The same key with a changed basket (dishes, options, quantities, notes, order type, phone, address) is not ordered and not dropped silently: the guest is told that the first order arrived, by number, and keeps the basket.
- **BR-4** A repeat is answered even when something has changed since (ordering paused, item sold out, table closed): the restaurant already has that order.
- **BR-5** "Received" (or "sent, waiting for the restaurant" on WhatsApp menus) shows, the basket empties and the order is counted in analytics only when the server has confirmed it.
- **BR-6** While it is being sent the dialog cannot be closed, so an answer is never missed. After 20 seconds without one the guest is told it is not confirmed and may try again.
- **BR-7** A clear refusal (4xx) shows the server's reason in the menu's language. No answer, or a server fault, is "not confirmed", never "not placed".

## Not changed
- Prices, tax, table bill rules and the WhatsApp acceptance flow.
- A menu tab opened before the release sends no key and behaves as before until it is reloaded.
- A menu payload that names no ordering mode still opens WhatsApp at once and does not wait for the record. The API names a mode today, so guests do not reach this.

## Venues
Helps all four models, most of all food trucks and busy cafés with weak signal.
