<?php

namespace Tests\Feature\Pos;

use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * POS-BE-038 on the till wire (dine-in-order-review-flag AC-7…AC-9):
 * `rounds_to_check` on the floor and the check, and
 * POST /api/pos/tables/{table}/rounds/{round}/checked.
 *
 * The flagged round is set up by stamping `review_reasons` on a sent round:
 * how a diner's round earns them is RoundReviewFlagTest's job.
 */
class PosRoundCheckTest extends PosTestCase
{
    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = $this->makeTable($area, $this->restaurant, $this->branch);

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function makeTable(DiningArea $area, Restaurant $r, Branch $b): DiningTable
    {
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $r->id;
        $t->branch_id = $b->id;
        $t->save();

        return $t;
    }

    /** Send one round to the table, then flag it as a diner round would be. */
    private function sendFlaggedRound(array $reasons = ['new_customer']): OrderRound
    {
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk();

        $round = OrderRound::withoutGlobalScopes()->latest('id')->firstOrFail();
        $round->forceFill(['review_reasons' => $reasons])->save();

        return $round;
    }

    private function clear(int $round, ?int $userId = null, ?int $tableId = null)
    {
        return $this->postJson('/api/pos/tables/'.($tableId ?? $this->table->id)."/rounds/{$round}/checked", [
            'acting_user_id' => $userId ?? $this->owner->id,
        ], $this->h);
    }

    private function floorTable(): array
    {
        return collect($this->getJson('/api/pos/floor', $this->h)->assertOk()->json('tables'))
            ->firstWhere('id', $this->table->id);
    }

    // ── AC-7: the floor and the check carry the flag, additively ──────────

    public function test_an_unflagged_table_carries_no_new_keys(): void
    {
        $this->sendFlaggedRound([]);
        OrderRound::withoutGlobalScopes()->update(['review_reasons' => null]);

        $this->assertArrayNotHasKey('rounds_to_check', $this->floorTable());
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)
            ->assertOk()->assertJsonMissingPath('rounds_to_check');
    }

    public function test_a_flagged_round_shows_on_the_floor_and_the_check(): void
    {
        $this->sendFlaggedRound(['off_network', 'no_phone']);

        $this->assertSame(1, $this->floorTable()['rounds_to_check']);
        $check = $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk();
        $check->assertJsonPath('rounds_to_check.0.round', 1)
            ->assertJsonPath('rounds_to_check.0.reasons', ['off_network', 'no_phone']);
        $this->assertNotNull($check->json('rounds_to_check.0.placed_at'));
        // The rest of the check is the shape it always was.
        $check->assertJsonStructure(['table_id', 'version', 'visit_id', 'lines', 'total_minor', 'rounds_sent']);
    }

    public function test_the_floor_etag_moves_when_a_round_is_flagged_and_again_when_cleared(): void
    {
        $this->sendFlaggedRound([]);
        OrderRound::withoutGlobalScopes()->update(['review_reasons' => null]);
        $before = $this->getJson('/api/pos/floor', $this->h)->json('floor_version');

        OrderRound::withoutGlobalScopes()->update(['review_reasons' => json_encode(['no_phone'])]);
        $flagged = $this->getJson('/api/pos/floor', $this->h)->json('floor_version');
        $this->clear(1)->assertOk();
        $cleared = $this->getJson('/api/pos/floor', $this->h)->json('floor_version');

        $this->assertNotSame($before, $flagged);
        $this->assertNotSame($flagged, $cleared);
        $this->assertSame($before, $cleared);
    }

    // ── AC-8: clearing, idempotently, without touching the bill ──────────

    public function test_clearing_records_who_and_when_and_leaves_the_bill_version_alone(): void
    {
        $round = $this->sendFlaggedRound();
        $version = (int) TableVisit::withoutGlobalScopes()->firstOrFail()->check_version;

        $this->clear(1)->assertOk()
            ->assertJsonMissingPath('rounds_to_check')
            ->assertJsonPath('version', $version);

        $round->refresh();
        $this->assertNotNull($round->checked_at);
        $this->assertSame($this->owner->id, (int) $round->checked_by_user_id);
        $this->assertNotNull($round->checked_by_terminal_id);
        $this->assertSame(['new_customer'], $round->review_reasons, 'the reasons stay for the record');
        $this->assertArrayNotHasKey('rounds_to_check', $this->floorTable());
    }

    public function test_clearing_twice_is_a_harmless_repeat(): void
    {
        $round = $this->sendFlaggedRound();
        $this->clear(1)->assertOk();
        $first = $round->fresh()->checked_at;

        $this->travel(5)->minutes();
        $this->clear(1)->assertOk()->assertJsonMissingPath('rounds_to_check');

        $this->assertEquals($first, $round->fresh()->checked_at);
    }

    // ── AC-9: who may clear, and which round ─────────────────────────────

    /** XORD-201: on the clock, as every other change to a table. */
    public function test_with_no_open_shift_the_round_is_not_cleared(): void
    {
        $round = $this->sendFlaggedRound();
        $shift = DB::table('pos_shifts')->value('client_transaction_id');
        $this->postJson("/api/pos/shifts/{$shift}/close", [
            'client_transaction_id' => (string) Str::uuid(),
            'closed_at' => now()->toIso8601String(),
            'counted_cash_minor' => 0,
        ], $this->h)->assertOk();

        $this->clear(1)->assertStatus(403)->assertJsonPath('code', 'SHIFT_REQUIRED');

        $this->assertNull($round->fresh()->checked_at);
        $this->assertSame(1, $this->floorTable()['rounds_to_check']);
    }

    public function test_an_unknown_round_is_not_found(): void
    {
        $this->sendFlaggedRound();

        $this->clear(9)->assertStatus(404)->assertJsonPath('code', 'NOT_FOUND');
    }

    public function test_a_table_with_no_open_bill_is_not_found(): void
    {
        $this->clear(1)->assertStatus(404)->assertJsonPath('code', 'NOT_FOUND');
    }

    public function test_an_unknown_cashier_is_refused_and_nothing_changes(): void
    {
        $round = $this->sendFlaggedRound();

        $this->clear(1, 999999)->assertStatus(422);

        $this->assertNull($round->fresh()->checked_at);
    }

    public function test_a_staff_member_without_pos_operate_is_refused(): void
    {
        $round = $this->sendFlaggedRound();
        $role = new Role(['name' => 'Viewer']);
        $role->restaurant_id = $this->restaurant->id;
        $role->forceFill(['capabilities' => []])->save();
        $viewer = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $this->clear(1, $viewer->id)->assertStatus(403)->assertJsonPath('code', 'POS_CAPABILITY_MISSING');

        $this->assertNull($round->fresh()->checked_at);
    }

    public function test_any_staff_member_holding_pos_operate_may_clear(): void
    {
        $round = $this->sendFlaggedRound();
        $role = new Role(['name' => 'Cashier']);
        $role->restaurant_id = $this->restaurant->id;
        $role->forceFill(['capabilities' => ['pos.operate']])->save();
        $cashier = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $this->clear(1, $cashier->id)->assertOk();

        $this->assertSame($cashier->id, (int) $round->fresh()->checked_by_user_id);
    }

    public function test_a_table_of_another_branch_is_not_found(): void
    {
        $this->sendFlaggedRound();
        $other = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM']);
        $other->restaurant_id = $this->restaurant->id;
        $other->save();
        $area = new DiningArea(['branch_id' => $other->id, 'name_en' => 'Roof', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $elsewhere = $this->makeTable($area, $this->restaurant, $other);

        $this->clear(1, tableId: $elsewhere->id)->assertStatus(404);
    }

    public function test_a_table_of_another_restaurant_is_not_found_and_untouched(): void
    {
        $round = $this->sendFlaggedRound();
        $theirs = Restaurant::factory()->create();
        $theirs->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);
        $theirBranch = new Branch(['name_en' => 'Theirs']);
        $theirBranch->restaurant_id = $theirs->id;
        $theirBranch->save();
        $area = new DiningArea(['branch_id' => $theirBranch->id, 'name_en' => 'Hall', 'is_active' => true]);
        $area->restaurant_id = $theirs->id;
        $area->save();
        $theirTable = $this->makeTable($area, $theirs, $theirBranch);

        $this->clear(1, tableId: $theirTable->id)->assertStatus(404);

        $this->assertNull($round->fresh()->checked_at);
    }
}
