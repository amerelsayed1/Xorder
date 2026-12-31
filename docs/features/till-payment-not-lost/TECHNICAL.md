# Technical
- `apps/xorder_pos_cloud/lib/data/cloud/platform_settling_orders.dart`: `_paidOtherwise` compares the settle reply's `data.payments` with what was sent, by method and amount. Different: the sale is recorded with the platform's payments and `SubmitOrderResult.settledAs` carries them. Different and not equal to the bill: `TableAlreadyPaid`.
- After a lost answer the floor often shows the table closed first, so sending the bill fails with `ParkedTicketChanged` before the settle. The till then asks the settle endpoint with `check_version` 2147483647: it answers only from the sale's own key and can never take a payment. 409 means somebody else closed the table; no answer or a server error means unknown, and the payment is kept.
- `packages/shared_module/lib/features/payment/payment_screen.dart`: "not saved" is read from the ticket (fully tendered and still live), so it survives closing the screen, and it holds the idle lock while the screen is open.
- `features/sale/widgets/line_void_dialog.dart`: BR-6.
- **Rollout:** till only, any order. The current platform already answers this way; older tills are unaffected. A 422 on a changed retry, as first suggested in G-03, was rejected: older tills would leave the cashier stuck.
- **Rollback:** install the previous till.
