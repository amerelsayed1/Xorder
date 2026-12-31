# API: pos-reconnect-sync

No endpoint, request or response changes. The till calls what it already called, at other times:

| Endpoint | Change in use |
|---|---|
| `POST /api/pos/terminals/heartbeat` | Every 15, 30, then 60 s (±20%) while the platform cannot be reached |
| `POST /api/pos/orders` and the shift, cash, refund and customer endpoints | Up to 25 a batch, batches 20 s apart while a full one keeps moving |

A `429` from any of the sending endpoints ends the pass, is not counted against the record, and is tried again after about 60 s. Old tills and old servers are unaffected.
