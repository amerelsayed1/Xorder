# Test plan: dine-in-order-review-flag

The matrix maps each criterion to its test. Executed results are in `TEST_REPORT.md`.

| Criterion | Test (path · name) |
|---|---|
| AC-1 new phone | cloud `tests/Feature/RoundReviewFlagTest.php` · `test_a_first_time_phone_flags_the_round_new_customer`, `test_a_returning_phone_typed_in_arabic_digits_is_still_recognised` |
| AC-2 nothing unusual | same file · `test_a_returning_phone_with_no_other_signal_is_not_flagged`, `test_a_branch_that_knows_no_wifi_addresses_never_flags_off_network` |
| AC-3 no phone (and D6) | same file · `test_no_phone_flags_the_round_no_phone`, `test_a_failed_directory_upsert_flags_no_phone_and_still_takes_the_order` |
| AC-4 Wi-Fi | same file · `test_an_order_from_outside_the_known_wifi_is_flagged_off_network`, `test_an_order_from_the_known_wifi_is_not_flagged` |
| AC-5 fence as a signal | same file · `test_the_table_context_asks_for_location_only_as_a_signal_for_a_fenced_branch`, `…scan_without_location_off_site_and_still_takes_it`, `…location_outside_the_fence_off_site`, `test_a_location_inside_the_fence_is_not_flagged`, `test_while_the_fence_is_enforced_off_site_never_fires`, `test_several_signals_are_all_recorded_strongest_first` |
| AC-5 menu side | `apps/xorder-cloud/apps/menu/src/composables/useTableSession.js`. **No JS test framework**: `pnpm build` only, plus a person on a phone (allow, deny and no fix all still open the menu). |
| AC-6 not for other orders | same file · `test_an_order_with_no_table_session_is_never_flagged`, `test_a_whatsapp_mode_table_order_is_never_flagged`; `WaiterRoundCheckTest` · `test_a_round_the_waiter_sends_is_never_flagged` |
| AC-7 till reads | cloud `tests/Feature/Pos/PosRoundCheckTest.php` · `test_an_unflagged_table_carries_no_new_keys`, `test_a_flagged_round_shows_on_the_floor_and_the_check`, `test_the_floor_etag_moves_when_a_round_is_flagged_and_again_when_cleared` |
| AC-8 clear | same file · `test_clearing_records_who_and_when_and_leaves_the_bill_version_alone`, `test_clearing_twice_is_a_harmless_repeat`, `test_any_staff_member_holding_pos_operate_may_clear`; waiter `tests/Feature/Pos/WaiterRoundCheckTest.php` · `test_the_waiter_sees_the_flag_and_clears_it_as_themself`, `test_a_repeat_clear_and_an_unknown_round_behave` |
| AC-9 tenant and branch | `PosRoundCheckTest` · `test_a_table_of_another_branch_is_not_found`, `test_a_table_of_another_restaurant_is_not_found_and_untouched`, `test_an_unknown_cashier_is_refused_and_nothing_changes`, `test_a_staff_member_without_pos_operate_is_refused`; `WaiterRoundCheckTest` · `test_another_restaurants_waiter_cannot_clear_this_round`, `test_without_a_signed_in_waiter_nothing_is_cleared` |
| AC-10 money and order unchanged | `RoundReviewFlagTest` · `test_a_flagged_round_is_priced_versioned_and_kept_exactly_like_a_trusted_one`, `test_a_failure_working_out_the_flag_never_refuses_the_order` |
| Waiter permission (review fix) | `WaiterRoundCheckTest` · `test_a_waiter_who_lost_pos_operate_after_signing_in_cannot_clear` |
| POS: till reads and clears | `apps/xorder-pos/apps/xorder_pos_cloud/test/data/platform_round_check_test.dart` (7 tests: parse, older platform, malformed, a clear made elsewhere re-read without a version change, clear as the cashier, offline/refused/no cashier, older API) |
| POS: till UI, en and ar | `apps/xorder-pos/packages/shared_module/test/features/round_to_check_test.dart` (7: cart banner and Checked, Arabic, no clearer means no button, empty, floor marker, an open table following the flag, copyWith/clearTable) |
| POS: waiter LAN wire | `apps/xorder-pos/packages/xorder_waiter_link/test/waiter_link_test.dart` (Checked as the waiter; not found, unavailable and refused; shift needed; wire trip with older peers) |
| POS: till forwards a waiter's clear | `apps/xorder-pos/packages/shared_module/test/features/waiter_link/till_waiter_backend_test.dart` (pass-through to floor and check; forward as waiter, offline → unavailable, refusal → refused, no clearer → not found) |
| POS: waiter app, en and ar | `apps/xorder-pos/apps/xorder_pos_waiter/test/waiter_flow_test.dart` · `a flagged diner round: marked on the floor, explained on the check, cleared by Checked`, `in Arabic the flag reads in Arabic` |
| AC-11 (person) | Not automatable: a real cloud till and handheld, in Arabic (RTL) and English. |

Not exercised: PostgreSQL behavior of the migration (reviewed by reading); the cloud waiter flavor against the live platform; a real browser's geolocation prompt.
