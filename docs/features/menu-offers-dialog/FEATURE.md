# Menu popup: best sellers, offers and combos — menu-offers-dialog
Status: **built, committed locally, not deployed** (2026-12-28) · revised 2026-12-28 (first written 2026-12-15) · Source: the owner, 2026-12-28: "I want to add feature for having popup when open the menu that top seller item. it will be manually added, it can also contain offers, If you buy 2 latte get 1 chess cake for example, Combs got it ??? think about everysingle part" · Verified against: monorepo `456542f0` + working tree of `feat/floor-sections-timers` (cloud and POS live in this one repo)

> This revision replaces the 2026-12-15 description (section 13 lists what changed). The owner approved the build plan (`TECHNICAL.md`) on 2026-12-28. Test results: `TEST_REPORT.md`.

## 1. Summary
When a guest opens the QR menu, a popup shows cards the owner chose by hand: best-selling items, deals ("buy 2 lattes, get 1 cheesecake free") and combos ("latte + cheesecake for 90"). The popup **only shows** offers. It never changes a price; the cashier applies the offer on the till.

## 2. Why
Guests scan, scroll and order the first thing they see, so offers and best sellers get no stage.

| Venue | Fit |
|---|---|
| Café, food truck | Best fit: the guest pays at the counter, where the cashier applies the offer |
| Restaurant | Good: table orders reach the till, which can discount the table's bill |
| Cloud kitchen | Weak: orders are remote, so no cashier meets the guest (section 9, E1) |

## 3. Goal and success
- An owner builds the popup in under two minutes, and the next guest to open the menu sees it.
- A guest understands the offer, knows where it is applied, and closes the popup in one tap.
- No order total, receipt or report changes because of this feature.

## 4. Users, roles and permissions
| Who | Does | Permission |
|---|---|---|
| Owner, or staff allowed to edit the menu | View / add / edit, reorder, switch / delete cards | Existing `menu.view`, `menu.create`, `menu.update`, `menu.delete` (`TenantCapability.php:46-49`); writes also need `subscription.writable`, like the other menu routes (`routes/api.php:445-492`) |
| Guest (no login) | Sees and closes the popup | none |
| Cashier | Applies the offer with the till's existing discount | Existing `pos.discount` (`TenantCapability.php:96`), including its approval limits |

Available on every plan that has the menu; no new plan feature.

## 5. Before this feature
| Fact | Evidence (under `apps/xorder-cloud/apps/`) |
|---|---|
| No popup opens with the menu. No offer record exists. | `menu/src/App.vue` |
| An item can be starred; it then shows a "Popular" badge. | `menu/src/components/MenuGrid.vue:191` |
| Combos exist in the API and appear in the menu's "Offers" section, where a guest can order them. | `routes/api.php:446-487`, `MenuGrid.vue:91`, `DinerOrderPricing.php:135` |
| **The dashboard has no page to create a combo**, so owners cannot make one today. | no combo code in `web/src` |
| An existing combo cannot express "2 lattes + 1 cheesecake" cleanly: a choice has no quantity and cannot be picked twice. | `combo_group_items` migration `2026_06_29_000800`; `DinerOrderPricing::priceCombo` |
| The server prices every guest order from the menu and knows no discount. | `DinerOrderPricing.php` |
| The till can discount one line or the whole order, on a counter sale and on a cloud table. | POS `shared_module/lib/features/sale/widgets/discount_sheet.dart`; `WaiterCheckService.php:50,236-243` |
| The waiter handheld cannot give discounts; only the till can. | `WaiterCheckService.php:141-146` |
| The dashboard cannot change the price of an online order. | `OrderController`: status, accept and reject only |
| Another popup, the review invite, can also open on a return visit. | `App.vue:116-126` |

**UNVERIFIED:** whether the till can discount a pickup or delivery order after accepting it (E1).

## 6. Scope
**In**
- Dashboard: a "Menu popup" page in the Menu section, with one on/off switch and an ordered list of cards.
- Three card types: **best seller**, **deal**, **combo**.
- Diner menu: the popup.

**Out**
- Any price change, free line or automatic discount, on the menu, the cloud or the till.
- Any till, waiter-app or cloud/till contract change.
- Automatic "most ordered" ranking.
- Orderable combos and a page for managing them. The existing combo API and the menu's Offers section stay as they are.
- Coupons, loyalty, push or WhatsApp campaigns, offer reports, different popups per branch.

## 7. Behavior and business rules

**The popup**
- **BR-1** Off by default. The owner turns it on with one switch.
- **BR-2** It opens **every time the menu page is opened or refreshed**. It does not reopen while the guest moves around inside the menu (branches page, language change, closing the cart).
- **BR-3** All live cards appear in one popup, in the owner's order, mixed types allowed. At most 10 cards can be switched on.
- **BR-4** With no live card, there is no popup and no empty box.
- **BR-5** It closes with a tap anywhere on the screen, cards included, or Escape (D13). The menu loads first and never waits for it.
- **BR-6** It appears only on the menu itself, not on order tracking (`/menu/o/…`) or order-number pages (`/menu/p…`).
- **BR-7** Never two popups at once: if the review invite is due, it shows first and this one follows when it closes. If the invite only becomes due while this popup is already open (possible at a table, or when the check takes over 4 seconds), it waits until the popup closes.

**The cards**

| | Best seller | Deal | Combo |
|---|---|---|---|
| Owner enters | Picks one menu item | "Buy" item(s) with quantity, "get" item(s) with quantity, and free or a stated benefit | Items with quantities, and one combo price |
| Example | Latte, 60 | Buy 2 lattes, get 1 cheesecake free | 1 latte + 1 cheesecake, 90 |
| Name, photo, price | Always live from the menu item | Own title; optional text and photo. Without a photo, up to three photos of its menu items | Same as a deal |

- **BR-8** Best sellers are **chosen by hand**. The system never ranks or adds one.
- **BR-9** In a deal or combo, each item is either picked from the menu or typed as a name just for that offer. A typed item is text on the card: it is not added to the menu and cannot be ordered.
- **BR-10** Every card has its own on/off switch and optional start and end date and time, in the restaurant's timezone. It is live when switched on and inside its dates.
- **BR-11** A best seller is hidden while its item is unavailable, deleted, in a hidden category, or outside the category's serving hours; it returns by itself. A deal or combo is hidden while **any** menu item it uses is unavailable for those reasons, so guests are never promised something the kitchen does not have.
- **BR-12** The dashboard tells the owner why a card is not showing: off, scheduled, ended, "item unavailable", or "hidden: popup is off" while the popup itself is switched off. If a card would show but the popup is off, a notice says so and offers "Turn on the popup".

**Money**
- **BR-13** **View only.** The cart, the WhatsApp message, the table quote and the stored order all keep normal menu prices.
- **BR-14** ~~Every deal and combo card says "Applied at the cashier".~~ Removed by the owner on 2026-12-28 (D9): the guest popup carries no such line. The dashboard page still tells the owner that the cart charges the full price and the cashier must apply the offer.
- **BR-15** **Look only.** No card of any type leads anywhere: no link, no item details, no "Add to cart". A tap on a card only closes the popup (D13). The guest orders from the menu as usual.

**Always**
- **BR-16** Text follows the restaurant's enabled content languages (`ContentLanguages`), with the same fallback as menu items.
- **BR-17** Cards belong to one restaurant. Items from another restaurant are refused.

## 8. Acceptance criteria
- **AC-1** Given the popup is on with a live best seller, deal and combo, when the menu opens, then all three show in the owner's order.
- **AC-2** Given the popup was closed, when the page is refreshed, then it opens again; when the guest visits the branches page and returns, or changes language, then it does not.
- **AC-3** Given the switch is off, or no card is live, then no popup appears.
- **AC-4** Given a best seller's price or photo changes in the menu, when the menu is next opened, then the card shows the new one.
- **AC-5** Given a card dated 1–7 January, then it shows only between those moments in the restaurant's timezone.
- **AC-6** Given cheesecake is marked unavailable, then "buy 2 lattes, get 1 cheesecake" is hidden, and it returns when cheesecake is available again.
- **AC-7** Given that deal is showing, when a guest orders 2 lattes and 1 cheesecake, then all three are charged at menu price and the stored order equals one placed with the popup off.
- **AC-8** Given any card, when the guest taps it, then the popup closes, nothing opens and the cart does not change (D13). No card shows "Applied at the cashier" (D9).
- **AC-9** Given an offer with a typed item, then that name appears on the card and nowhere in the menu, item list or till.
- **AC-10** Given another restaurant's card id, then the dashboard API answers 404; another restaurant's item id, or a foreign card id inside a reorder list, gives 422; a user without the matching `menu.*` right gets 403; a read-only subscription cannot save.
- **AC-11** Given 10 cards are on, when an eleventh is switched on, then it is refused with a clear message.
- **AC-12** Given the popup data fails or is slow, then the menu still works and shows no error.
- **AC-13** Given the review invite is due, then it shows first; if it becomes due while the popup is open, it waits for the popup to close. The two never overlap.
- **AC-14** On a phone, in Arabic (RTL) and English, the popup is readable, long lists scroll inside it, a tap anywhere closes it, and keyboard focus stays inside.

## 9. Edge cases and failure modes
| # | Case | Behavior |
|---|---|---|
| E1 | **Orders with no cashier moment** (delivery, WhatsApp, venues without the till) | Nobody can apply the offer in the system: the dashboard cannot reprice, and the stored total stays at full price. The offer page warns the owner. |
| E2 | Guest orders by QR and expects the free item | Nothing in the popup tells the guest (D9). Staff must be told about running offers; the owner can write a line in the offer text. |
| E3 | How many free items for 4 lattes | The cashier decides; the owner can write a limit in the offer text. |
| E4 | Guest keeps the page open past an offer's end | The card can stay until refresh. The cashier has the final word. |
| E5 | A menu item in an offer is deleted | The card hides, and the dashboard asks the owner to fix it. |
| E6 | Ordering is paused, display-only menu, or guest outside the table's allowed area | The popup still shows; it does not depend on ordering. |
| E7 | An item has sizes | The card says which size in its text. A best seller shows the same price as its menu card. |
| E8 | Poor signal (food truck) | The menu comes first; the popup appears if its data arrives, otherwise not at all. |
| E9 | Two staff edit the same card | Last save wins, as for menu items today. |
| E10 | Restaurant or menu not publicly visible | No popup data is served. |

## 10. Impact
| Area | Change |
|---|---|
| Cloud API | New card records, dashboard endpoints and a public read. Exact shapes belong to `/implement`. |
| Database | Additive only: new table(s) and one on/off setting. PostgreSQL behavior must be reviewed by reading, because tests run on SQLite. |
| Dashboard | One page in the Menu section of the side menu; image upload reuses `uploads/image` (`routes/api.php:1021`). |
| Diner menu | One popup component, loaded separately so the first screen stays light. |
| Till, waiter app, contract | None. |
| Orders, totals, reports | None. |
| Languages | New strings in Arabic and English. |
| Deploy | Cloud only. No till release. |

## 11. Dependencies, known gaps, risks
- **R1 Broken promise (main risk).** The popup says "free" and the cart charges full price. Since D9 the popup no longer says who applies the offer, so this risk is higher.
- **R2 Annoyance.** Opening on every refresh was chosen by the owner; regulars and tables that reload will see it often. Reducing it later is a small change.
- **R3 No measurement.** Cashier discounts are not linked to a card, so nobody can report how often an offer was used.
- **R4 Priority.** The owner's standing priority since 2026-12-02 is stabilising the cloud before new features.
- Related till bug, not needed here: **XORD-150**, a till combo on a cloud table is presumably refused. A cashier should use a discount there, not a till combo.

## 12. How it will be tested
| AC | Proof |
|---|---|
| AC-1, 3, 4, 5, 6, 9, 10, 11 | Cloud feature tests (PHPUnit, SQLite) on the dashboard and public endpoints |
| AC-7 | Cloud feature test: same order with the popup on and off, equal totals and lines |
| AC-2, 13 | Vitest on the "when to open" rule, plus a browser check |
| AC-8, 12 | Browser check, including a failed popup request |
| AC-14 | **A person** on a real phone, Arabic and English |

## 13. Decisions and open questions
**Decided**
| # | Date | Decision |
|---|---|---|
| D1 | 2026-12-15 | The popup is on the diner menu, when it opens. |
| D2 | 2026-12-15 | An offer uses current menu items or items added just for the offer. |
| D3 | 2026-12-28 | Best sellers are added **by hand**. Replaces the automatic/picked choice of 2026-12-15. |
| D4 | 2026-12-28 | Confirmed: "It will be view only, all other things should be handled in pos side". |
| D5 | 2026-12-28 | It shows every time the menu opens. Replaces "once per visit". |
| D6 | 2026-12-28 | Available on all plans with a menu. |
| D7 | 2026-12-28 | One popup holds best sellers, offers and combos together. Replaces "latest offer **or** top items". |
| D8 | 2026-12-28 | "Nothing, look only": no card is tappable, best sellers included. |
| D9 | 2026-12-28 | The owner had "Applied at the cashier" removed from the guest popup. Replaces BR-14. |
| D10 | 2026-12-29 | A photo alone on a card is shown whole, never cropped: the owner's photo may be a poster with words. Two or three item photos still share a cropped strip. |
| D11 | 2026-12-29 | The popup is centred on every screen size, phones included. |
| D12 | 2026-12-29 | The popup has no window panel and no visible title: the cards sit straight on the dimmed menu. Screen readers still hear the title. |
| D13 | 2026-12-29 | No close icon: a tap anywhere on the screen, on a card too, closes the popup. A close button that is never seen stays for screen readers. |

**Assumptions, used unless the owner says otherwise**
- **A1** "Handled in pos side" means the cashier uses the till's **existing** discount; no till work is requested.
- **A2** "Combs" means combos, shown as view-only cards.
- **A3** An offer-only item is now just text on the card. The old plan created a hidden menu item, which a view-only popup does not need.
- **A4** At most 10 cards switched on.
- **A5** At most 100 cards kept per restaurant, on or off. Added after review; the owner can change it.
- **A6** Dates from 2000 to 2099 only.
- **A7** A text that exists only in a switched-off language still shows to guests, as for menu items. The form shows it to the owner, and emptying it empties both languages.

**Open:** none. (O1, tapping a best seller, was decided as D8.)

**Suggestions, not in scope**
- S1 Show running offers to the cashier on the till.
- S2 Apply deals automatically on QR orders.
- S3 A dashboard page for real, orderable combos.

Next: a person checks AC-14 on a real phone. Pushing, and anything reaching `xorder-cloud` `main` (after `/release-check`), each need their own approval. No payment, order-state, permission or contract change.
