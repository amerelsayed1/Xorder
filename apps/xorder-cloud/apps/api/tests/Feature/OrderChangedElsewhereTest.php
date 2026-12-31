<?php

namespace Tests\Feature;

use App\Models\Order;
use App\Models\Restaurant;
use App\Models\User;
use App\Services\RestaurantFeatureService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/** XORD-159: an old order screen must not undo a colleague's decision. */
class OrderChangedElsewhereTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private User $mona;

    private User $samir;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->create();
        $this->enableSystemOrdering($this->restaurant);
        $this->mona = User::factory()->restaurantAdmin($this->restaurant->id)->create(['name' => 'Mona']);
        $this->samir = User::factory()->restaurantAdmin($this->restaurant->id)->create(['name' => 'Samir']);
    }

    private function enableSystemOrdering(Restaurant $r): void
    {
        app(RestaurantFeatureService::class)->apply($r, ['qr_menu' => true, 'system_ordering' => true]);
    }

    private function order(string $status = 'NEW'): Order
    {
        $order = new Order(['items' => [['name' => 'Latte', 'qty' => 1]], 'total' => 50, 'currency' => 'EGP', 'order_type' => 'pickup']);
        $order->forceFill(['restaurant_id' => $this->restaurant->id, 'status' => $status, 'source' => $status === 'PENDING' ? 'whatsapp' : 'public'])->save();

        return $order;
    }

    /** @param array<string, mixed> $extra */
    private function set(User $by, Order $order, string $to, ?string $seen, array $extra = []): TestResponse
    {
        return $this->actingAs($by)->patchJson("/api/dashboard/orders/{$order->id}/status",
            ['status' => $to] + ($seen === null ? [] : ['expected_status' => $seen]) + $extra);
    }

    public function test_an_old_screen_cannot_complete_a_cancelled_order(): void
    {
        $order = $this->order();
        $this->set($this->mona, $order, 'CANCELLED', 'NEW', ['reason' => 'guest left'])->assertOk();

        $this->set($this->samir, $order, 'COMPLETED', 'NEW')
            ->assertStatus(409)
            ->assertJsonPath('code', 'ORDER_CHANGED')
            ->assertJsonPath('message', 'Mona already changed this order. It is now: Cancelled.')
            ->assertJsonPath('data.status', 'CANCELLED')
            ->assertJsonPath('data.cancellation_reason', 'guest left');

        $now = $order->fresh();
        $this->assertSame(['CANCELLED', 'guest left', $this->mona->id, null],
            [$now->status->value, $now->cancellation_reason, $now->cancelled_by, $now->completed_by]);
        $this->actingAs($this->mona)->getJson('/api/dashboard/orders')->assertJsonPath('summary.metrics.sales_today', '0.00');
    }

    public function test_an_old_screen_cannot_cancel_a_completed_order(): void
    {
        $order = $this->order();
        $this->set($this->mona, $order, 'COMPLETED', 'NEW')->assertOk();
        $this->set($this->samir, $order, 'CANCELLED', 'NEW', ['reason' => 'late'])->assertStatus(409);

        $now = $order->fresh();
        $this->assertSame(['COMPLETED', $this->mona->id, null], [$now->status->value, $now->completed_by, $now->cancelled_by]);
    }

    public function test_a_page_opened_before_the_update_cannot_undo_either(): void
    {
        $order = $this->order();
        $this->set($this->mona, $order, 'CANCELLED', null)->assertOk();
        $this->set($this->samir, $order, 'COMPLETED', null)->assertStatus(409);
        $this->assertSame('CANCELLED', $order->fresh()->status->value);
    }

    public function test_the_same_decision_twice_keeps_the_first_name_and_reason(): void
    {
        $order = $this->order();
        $this->set($this->mona, $order, 'CANCELLED', 'NEW', ['reason' => 'guest left'])->assertOk();
        $this->set($this->samir, $order, 'CANCELLED', 'NEW', ['reason' => ''])->assertOk()
            ->assertJsonPath('data.cancelled_by_name', 'Mona')
            ->assertJsonPath('data.cancellation_reason', 'guest left');
    }

    public function test_a_correction_made_on_an_up_to_date_screen_still_works(): void
    {
        $order = $this->order();
        $this->set($this->mona, $order, 'COMPLETED', 'NEW')->assertOk();
        $this->set($this->samir, $order, 'CANCELLED', 'COMPLETED', ['reason' => 'wrong order'])->assertOk()
            ->assertJsonPath('data.cancelled_by_name', 'Samir');
        $this->set($this->mona, $order, 'BOGUS', 'NEW')->assertStatus(422);
        $this->set($this->mona, $order, 'COMPLETED', 'BOGUS')->assertStatus(422)->assertJsonValidationErrors('expected_status');
    }

    public function test_a_late_accept_or_reject_names_the_colleague_and_changes_nothing(): void
    {
        $order = $this->order('PENDING');
        $this->actingAs($this->mona)->postJson("/api/dashboard/orders/{$order->id}/reject", ['reason' => 'closed'])->assertOk();
        $this->actingAs($this->samir)->postJson("/api/dashboard/orders/{$order->id}/accept")
            ->assertStatus(422)
            ->assertJsonPath('code', 'ORDER_CHANGED')
            ->assertJsonPath('message', 'Mona already changed this order. It is now: Cancelled.');
        $this->assertSame('CANCELLED', $order->fresh()->status->value);
    }

    public function test_another_restaurants_order_stays_hidden(): void
    {
        $order = $this->order();
        $other = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();
        $this->set($other, $order, 'CANCELLED', 'COMPLETED')->assertNotFound()->assertJsonMissing(['code' => 'ORDER_CHANGED']);
        $this->assertSame('NEW', $order->fresh()->status->value);
    }
}
