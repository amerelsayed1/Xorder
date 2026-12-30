# Test plan
| Rule | Test |
|---|---|
| BR-1, 2, 3 (server) | `tests/Feature/Pos/PosTableMoveTest.php` |
| BR-1, 3, 4, 6 (till) | `apps/xorder_pos_cloud/test/data/platform_table_move_test.dart` |
| BR-1, 4, 5 on screen | `packages/shared_module/test/features/change_table_test.dart` |
| BR-6 Offline till | `park_ticket_test.dart`, `floor_two_tills_test.dart` |

By hand: two real tills and a phone; a move while guests are ordering, on PostgreSQL; a move with the network cut.
