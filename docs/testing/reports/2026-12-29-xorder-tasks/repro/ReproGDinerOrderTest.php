<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\User;
use App\Services\RestaurantFeatureService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;
use Tests\TestCase;

/**
 * Agent G, 2026-12-29. Every test asserts TODAY'S behaviour, so it passes while
 * the finding exists. When a finding is fixed its test must be turned round.
 */
class ReproGDinerOrderTest extends TestCase
{
    use BuildsDinerOrders;
    use RefreshDatabase;

    private Restaurant $r;

    protected function setUp(): void
    {
        parent::setUp();
        $this->r = Restaurant::factory()->withOrdering()->create(['status' => RestaurantStatus::ACTIVE, 'slug' => 'cafe']);
    }

    private function body(array $extra = []): array
    {
        return $extra + [
            'items' => $this->dinerItems([['name' => 'Latte', 'qty' => 1, 'line_total' => 50]], $this->r),
            'total' => 50,
            'customer_name' => 'Amer',
            'customer_phone' => '+201234567890',
            'order_type' => 'pickup',
        ];
    }

    private function send(array $body)
    {
        return $this->postJson('/api/public/restaurants/cafe/orders', $body);
    }

    private function tableSession(): MenuSession
    {
        $branch = new Branch(['name_en' => 'Main']);
        $branch->restaurant_id = $this->r->id;
        $branch->save();
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor']);
        $area->restaurant_id = $this->r->id;
        $area->save();
        $table = new DiningTable(['dining_area_id' => $area->id, 'label' => '12',
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now()]);
        $table->restaurant_id = $this->r->id;
        $table->branch_id = $branch->id;
        $table->save();
        $s = new MenuSession(['branch_id' => $branch->id, 'dining_area_id' => $area->id, 'table_id' => $table->id,
            'language' => 'en', 'session_token' => Str::random(40), 'started_at' => now(),
            'last_activity_at' => now(), 'expires_at' => now()->addHours(4)]);
        $s->restaurant_id = $this->r->id;
        $s->save();

        return $s;
    }

    public function test_g01_the_same_pickup_order_sent_twice_is_two_orders(): void
    {
        $body = $this->body(['client_transaction_id' => (string) Str::uuid()]);
        $a = $this->send($body)->assertCreated()->json('data.id');
        $b = $this->send($body)->assertCreated()->json('data.id');

        $this->assertNotSame($a, $b);
        $this->assertSame(2, Order::withoutGlobalScopes()->count());
    }

    public function test_g01_the_same_table_round_sent_twice_doubles_the_bill(): void
    {
        $body = $this->body(['session_token' => $this->tableSession()->session_token]);
        $a = $this->send($body)->assertCreated()->json('data.id');
        $b = $this->send($body)->assertCreated()->json('data.id');

        $this->assertSame($a, $b);
        $order = Order::withoutGlobalScopes()->sole();
        $this->assertSame(2, $order->rounds()->count());
        $this->assertSame('100.00', number_format((float) $order->total, 2, '.', ''));
    }

    public function test_g03_a_price_raised_since_the_menu_loaded_is_charged_without_a_word(): void
    {
        $body = $this->body();
        MenuItem::withoutGlobalScopes()->whereKey($body['items'][0]['menu_item_id'])->update(['price' => 80]);

        $res = $this->send($body)->assertCreated();

        $this->assertSame('80.00', number_format((float) Order::withoutGlobalScopes()->sole()->total, 2, '.', ''));
        $this->assertArrayNotHasKey('total', $res->json('data'), 'nothing tells the diner the total moved from 50');
    }

    public function test_g04_the_server_takes_an_undeliverable_or_unoffered_order(): void
    {
        $this->r->features()->updateOrCreate(['feature_key' => 'delivery'], ['is_enabled' => false]);
        $this->r->features()->updateOrCreate(['feature_key' => 'pickup'], ['is_enabled' => true]);
        $this->assertSame(['pickup'], $this->getJson('/api/public/restaurants/cafe/menu')->json('data.restaurant.order_types'));

        // Delivery is off, and there is no name, phone or address.
        $this->send(['items' => $this->body()['items'], 'order_type' => 'delivery'])->assertCreated();
        $o = Order::withoutGlobalScopes()->latest('id')->first();
        $this->assertSame('delivery', $o->order_type);
        $this->assertNull($o->customer_phone);
        $this->assertNull($o->customer_address_id);

        // Dine-in with no table.
        $this->send(['items' => $this->body()['items'], 'order_type' => 'dine_in'])->assertCreated();
        $o = Order::withoutGlobalScopes()->latest('id')->first();
        $this->assertSame('dine_in', $o->order_type);
        $this->assertNull($o->table_id);
    }

    private function owner(): User
    {
        app(RestaurantFeatureService::class)->apply($this->r, ['qr_menu' => true, 'system_ordering' => true]);

        return User::factory()->restaurantAdmin($this->r->id)->create();
    }

    public function test_g05_a_stale_screen_completes_an_order_a_colleague_cancelled(): void
    {
        $id = $this->send($this->body())->json('data.id');
        $a = $this->owner();
        $b = User::factory()->restaurantAdmin($this->r->id)->create();

        $this->actingAs($a)->patchJson("/api/dashboard/orders/$id/status", ['status' => 'CANCELLED', 'reason' => 'guest left'])->assertOk();
        // B's screen still shows NEW with a Complete button.
        $this->actingAs($b)->patchJson("/api/dashboard/orders/$id/status", ['status' => 'COMPLETED'])->assertOk();

        $o = Order::withoutGlobalScopes()->find($id);
        $this->assertSame('COMPLETED', $o->status->value);
        $this->assertNull($o->cancellation_reason);
        $this->assertNull($o->cancelled_by);
        $this->assertSame('50.00', $this->actingAs($a)->getJson('/api/dashboard/orders')->json('summary.metrics.sales_today'));
    }

    public function test_g05_and_a_stale_screen_cancels_an_order_a_colleague_completed(): void
    {
        $id = $this->send($this->body())->json('data.id');
        $a = $this->owner();
        $this->actingAs($a)->patchJson("/api/dashboard/orders/$id/status", ['status' => 'COMPLETED'])->assertOk();
        $this->actingAs($a)->patchJson("/api/dashboard/orders/$id/status", ['status' => 'CANCELLED'])->assertOk();

        $this->assertSame('CANCELLED', Order::withoutGlobalScopes()->find($id)->status->value);
        $this->assertSame('0.00', $this->actingAs($a)->getJson('/api/dashboard/orders')->json('summary.metrics.sales_today'));
    }

    public function test_g09_home_and_orders_page_give_two_answers_for_sales_today(): void
    {
        $done = $this->send($this->body())->json('data.id');
        $this->send($this->body());
        $a = $this->owner();
        $this->actingAs($a)->patchJson("/api/dashboard/orders/$done/status", ['status' => 'COMPLETED'])->assertOk();

        $this->assertSame('50.00', $this->actingAs($a)->getJson('/api/dashboard/orders')->json('summary.metrics.sales_today'));
        $this->assertEquals(100, $this->actingAs($a)->getJson('/api/dashboard/stats')->json('data.sales_today'));
    }
}
