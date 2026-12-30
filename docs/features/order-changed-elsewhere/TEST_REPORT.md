# Test report, 2026-12-29
macOS, uncommitted tree on `e8df7abc`, after the review fixes.

| Command | Result |
|---|---|
| `vendor/bin/phpunit`, all files in 4 parts, SQLite, throwaway `APP_KEY` | 1,855 passed |
| `vitest run` from `apps/xorder-cloud` | 366 passed, 41 files |
| `pnpm build` | exit 0 |
| New: `OrderChangedElsewhereTest` 7, `ordersOldScreen.test.js` 10 | passed, in the runs above |
| Before the review fixes, server check switched off | 4 of the 7 server tests failed |
| Before the review fixes, six parts of the page switched off one at a time | 1 to 4 page tests failed each time |

Not tested: the page in a browser, and two presses at the same moment on PostgreSQL (the lock was reviewed by reading).
