# Test plan — library-size-item-prices

| Criterion | Test |
|---|---|
| AC-1 effective prices everywhere, no bleed | `LibrarySizeItemPricesTest::test_the_item_sells_the_library_sizes_at_its_own_prices_and_others_keep_the_library_ones`, `…test_pos_bootstrap_and_waiter_menu_keep_library_groups_and_add_per_item_overrides` |
| AC-2 charged price (diner, cloud POS) | `…test_a_diner_order_and_the_cloud_pos_charge_the_items_own_size_price` |
| AC-3 not offered hidden and refused | `…test_a_size_the_item_does_not_sell_is_hidden_and_refused` |
| BR-9 one size stays offered | `…test_at_least_one_size_stays_on_sale` |
| AC-4 / AC-5 rename keeps, new size falls back | `…test_a_library_rename_keeps_item_prices_and_a_new_size_starts_at_the_library_price` |
| BR-7 removed size drops rows | `…test_removing_a_size_from_the_library_drops_its_item_prices` |
| Old client keeps rows; detach drops | `…test_an_old_client_without_option_prices_keeps_them_and_detaching_drops_them` |
| BR-2 price pair from one source | `…test_an_item_price_without_a_sale_drops_the_library_sale_price` |
| Sale price validation | `…test_sale_prices_must_undercut_the_items_price` |
| AC-7 tenant + group ownership | `…test_only_sizes_of_the_linked_library_group_of_this_restaurant_are_accepted` |
| Arabic digits | `…test_arabic_digits_are_accepted_for_item_size_prices` |
| AC-6 stored item price | asserted inside the AC-1 test |
| AC-8 editor UI (ar/en, RTL) | `apps/web` build only; **needs a person** (no JS test framework) |
| AC-9 old POS ignores additive key | existing `Pos/PosProvisioningTest` keeps passing (shape keys unchanged); POS side **not tested** |
| Waiter round pricing (WaiterCheckService) | **gap**: covered only through the shared `orderedOptionGroups()` path; no waiter-round test (file owned by another session) |
