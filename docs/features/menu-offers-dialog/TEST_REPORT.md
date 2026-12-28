# Test report — menu-offers-dialog
2026-12-28, on `456542f0` + working tree, before the commit. API tests used in-memory SQLite and a throwaway `APP_KEY` set only in the shell.

| Command | Result |
|---|---|
| `php artisan test --filter MenuPopup` (in `apps/xorder-cloud/apps/api`) | 27 passed, 339 assertions |
| Full API suite: `vendor/bin/phpunit` in 4 parallel parts covering every test file | 1,792 passed, 0 failed (509 + 501 + 669 + 113) |
| `npx -y pnpm@9.12.0 test` (in `apps/xorder-cloud`) | 22 files, 191 passed |
| `npx -y pnpm@9.12.0 build` | 3 of 3 successful; the popup is its own small file |

The full run was made on the final code. No cloud source file changed while it ran.

## Browser (built-in browser, stub API that replays responses captured from the real controllers)
| Checked | Result |
|---|---|
| Popup at 375 px, Arabic and English | Readable, no sideways scroll |
| Clicking every element of every card | Nothing opens, cart storage unchanged; close is the only button |
| Close button, outside tap, Escape | Each closes it |
| After closing: language change, opening an item | Popup does not return; it does after a refresh |
| Keyboard | Focus starts on close, stays inside, also after focus is lost to the page |
| 480 px high screen | List scrolls, close button stays visible |
| Failed popup request | Normal menu, no message |
| Review invite due / slow check | Invite first / popup first, invite kept and shown after it closes |
| Dashboard page, both languages, desktop and 375 px | List, reorder, switches, form errors, saving a deal |

## Independent review
Two separate read-only reviews (code; security and schema). No tenant, permission or money defect. Fixed as a result:
- Two overlapping saves of one card could mix their contents, or fail with an error. The card is now re-read under the lock. The two tests for this fail without the fix.
- A deal changed to "free" could keep showing a hidden translation such as "Half price". The form now shows the text guests see, and emptying it empties both languages.
- A removed item was described as temporarily unavailable.
- Smaller: out-of-range dates and positions, non-numeric card ids, at most 100 kept cards, line errors staying on their line, a form closed while saving, keyboard focus, a "Ready" label while the popup is off.

## Not proven
- **A real phone** (AC-14): a person must check it, in Arabic and English.
- **PostgreSQL:** migrations and locking were reviewed by reading only.
- **Real parallel saves:** simulated with an older copy of the card.
- **Screens against the real API:** the browser used the stub; the API is proven by its own tests.
- The hand-over between the two popups in `App.vue`, and the 8-second limit, have no automated test. The hand-over was checked in the browser; the limit was not.
- Not tried in the browser: photo upload, dark theme, the empty and load-error states, the delete confirmation, saving a best seller, and the hidden-language field.
- The keyboard-focus fix was checked with a simulated key press only.
- The review fixes had no second independent review. Schema was covered by the security review, not a separate database review.
- AC-9 for the till: only "the till is not told to download anything new" is tested.
