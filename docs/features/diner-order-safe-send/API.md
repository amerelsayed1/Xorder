# API
`POST /api/public/restaurants/{slug}/orders`, additive:

| | |
|---|---|
| Request | `client_key` (optional UUID): the basket's own id |
| 201 | recorded now (as before) |
| 200 | already recorded under this key with the same basket: same body as the first answer |
| 409 | already recorded under this key, but the basket differs. `data` is the first order (`id`, `code`, and tracking fields when it has them), `message` explains it |

Without `client_key` nothing changes. The key is looked up within the restaurant only. The menu now sends `X-Locale`.
