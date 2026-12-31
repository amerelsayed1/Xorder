# Test plan — pos-replace-till-on-setup

| AC / BR | Test |
|---|---|
| AC-1, BR-1 | `shared_module/test/features/auto_placement_test.dart` "a till already in service on the branch stops it registering…"; "a till in service on ANOTHER branch does not stop it" |
| AC-2, BR-2 | `auto_placement_test.dart` "picking it and confirming takes that till over…"; `replace_till_step_test.dart` "replacing asks first…"; cloud `PosProvisioningTest::test_another_computer_replaces_an_active_till_and_the_old_one_is_cut_off` |
| AC-3, BR-6 | cloud `test_another_computer_replaces_…` (current token), `test_a_replaced_till_that_rotated_its_token_keeps_neither_token` |
| AC-4, BR-4 | `auto_placement_test.dart` "a till with an open shift or unsent sales cannot be picked"; `replace_till_step_test.dart` first test and "a blocked till says why…" |
| AC-5, BR-5 | cloud `test_a_till_with_an_open_shift_cannot_be_taken_by_another_computer`, `test_once_the_shift_is_closed_the_till_can_be_replaced` |
| BR-8 | cloud `test_the_same_computer_reclaims_its_own_till_even_with_a_shift_open` |
| AC-6, BR-7 | `auto_placement_test.dart` "adding a new till beside it still registers"; existing seat-limit tests |
| AC-7 | existing `auto_placement_test.dart` "one branch and no waiting till…", "a till waiting to be adopted…" |
| AC-8 | `replace_till_step_test.dart` "the step and the alert read in Arabic…" + refusal mapping test; **a person looks** at the alert on a real till |
| Tenant boundary | cloud `test_another_tenant_cannot_issue_a_code_to_take_over_a_till` |
| Parsing | cloud app `test/data/cloud_provisioning_owner_test.dart` "each till carries what it last reported…" |
| End to end | **a person**: reset the till on the local stack, replace, check the dashboard count and that the old till is signed out |

Gaps: two computers replacing the same till at once (row lock; not tested); PostgreSQL lock behaviour (SQLite suite).
