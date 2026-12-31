# An old order screen cannot undo a colleague's decision (XORD-159)
Dashboard Orders page and server. Asked for by the owner on 2026-12-29. Not committed, not released.

- **BR-1** Complete or Cancel is refused if a colleague decided the opposite first. The message names the colleague and the order's status now, or says the order joined the table's bill, and the list is read again.
- **BR-2** Two people deciding the same thing is not an error. The first one's name, time and reason stay.
- **BR-3** Correcting a finished order (Completed to Cancelled or back) is still allowed, but the request must say it saw the finished order. The dashboard has no button for this.
- **BR-4** The Orders page updates the orders it already shows. Every page follows the server; a page that empties goes back to the last one with orders.
- **BR-5** If the page cannot refresh, it keeps the rows and says "Not updated since …".
- **BR-6** A filter that fails to load shows the error, never the previous filter's orders.

## Limits
- A paid till sale can still be cancelled through the server (XORD-166).
- An online order a cashier accepted on the till can still be cancelled from the dashboard with no warning (XORD-188).
