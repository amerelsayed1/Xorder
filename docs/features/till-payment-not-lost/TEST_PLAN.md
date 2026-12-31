# Test plan
| Rule | Test |
|---|---|
| BR-1, BR-2 | `apps/xorder_pos_cloud/test/data/platform_settling_orders_test.dart`, group "a payment whose first answer was lost" (7) |
| BR-1 (screen), BR-3 to BR-6 | `packages/shared_module/test/features/payment_not_saved_test.dart` |
| Server reply | `PosTableChecksTest` |

By hand, not done: cut the network on a real cloud till during a table payment; a real card terminal; Windows.
