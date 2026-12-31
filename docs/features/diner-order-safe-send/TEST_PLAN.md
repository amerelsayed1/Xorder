# Test plan
| Rule | Test |
|---|---|
| BR-1 | `test_the_same_basket_twice_is_one_order_and_one_alert`, `test_two_at_the_same_moment_are_one_order`, `test_a_table_round_sent_twice_is_billed_once`, `test_a_whatsapp_order_sent_twice_waits_once_and_lands_on_the_bill_once` |
| BR-2 | `useOrderSubmission.test.js`: reload, half an hour |
| BR-3 | `test_a_basket_changed_after_it_was_sent_is_told_so_and_not_ordered`; JS "a changed basket learns" |
| BR-4 | `test_the_first_order_is_confirmed_even_after_ordering_was_paused` |
| BR-5, 6 | JS states; browser for the basket, analytics by reading |
| BR-7 | JS refusal and unknown cases |
| Tenant | `test_a_key_means_nothing_at_another_restaurant` |
