<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\User;
use App\Services\RestaurantFeatureService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Dine-in orders that may have been placed off-premises (unknown phone, no
 * phone, or an expired table token) are flagged for a staff presence-check.
 * Pickup/delivery are legitimately remote and are never flagged.
 */
class OrderReviewFlagTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private DiningTable $table;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->withOrdering()->create([
            'status' => RestaurantStatus::ACTIVE, 'slug' => 'cafe',
        ]);
        $branch = new Branch(['name_en' => 'Main']);
        $branch->restaurant_id = $this->restaurant->id;
        $branch->save();
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor']);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '12',
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $this->table->restaurant_id = $this->restaurant->id;
        $this->table->branch_id = $branch->id;
        $this->table->save();
    }

    private function makeSession(bool $expired = false): MenuSession
    {
        $s = new MenuSession([
            'branch_id' => $this->table->branch_id,
            'dining_area_id' => $this->table->dining_area_id,
            'table_id' => $this->table->id,
            'language' => 'en',
            'session_token' => Str::random(40),
            'started_at' => now(),
            'last_activity_at' => now(),
            'expires_at' => $expired ? now()->subHour() : now()->addHours(4),
        ]);
        $s->restaurant_id = $this->restaurant->id;
        $s->save();

        return $s;
    }

    private function payload(array $extra = []): array
    {
        return array_merge([
            'items' => [['name' => 'Latte', 'qty' => 1, 'line_total' => 50]],
            'total' => 50,
        ], $extra);
    }

    private function placedOrder(): Order
    {
        return Order::withoutGlobalScopes()->where('restaurant_id', $this->restaurant->id)->latest('id')->first();
    }

    public function test_dine_in_order_from_an_unknown_phone_is_flagged_new_customer(): void
    {
        $session = $this->makeSession();

        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $session->session_token,
            'customer_phone' => '+201234567801',
        ]))->assertCreated();

        $order = $this->placedOrder();
        $this->assertSame('dine_in', $order->order_type);
        $this->assertSame('new_customer', $order->review_reason);
        $this->assertTrue($order->isFlaggedForReview());
    }

    public function test_dine_in_order_from_a_returning_phone_is_not_flagged(): void
    {
        // First visit registers the phone in the directory...
        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $this->makeSession()->session_token,
            'customer_phone' => '+201234567802',
        ]))->assertCreated();

        // ...so the second order from the same phone is recognised.
        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $this->makeSession()->session_token,
            'customer_phone' => '+201234567802',
        ]))->assertCreated();

        $order = $this->placedOrder();
        $this->assertNull($order->review_reason);
        $this->assertFalse($order->isFlaggedForReview());
    }

    public function test_dine_in_order_with_no_phone_is_flagged_no_phone(): void
    {
        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $this->makeSession()->session_token,
        ]))->assertCreated();

        $this->assertSame('no_phone', $this->placedOrder()->review_reason);
    }

    public function test_expired_table_token_outranks_customer_checks(): void
    {
        $session = $this->makeSession(expired: true);

        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $session->session_token,
            'customer_phone' => '+201234567803',
        ]))->assertCreated();

        $order = $this->placedOrder();
        // Still bound to the table (never lose the context) but flagged stale.
        $this->assertSame($this->table->id, $order->table_id);
        $this->assertSame('stale_session', $order->review_reason);
    }

    public function test_delivery_order_from_an_unknown_phone_is_never_flagged(): void
    {
        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'order_type' => 'delivery',
            'customer_phone' => '+201234567804',
        ]))->assertCreated();

        $order = $this->placedOrder();
        $this->assertSame('delivery', $order->order_type);
        $this->assertNull($order->review_reason);
    }

    public function test_dashboard_can_filter_and_clear_flagged_orders(): void
    {
        $admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        app(RestaurantFeatureService::class)->apply($this->restaurant, ['qr_menu' => true, 'system_ordering' => true]);

        // One flagged (new phone) + one trusted (returning phone) order.
        $this->postJson('/api/public/restaurants/cafe/orders', $this->payload([
            'session_token' => $this->makeSession()->session_token,
            'customer_phone' => '+201234567805',
        ]))->assertCreated();
        $flagged = $this->placedOrder();

        $this->actingAs($admin)->getJson('/api/dashboard/orders?needs_review=1')
            ->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.review_reason', 'new_customer');

        $this->actingAs($admin)->getJson('/api/dashboard/orders/new-count')
            ->assertOk()
            ->assertJsonPath('data.needs_review', 1);

        // Staff verify the diner is really seated → flag clears.
        $this->actingAs($admin)->patchJson("/api/dashboard/orders/{$flagged->id}/reviewed")
            ->assertOk()
            ->assertJsonPath('data.needs_review', false);

        $this->actingAs($admin)->getJson('/api/dashboard/orders?needs_review=1')
            ->assertOk()
            ->assertJsonCount(0, 'data');
    }
}
