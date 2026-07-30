<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\Restaurant;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * Opt-in geofence: a presence-required table session starts off-site and is
 * cleared only when the device confirms it is near the branch. Off-site
 * dine-in orders are flagged for a staff check (review_reason=off_site).
 */
class TablePresenceGeofenceTest extends TestCase
{
    use RefreshDatabase;

    // Branch location (Cairo) used as the geofence centre.
    private const LAT = 30.0444;

    private const LNG = 31.2357;

    private function makeRestaurant(bool $requirePresence): Restaurant
    {
        $restaurant = Restaurant::factory()->withOrdering()->create([
            'status' => RestaurantStatus::ACTIVE,
            'slug' => 'cafe',
            'require_table_presence' => $requirePresence,
        ]);
        $branch = new Branch(['name_en' => 'Main', 'latitude' => self::LAT, 'longitude' => self::LNG]);
        $branch->restaurant_id = $restaurant->id;
        $branch->save();
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor']);
        $area->restaurant_id = $restaurant->id;
        $area->save();
        $table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '5',
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $table->restaurant_id = $restaurant->id;
        $table->branch_id = $branch->id;
        $table->save();
        $this->token = $table->public_token;

        return $restaurant;
    }

    private string $token;

    private function openTableSession(): string
    {
        return $this->postJson("/api/public/tables/{$this->token}/sessions")
            ->assertCreated()
            ->json('data.session_token');
    }

    private function placeDineInOrder(string $sessionToken, string $phone): Order
    {
        $this->postJson('/api/public/restaurants/cafe/orders', [
            'items' => [['name' => 'Latte', 'qty' => 1, 'line_total' => 50]],
            'total' => 50,
            'session_token' => $sessionToken,
            'customer_phone' => $phone,
        ])->assertCreated();

        return Order::withoutGlobalScopes()->latest('id')->first();
    }

    public function test_geofence_off_leaves_session_unevaluated(): void
    {
        $this->makeRestaurant(requirePresence: false);

        $res = $this->postJson("/api/public/tables/{$this->token}/sessions")->assertCreated();
        $res->assertJsonPath('data.require_presence', false);

        $session = MenuSession::withoutGlobalScopes()->latest('id')->first();
        $this->assertNull($session->off_site);
    }

    public function test_presence_required_session_starts_off_site(): void
    {
        $this->makeRestaurant(requirePresence: true);

        $this->postJson("/api/public/tables/{$this->token}/sessions")
            ->assertCreated()
            ->assertJsonPath('data.require_presence', true);

        $session = MenuSession::withoutGlobalScopes()->latest('id')->first();
        $this->assertTrue($session->off_site);
    }

    public function test_device_near_the_branch_clears_the_flag(): void
    {
        $this->makeRestaurant(requirePresence: true);
        $token = $this->openTableSession();

        $this->patchJson("/api/public/sessions/{$token}/presence", ['lat' => self::LAT, 'lng' => self::LNG])
            ->assertOk()
            ->assertJsonPath('data.off_site', false);

        // On-site now, so the order is not flagged off_site (a first-time phone
        // is still 'new_customer' — geofence just isn't the reason).
        $order = $this->placeDineInOrder($token, '+201234567810');
        $this->assertNotSame('off_site', $order->review_reason);
    }

    public function test_far_device_keeps_the_flag_and_flags_the_order(): void
    {
        $this->makeRestaurant(requirePresence: true);
        $token = $this->openTableSession();

        // ~55 km north of the branch — well outside the 300 m radius.
        $this->patchJson("/api/public/sessions/{$token}/presence", ['lat' => 30.54, 'lng' => self::LNG])
            ->assertOk()
            ->assertJsonPath('data.off_site', true);

        // Off-site outranks the customer checks even for a returning phone.
        $this->placeDineInOrder($token, '+201234567811');
        $order = $this->placeDineInOrder($token, '+201234567811');
        $this->assertSame('off_site', $order->review_reason);
    }

    public function test_presence_requires_coordinates(): void
    {
        $this->makeRestaurant(requirePresence: true);
        $token = $this->openTableSession();

        $this->patchJson("/api/public/sessions/{$token}/presence", [])
            ->assertStatus(422)
            ->assertJsonValidationErrors(['lat', 'lng']);
    }
}
