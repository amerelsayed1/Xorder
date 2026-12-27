# CO Coffee: what would make the system easier for the client

Observed while doing the price change in the dashboard on 2026-11-27 (items edit form, add-ons page, create form). Each is an observation, not a decided change; confirm in source before building.

## Blocking or confusing now
1. **Item creation fails silently.** Saving a new item returned HTTP 422 and the page showed nothing: no toast, no message, the form just stays. Source (`MenuItemController::store`) returns "Your plan allows up to N menu items. Upgrade to add more." as a 422 when the plan's item cap is reached, so this is very likely the cause (response body not seen). The form should show that message. UNVERIFIED: the cap value for this client's plan.
2. **No visible item usage versus plan cap.** The owner cannot see "149 of N items" anywhere on the items page, so a cap is discovered only by failing to save.
3. **Counts disagree.** The dashboard card says 253 items (123 available, 130 unavailable); the items page says 149 items across 16 sections, 26 hidden. The export has 253 rows. One of these counts something different (for example other branches or hidden or uncategorised items) and nothing explains it.

## Time savers for repeated work
4. **No inline or bulk price edit.** Changing 16 prices took 16 round trips through the edit form. An editable price column in the list, or a price-only import that leaves other fields alone, would have been much faster. The current import clears descriptions, discounts, availability and featured flags when those cells are blank.
5. **Size groups are per item and take absolute prices.** That matches how sizes are sold (Medium 120, Large 135), but the same Medium and Large pair had to be typed separately on each drink. A reusable size template with "plus 15" or per-item prices would save time. Editing a price twice is also easy to get out of step, because the item price follows the first size.
6. **Flavour groups are copied per item.** French Coffee and Frappe each hold their own inline flavour list. A shared library group would let the client change a flavour price once. The add-ons library has only 3 groups.
7. **Saving returns to the list without the category filter.** After each edit the page lands on the first category, so working down a category means re-selecting it.
8. **Search is filtered by the current category.** Typing a name in search while a category is selected shows "no items" even though the item exists under All items.

## Menu quality
9. **English names and spellings.** Many options have no English name, and one size was spelled "Meduim" (fixed on CAPPUCINO). Pages could warn about empty English fields when the restaurant is bilingual.
10. **Add-ons exist two ways.** Extras sold as menu items (category EXTRA BAR: "flavour" 25, "ex.sauce.." 10) and extras as option groups (French Coffee flavours +10). The cashier may add the wrong one, and the prices can drift apart.
11. **Flavour prices on Frappe are all 0.00.** The existing flavour group on FRAPPE lists Classic, Caramel, White Chocolate, Chocolate, Spanish and Salted Caramel at 0. The client's receipt shows +20 on flavours for Frappe and Frappuccino. Needs the client's answer before editing.
12. **Wrong address redirects silently.** `/admin/addons` goes to the dashboard; the page lives at `/admin/extras`. Minor.

## Suggested for support to tell the client
- They are on a free trial with 3 days left (banner). The item cap and any plan change are theirs to decide.
- Keep one spelling per drink in both languages; check the English side.
