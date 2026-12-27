<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderStatus;
use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Str;

/**
 * The order queue's gate stays `feature:system_ordering|pos|whatsapp_ordering`
 * (S2-1, 16 Oct 2026), but since dashboard-pos-orders (owner decision
 * 2026-12-26) a till's sales and waiter orders are listed on the POS orders
 * page, not here: not in the list, the tab counts, the export or the badge.
 * A diner's QR order stays here even once it was settled at the till.
 */
class PosOrdersOnDashboardTest extends PosTestCase
{
    private function ringUpASale(): int
    {
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id,
            'category_id' => $category->id,
            'price' => 100.00,
            'discounted_price' => null,
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();

        $token = $this->claimTerminal()['token'];

        return $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => '2026-10-16T08:00:00+02:00',
            'lines' => [['menu_item_id' => $burger->id, 'quantity' => 2, 'name_snapshot' => 'Classic Burger']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $cash->id, 'amount_minor' => 20000]],
        ], $this->deviceHeaders($token))->assertCreated()->json('data.id');
    }

    public function test_till_sales_leave_the_orders_page_for_the_pos_orders_page(): void
    {
        $orderId = $this->ringUpASale();

        $list = $this->actingAs($this->owner)->getJson('/api/dashboard/orders')->assertOk()->json();
        $this->assertSame([], $list['data']);
        $this->assertSame(0, $list['summary']['counts']['all']);
        $this->assertStringNotContainsString('ORD-'.$orderId, $this->actingAs($this->owner)->get('/api/dashboard/orders/export')->streamedContent());

        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders')
            ->assertOk()->assertJsonPath('data.0.id', $orderId)->assertJsonPath('data.0.source', 'pos');
    }

    public function test_a_new_waiter_order_is_not_counted_in_the_orders_badge_but_a_diner_order_is(): void
    {
        $order = fn (string $source, array $extra = []) => tap(new Order, fn (Order $o) => $o->forceFill(array_merge([
            'restaurant_id' => $this->restaurant->id, 'status' => OrderStatus::NEW->value, 'items' => [], 'total' => 10,
            'currency' => 'EGP', 'order_type' => 'dine_in', 'source' => $source,
        ], $extra))->save());
        $order('waiter');
        $diner = $order('system', ['channel' => 'pos']); // a QR order later settled at the till

        $this->actingAs($this->owner)->getJson('/api/dashboard/orders/new-count')
            ->assertOk()->assertJsonPath('data.new_orders', 1);
        $list = $this->actingAs($this->owner)->getJson('/api/dashboard/orders')->assertOk()->json();
        $this->assertSame([$diner->id], array_column($list['data'], 'id'));
        $this->assertSame(1, $list['summary']['metrics']['new_orders']);
        $this->assertSame(1, $list['summary']['counts']['NEW']);
    }

    public function test_a_restaurant_with_neither_feature_is_refused_the_order_queue(): void
    {
        $bare = Restaurant::factory()->create();
        $owner = User::factory()->restaurantAdmin($bare->id)->create();

        $this->actingAs($owner)->getJson('/api/dashboard/orders')->assertForbidden();
        $this->actingAs($owner)->getJson('/api/dashboard/orders/new-count')->assertForbidden();
    }

    public function test_the_single_feature_form_of_the_gate_still_admits_online_ordering_alone(): void
    {
        $online = Restaurant::factory()->create();
        $online->features()->create(['feature_key' => 'system_ordering', 'is_enabled' => true]);
        $owner = User::factory()->restaurantAdmin($online->id)->create();

        $this->actingAs($owner)->getJson('/api/dashboard/orders')->assertOk();
    }
}
