# Test report — receipt-profile-preview (2026-12-27)

| Check | Command | Result |
|---|---|---|
| Builder unit tests | `cd apps/xorder-cloud && npx vitest run apps/web/src/lib/receiptPreview.test.js` | 6 passed |
| All Vue unit tests | `cd apps/xorder-cloud && pnpm test` | 18 files, 130 passed |
| Dashboard build | `pnpm --filter @xorder/web build` | built |
| In the browser (vite on :5180 against the local Docker API, owner of `elmenzlawy`) | manual | Arabic page: preview beside the form at 2000 px wide, logo, name, phone, address, TAX REG, header and footer notes; typing a trade name updated the preview without saving (reloaded, nothing saved); English dashboard keeps the Arabic slip (restaurant language); 768 px: preview below the form, no horizontal overflow |

Not checked: dark theme; a restaurant whose language is English; comparison against a freshly printed paper slip.
