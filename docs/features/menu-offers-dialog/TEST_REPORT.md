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

## 2026-12-28 — live check on the local server (real API, PostgreSQL 16, restaurant elmenzlawy)
Built-in browser, guest menu at 375 px. The popup tables were created by the normal local start.

| Checked | Result |
|---|---|
| Adding a deal, a best seller and a combo in the dashboard | Saved and listed |
| Popup switch off / on | Guests get 0 / 3 cards |
| Guest menu in Arabic and English | Popup opens, readable, no sideways scroll in English |
| Reload | Opens again |
| Tapping a card | Nothing happens; one control (close) |
| One card off | Only that card disappears |

This closes "Screens against the real API" and "saving a best seller" above. Still not proven: a real phone (AC-14). Seen: the guest menu always starts in the restaurant's default language, so an English reader sees the popup in Arabic first.

## 2026-12-28 — "Popup is off" notice and guest popup redesign (on `e8df7abc` + working tree, not committed)
| Command | Result |
|---|---|
| `php artisan test --filter 'MenuPopup\|PublicMenu'` | 44 passed, 391 assertions (1 new, 1 updated) |
| `pnpm test` (in `apps/xorder-cloud`) | 24 files, 204 passed (6 new for this change) |
| `pnpm build` | 3 of 3 successful |

Browser, dev servers with the local API. The popup's answers were replaced for the check, so nothing was saved:
- Guest popup: combo, deal, best seller on sale, and a combo whose photo fails. Arabic on desktop and at 375 px, English at 375 px. No sideways scroll, one button (close), Escape closes it, Tab stays inside.
- Dashboard notice: Arabic desktop and English 375 px. "Turn on the popup" removes the notice, the badge becomes "Showing", and the focus moves to the main switch.

Not proven: the item photos against the rebuilt local server (its API is still the older build), a real phone (AC-14), and the full API suite was not run again.

After removing "Applied at the cashier" (D9): `pnpm test` 204 passed, `@xorder/menu` build successful. Not looked at again in the browser.

## 2026-12-29 — whole photo and centred popup, on the rebuilt local server (working tree, not committed)
| Command | Result |
|---|---|
| `pnpm test` (in `apps/xorder-cloud`) | 24 files, 204 passed. None covers layout |
| Docker build of `app` and `web` | Successful; `localhost:8080` restarted, database container untouched |

Built-in browser, real API, restaurant elmenzlawy, one combo with a square photo:
- Whole photo, equal space above and below at 1024x768, 375x812 and 360x600. At 360x600 the list scrolls by 21 px.
- Arabic at all three sizes, English at 375x812. No sideways scroll at 375 px, Escape closes it, no "Applied at the cashier".

- Cards added to the open page only, 375x812: four cards scroll with nothing squeezed, two photos share a 180 px strip, a 1:4 photo is whole with plain bands at its sides, a 4:1 photo is whole.

Not proven: a real phone (AC-14).
