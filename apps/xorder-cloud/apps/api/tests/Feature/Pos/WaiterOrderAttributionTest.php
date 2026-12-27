<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\PosWaiterShift;
use App\Models\TenderType;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;

/**
 * dashboard-pos-orders: a waiter order keeps who sent its first round and in
 * which waiter shift, through later rounds and through settlement at the till
 * (which overwrites acting_user_id with the cashier).
 */
class WaiterOrderAttributionTest extends PosTestCase
{
    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    private User $waiter;

    private array $till;

    protected function setUp(): void
    {
        parent::setUp();
        RateLimiter::clear('waiter-signin');
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $this->table->restaurant_id = $this->restaurant->id;
        $this->table->branch_id = $this->branch->id;
        $this->table->save();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $this->cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $this->cash->restaurant_id = $this->restaurant->id;
        $this->cash->save();

        $pin = PosPin::make('1234');
        $this->waiter = User::factory()->restaurantAdmin($this->restaurant->id)->create([
            'name' => 'Mona', 'username' => 'mona', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash'],
        ]);

        $this->till = $this->deviceHeaders($this->claimTerminal()['token']);
    }

    /** @return array<string,string> waiter wire headers, signed in with the shift started */
    private function waiterSignIn(): array
    {
        $base = "/api/pos/waiter/{$this->restaurant->slug}/v1";
        $res = $this->postJson("$base/sign-in", ['username' => 'mona', 'pin' => '1234', 'device_name' => 'Mona · Android'])->assertOk();
        $h = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson("$base/shift/start", [], $h)->assertOk();

        return $h;
    }

    private function waiterSends(array $h, int $version): array
    {
        return $this->postJson("/api/pos/waiter/{$this->restaurant->slug}/v1/tables/{$this->table->id}/ops", [
            'ops' => [['op' => 'add', 'product_id' => $this->coffee->id, 'qty' => 1], ['op' => 'send']],
            'version' => $version,
        ], $h)->assertOk()->json();
    }

    private function openTillShift(): void
    {
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->till)->assertSuccessful();
    }

    public function test_the_first_round_records_the_waiter_and_their_open_shift(): void
    {
        $this->waiterSends($this->waiterSignIn(), 0);

        $order = Order::where('table_id', $this->table->id)->sole();
        $shift = PosWaiterShift::where('user_id', $this->waiter->id)->sole();
        $this->assertSame('waiter', $order->source);
        $this->assertSame($this->waiter->id, $order->waiter_user_id);
        $this->assertSame($shift->id, $order->pos_waiter_shift_id);
        $this->assertSame('Mona', $order->waiter->name);
    }

    public function test_settling_at_the_till_keeps_the_waiter_while_the_cashier_becomes_acting_user(): void
    {
        $check = $this->waiterSends($this->waiterSignIn(), 0);
        $shiftId = Order::where('table_id', $this->table->id)->sole()->pos_waiter_shift_id;

        $this->openTillShift();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->till)->assertCreated();

        $order = Order::where('table_id', $this->table->id)->sole();
        $this->assertSame($this->owner->id, $order->acting_user_id, 'the cashier who settled');
        $this->assertSame($this->waiter->id, $order->waiter_user_id, 'the waiter survives settlement');
        $this->assertSame($shiftId, $order->pos_waiter_shift_id);
        $this->assertNotNull($order->pos_shift_id, 'now paid in a till shift');
    }

    public function test_a_later_round_by_someone_else_does_not_change_the_waiter(): void
    {
        $check = $this->waiterSends($this->waiterSignIn(), 0);

        $this->openTillShift();
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $check['version'], 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->till)->assertOk();

        $order = Order::where('table_id', $this->table->id)->sole();
        $this->assertSame(2, $order->rounds()->count());
        $this->assertSame($this->waiter->id, $order->waiter_user_id);
    }

    public function test_a_table_rung_on_the_till_records_the_cashier_with_no_waiter_shift(): void
    {
        $this->openTillShift();
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->till)->assertOk();

        $order = Order::where('table_id', $this->table->id)->sole();
        $this->assertSame($this->owner->id, $order->waiter_user_id);
        $this->assertNull($order->pos_waiter_shift_id);
    }
}
