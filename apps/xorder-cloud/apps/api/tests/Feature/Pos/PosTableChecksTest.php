<?php

namespace Tests\Feature\Pos;

use App\Enums\TableVisitStatus;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Str;

/** POS-BE-034 — the till works the same table checks the waiter works. */
class PosTableChecksTest extends PosTestCase
{
    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $this->table = $this->makeTable($this->restaurant, $this->branch);
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
    }

    private function makeTable(Restaurant $r, $branch, string $label = '1'): DiningTable
    {
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $r->id;
        $area->save();
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label, 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $r->id;
        $t->branch_id = $branch->id;
        $t->save();

        return $t;
    }

    private function openShift(): void
    {
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id, 'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function ops(array $ops, int $base = 0, ?int $table = null)
    {
        return $this->postJson('/api/pos/tables/'.($table ?? $this->table->id).'/ops', [
            'base_version' => $base, 'acting_user_id' => $this->owner->id,
            'ops' => array_map(fn ($o) => ['client_op_id' => (string) Str::uuid()] + $o, $ops),
        ], $this->h);
    }

    private function sendCoffee(int $qty = 2): array
    {
        $this->openShift();

        return $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => $qty], ['op' => 'send']])
            ->assertOk()->json();
    }

    public function test_floor_lists_the_branch_tables_and_answers_304_when_unchanged(): void
    {
        $res = $this->getJson('/api/pos/floor', $this->h)->assertOk()->assertJsonPath('tables.0.state', 'free');
        $etag = $res->headers->get('ETag');
        $this->assertNotEmpty($etag);

        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])->assertStatus(304);

        $this->sendCoffee();
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])
            ->assertOk()->assertJsonPath('tables.0.state', 'open');
    }

    public function test_a_weak_etag_from_a_compressing_proxy_still_matches(): void
    {
        $etag = $this->getJson('/api/pos/floor', $this->h)->headers->get('ETag');

        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => 'W/'.$etag])->assertStatus(304);
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => '"other", W/'.$etag])->assertStatus(304);
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => '"other"'])->assertOk();
    }

    public function test_ops_require_an_open_shift(): void
    {
        $this->ops([['op' => 'guests', 'guests' => 2]])->assertForbidden()->assertJsonPath('code', 'SHIFT_REQUIRED');
    }

    public function test_ops_are_priced_by_the_server_and_replay_is_a_duplicate(): void
    {
        $this->openShift();
        $id = (string) Str::uuid();
        $body = ['base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => $id, 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2]]];

        $first = $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)->assertOk();
        $first->assertJsonPath('results.0.result', 'applied')->assertJsonPath('lines.0.qty', 2);

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)
            ->assertOk()->assertJsonPath('results.0.result', 'duplicate')->assertJsonPath('lines.0.qty', 2);
    }

    public function test_stale_version_is_a_409_with_the_current_check(): void
    {
        $this->sendCoffee();
        $this->ops([['op' => 'guests', 'guests' => 3]], base: 0)
            ->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED')->assertJsonStructure(['check' => ['version']]);
    }

    public function test_settle_pays_in_full_closes_the_visit_and_is_idempotent(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $body = ['check_version' => $check['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $body, $this->h)->assertCreated();
        $replay = $this->postJson("/api/pos/tables/{$this->table->id}/settle", $body, $this->h)->assertOk();

        $order = Order::where('client_transaction_id', $key)->sole();
        $this->assertSame('COMPLETED', strtoupper($order->status->value));
        $this->assertNotEmpty($order->invoice_number);
        $this->assertSame(1, $order->payments()->count());
        $this->assertSame(TableVisitStatus::CLOSED->value, TableVisit::where('table_id', $this->table->id)->sole()->status->value ?? TableVisit::where('table_id', $this->table->id)->sole()->status);
        $this->assertSame($order->id, $replay->json('data.id'));

        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.state', 'free');
    }

    public function test_the_tills_later_order_report_of_a_settled_table_is_a_replay(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertCreated();
        $id = Order::where('client_transaction_id', $key)->value('id');

        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertOk()->assertJsonPath('data.id', $id);
        $this->assertSame(1, Order::count());
    }

    public function test_a_second_till_settling_a_closed_table_gets_already_settled(): void
    {
        $check = $this->sendCoffee();
        $pay = fn () => ['check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $pay(), $this->h)->assertCreated();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $pay(), $this->h)
            ->assertStatus(409)->assertJsonPath('code', 'ALREADY_SETTLED');
        $this->assertSame(1, Order::count());
    }

    public function test_settle_refuses_a_wrong_total_a_stale_version_and_unsent_lines(): void
    {
        $check = $this->sendCoffee();
        $base = ['client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => $check['version'],
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 1]]], $this->h)
            ->assertStatus(422)->assertJsonPath('reason', 'payment_total');

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => 0,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]], $this->h)
            ->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');

        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]], $check['version'])->json();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => $draft['version'],
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]], $this->h)
            ->assertStatus(422)->assertJsonPath('reason', 'unsent_lines');
    }

    public function test_another_tenants_or_branchs_table_is_404(): void
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new \App\Models\Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $foreign = $this->makeTable($other, $otherBranch);

        $sameTenantBranch = new \App\Models\Branch(['name_en' => 'Second', 'code' => 'SEC']);
        $sameTenantBranch->restaurant_id = $this->restaurant->id;
        $sameTenantBranch->save();
        $elsewhere = $this->makeTable($this->restaurant, $sameTenantBranch, '9');

        $this->openShift();
        foreach ([$foreign, $elsewhere] as $t) {
            $this->getJson("/api/pos/tables/{$t->id}/check", $this->h)->assertNotFound();
            $this->ops([['op' => 'guests', 'guests' => 2]], 0, $t->id)->assertNotFound();
        }
        $this->getJson('/api/pos/floor', $this->h)->assertJsonCount(1, 'tables');
    }

    public function test_check_lines_carry_unit_price_and_draft_option_ids(): void
    {
        $this->openShift();
        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2]])
            ->assertOk()->json();
        $this->assertSame(1000, $draft['lines'][0]['unit_price_minor']);
        $this->assertSame([], $draft['lines'][0]['modifier_ids']);

        $sent = $this->ops([['op' => 'send']], $draft['version'])->assertOk()->json();
        $this->assertSame(1000, $sent['lines'][0]['unit_price_minor']);
        $this->assertSame(2000, $sent['lines'][0]['total_minor']);
    }

    public function test_the_waiter_wire_and_the_till_see_one_check(): void
    {
        $check = $this->sendCoffee();
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)
            ->assertOk()->assertJsonPath('total_minor', $check['total_minor'])->assertJsonPath('lines.0.stage', 'sent');
    }

    public function test_the_acting_user_must_be_a_tenant_user_with_pos_operate(): void
    {
        $this->openShift();
        $stranger = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $stranger->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'guests', 'guests' => 2]],
        ], $this->h)->assertStatus(422);
    }
}
