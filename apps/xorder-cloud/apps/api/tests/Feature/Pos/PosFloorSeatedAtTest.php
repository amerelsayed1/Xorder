<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\TableVisit;
use Illuminate\Support\Str;

/**
 * XORD-128 — `GET /api/pos/floor` carries `seated_at`, the open visit's
 * `opened_at`, so a cloud till can run table timers. Additive: absent when the
 * table has no open visit (it follows `visit_id`, not `state`), and an
 * absolute instant, so an unchanged floor still answers 304.
 */
class PosFloorSeatedAtTest extends PosTestCase
{
    private array $h;

    private DiningTable $table;

    private DiningTable $other;

    private MenuItem $coffee;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = $this->makeTable($area, '1');
        $this->other = $this->makeTable($area, '2');

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
    }

    private function makeTable(DiningArea $area, string $label): DiningTable
    {
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label, 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $this->restaurant->id;
        $t->branch_id = $this->branch->id;
        $t->save();

        return $t;
    }

    private function seatAndSend(): void
    {
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk();
    }

    private function floorTable(array $floor, int $id): array
    {
        return collect($floor['tables'])->firstWhere('id', $id);
    }

    public function test_a_seated_table_carries_when_it_was_seated_and_a_free_one_does_not(): void
    {
        $this->travelTo(now()->startOfMinute());
        $this->seatAndSend();
        $visit = TableVisit::query()->where('table_id', $this->table->id)->where('status', 'OPEN')->firstOrFail();

        $this->travel(25)->minutes();
        $floor = $this->getJson('/api/pos/floor', $this->h)->assertOk()->json();

        $seated = $this->floorTable($floor, $this->table->id);
        $this->assertSame($visit->id, $seated['visit_id']);
        $this->assertSame($visit->opened_at->toIso8601String(), $seated['seated_at']);
        $this->assertSame(25, (int) round(now()->diffInMinutes($seated['seated_at'], true)));

        $free = $this->floorTable($floor, $this->other->id);
        $this->assertSame('free', $free['state']);
        $this->assertArrayNotHasKey('seated_at', $free);
        $this->assertArrayNotHasKey('visit_id', $free);
    }

    public function test_a_visit_with_nothing_ordered_has_a_seated_at_while_the_table_reads_free(): void
    {
        // A diner's scan opens a visit before anything is ordered.
        $visit = new TableVisit([
            'branch_id' => $this->branch->id, 'dining_area_id' => $this->table->dining_area_id,
            'table_id' => $this->table->id, 'status' => 'OPEN', 'opened_at' => now(),
        ]);
        $visit->restaurant_id = $this->restaurant->id;
        $visit->save();

        $t = $this->floorTable($this->getJson('/api/pos/floor', $this->h)->assertOk()->json(), $this->table->id);
        $this->assertSame('free', $t['state']);
        $this->assertSame($visit->id, $t['visit_id']);
        $this->assertSame($visit->fresh()->opened_at->toIso8601String(), $t['seated_at']);
    }

    public function test_time_passing_alone_does_not_change_the_floor_etag(): void
    {
        $this->seatAndSend();
        $etag = $this->getJson('/api/pos/floor', $this->h)->assertOk()->headers->get('ETag');

        $this->travel(10)->minutes();
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])->assertStatus(304);
    }
}
