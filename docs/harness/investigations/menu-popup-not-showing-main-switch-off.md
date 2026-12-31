# menu-popup-not-showing-main-switch-off — A saved popup card does not show because the main popup switch is off
Status: investigated · 2026-12-28 · Confidence: confirmed (local server) · Verified against: monorepo `e8df7abc` (no uncommitted change in the popup's files, except `packages/ui/src/i18n/index.js`, changed for other work)

## 1. Symptom
The owner set up a card on Dashboard → Menu popup, then opened the guest menu: no popup. Environment, taken from the logs: the local Docker server (`localhost:8080`), restaurant `elmenzlawy`. Expected: the popup opens.

## 2. How it was reproduced
From the local web log (UTC):

| Time | Request | Result |
|---|---|---|
| 20:57:19 | `PATCH /api/dashboard/menu-popup` | main switch on (Claude's live check) |
| 20:58:14 | `PATCH /api/dashboard/menu-popup` | main switch off (end of the same live check) |
| 21:04:05 | `POST …/menu-popup/cards` | owner's card created |
| 21:04:42 | `PUT …/menu-popup/cards/4` | owner's card edited |
| 21:04:14, 21:04:49, 21:04:50 | `GET /api/public/restaurants/elmenzlawy/menu-popup` | 200, 42 bytes: the same size as with the switch off |

No request turned the main switch on after 20:58:14. Local database, read-only: `menu_popup_enabled = false`; card 4 is a combo, `is_active = true`, dated 27 to 31 December.

## 3. Root cause
- **Cause:** the restaurant's main switch is off, and `MenuPopupService::liveCards()` returns no cards when `menu_popup_enabled` is false. Off is the default (migration `2026_12_28_000400`, BR-1).
- **Symptom:** the guest menu gets an empty list and correctly opens nothing (`useMenuPopup.js`).
- **Contributing:** there are two switches. "Show this card" in the form does not turn on "Show the popup" at the top of the page. After saving, `MenuPopupView.vue` closes the form with no prompt; the only signs are a plain help line under the main switch and a grey "Ready" badge (`MenuPopupView.vue:119,176,206`), and "Ready" reads as if all is done.

## 4. Evidence and alternatives ruled out
Switch set to true in memory only, not saved, inside the local app container:
```
switch off -> live cards: 0
switch on in memory only -> live cards: 1 type=combo
stored switch still: false
```
So the card's dates, its items and its own switch are fine. Also ruled out: old build (the popup files are in the running container), failed request (200), and the menu page itself (the log shows cards served while the switch was on, and the earlier live check saw the popup open).

## 5. Impact
Any owner of any venue type who adds a first card and misses the main switch. No money, order, tenant or data effect. The code follows the description; the weakness is usability.

## 6. Fix options
1. **No code:** turn on "Show the popup".
2. **Make it obvious (recommended):** when a card would be live but the popup is off, show an amber notice with a "Turn on" button, and change the "Ready" badge to say the popup is off. Dashboard only; no API or schema change.
3. **Turn the popup on automatically with the first active card.** Fewest steps, but it changes BR-1 and publishes to guests without a separate choice.

Must not change: the off default for existing restaurants, and the public response shape.

## 7. Tests the fix needs
Vitest, next to `apps/web/src/lib/menuPopupForm.test.js`: the rule for when the notice shows (popup off and at least one live card). Then a browser check in Arabic and English. Existing tests did not catch this because the API behaves as described.

## 8. Approvals the fix needs
No migration, payment, order-state or contract change. Anything reaching `main` needs `/release-check` and the owner.

## 9. Open questions and what could not be verified
- The popup is not on https://xorder.io: commit `e8df7abc` has not been pushed. If the owner meant the live site, that is the reason there.
- The popup was not re-opened in a browser with the owner's own card, because that needs the switch saved as on.
