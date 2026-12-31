# Test plan — menu-offers-dialog
`API` = `apps/xorder-cloud/apps/api/tests/Feature/MenuPopupTest.php`; `Vitest` = `useMenuPopup.test.js`, `menuPopupForm.test.js`, `nav.config.test.js`; `Browser` = local dev server with a stub API. Results: `TEST_REPORT.md`.

| Criterion | Proof |
|---|---|
| AC-1 order, mixed types | API `all_three_kinds_show_together…`; Browser |
| AC-2 every load, not inside the visit | Vitest; Browser |
| AC-3 off or nothing live | API `nothing_shows_while…`, `a_hidden_or_unknown_restaurant…` |
| AC-4 live price and photo | API `a_best_seller_shows_the_price_and_photo…` |
| AC-5 dates in local time | API `a_card_shows_only_between_its_dates…` |
| AC-6 unavailable item | API `an_offer_hides_while…`, `serving_hours…` |
| AC-7 order price unchanged | API `an_order_is_priced_the_same…` |
| AC-8 nothing tappable, cashier note | Browser |
| AC-9 typed names stay on the card | API `the_diner_gets_no_item_ids…` |
| AC-10 tenant, rights, read-only | API `another_restaurants…`, `each_right…`, `a_lapsed_subscription…`, `a_guest_cannot…` |
| AC-11 limit of 10 | API `an_eleventh_card…` |
| AC-12 failed or slow request | Vitest; Browser (failed request) |
| AC-13 review invite order | Vitest; Browser |
| AC-14 phone, RTL, focus | Browser at 375 px; **a person on a real phone** |

Beyond the criteria, API tests also cover overlapping saves, a card deleted during an edit, values PostgreSQL would refuse, and texts left in a hidden language.

Not testable here: PostgreSQL behavior, and two people switching on the tenth card at the same moment (SQLite has no row locks).
