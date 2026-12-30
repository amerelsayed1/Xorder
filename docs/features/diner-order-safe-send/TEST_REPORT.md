# Test report, 2026-12-29
Built and tested in a separate copy of the working tree, because an independent check needed the project unchanged.

| Check | Result |
|---|---|
| `RepeatedDinerOrderTest` (8), new cases in `DinerTableQuoteTest`, `WhatsappTableOrderTest` | passed |
| `useOrderSubmission.test.js` | passed |
| Whole API suite in the copy, four parts | 1832 of 1833. `DynamicQrTest::test_existing_static_routes_are_unchanged` answered 503 there; it passes in the project (22 of 22), where the built pages exist |
| Browser, 390 px, real server and database with faults switched on | see below |
| After adding it to the project: whole API suite, `vitest run`, `pnpm build` | 1833 passed; 342 passed; 3 of 3 |

Browser: slow answer shows "Sending", Escape and a double tap do nothing, then "received" with the number; answer lost twice after the server saved it leaves one order; reload keeps the basket and its key; changed basket gets the "first order arrived" message with the number, in Arabic; paused restaurant shows the reason and keeps the basket (English).

**Not run:** PostgreSQL, a real phone, Safari, a table QR and a WhatsApp menu in the browser (both covered by API tests).
