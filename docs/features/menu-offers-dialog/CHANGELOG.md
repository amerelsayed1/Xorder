# Changelog — menu-offers-dialog

- 2026-12-29 — At the owner's request the popup's white window panel and its title are gone (D12); the title stays as the screen-reader name. The close icon is gone too: a tap anywhere, cards included, closes the popup (D13). Not committed.
- 2026-12-29 — At the owner's request a single photo is shown whole instead of cropped (D10), and the popup sits in the centre of the screen on phones too, not at the bottom edge (D11). Not committed.
- 2026-12-28 — "Applied at the cashier" removed from the guest popup at the owner's request (D9, replaces BR-14). Not committed.
- 2026-12-28 — Guest popup redesigned after the owner's feedback: large photos (the items' own when the card has none), bold title and price, buy/get panels, a bottom sheet on phones. A text equal to the title is not repeated. Lines in the public answer gained `image_url`. Not committed.
- 2026-12-28 — Dashboard says clearly when the popup is off while cards are ready, with a "Turn on the popup" button; the "Ready" badge now reads "Hidden: popup is off". Cause: `docs/harness/investigations/menu-popup-not-showing-main-switch-off.md`. Not committed.
- 2026-12-28 — After review: overlapping saves cannot mix, emptied texts clear both languages, removed items are named as removed, limit of 100 kept cards, date range, "Ready" label.
- 2026-12-28 — Built (not deployed): popup cards and switch in the cloud, "Menu popup" page in the dashboard, look-only popup in the diner menu. Three additive migrations, not run on any real database.
- 2026-12-28 — Description and plan rewritten: best sellers by hand, view only, every opening, all plans, nothing tappable (D3–D8).
- 2026-12-15 — First description.
