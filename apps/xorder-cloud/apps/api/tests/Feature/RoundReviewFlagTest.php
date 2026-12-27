<?php

namespace Tests\Feature;

use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Models\Branch;
use App\Models\Customer;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuSession;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Services\RoundReviewSignals;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\Concerns\BuildsDinerOrders;
use Tests\TestCase;

/**
 * dine-in-order-review-flag, stage 2: a diner's QR round that may not come from
 * the table is flagged with reason codes — and nothing else about the round
 * changes (BR-1). AC-1…AC-6, AC-10 of docs/features/dine-in-order-review-flag.
 */
class RoundReviewFlagTest extends TestCase
{
    use BuildsDinerOrders;
    use RefreshDatabase;

    private Restaurant $restaurant;

    private Branch $branch;

    private DiningTable $table;

    private const SHOP_IP = '203.0.113.10';

    private const MOBILE_IP = '198.51.100.42';

    /** A 100 m fence around a point in Cairo; INSIDE is ~10 m away, OUTSIDE ~5 km. */
    private const FENCE = ['type' => 'radius', 'center' => ['lat' => 30.0444, 'lng' => 31.2357], 'radius' => 100];

    private const INSIDE = ['latitude' => 30.04445, 'longitude' => 31.23575, 'accuracy' => 10];

    private const OUTSIDE = ['latitude' => 30.0900, 'longitude' => 31.2357, 'accuracy' => 10];

    protected function setUp(): void
    {
        parent::setUp();
        config(['platform.presence.geofence_enforcement' => false]);

        $this->restaurant = Restaurant::factory()->withOrdering()->create([
            'status' => RestaurantStatus::ACTIVE, 'slug' => 'cafe',
        ]);
        $this->branch = new Branch(['name_en' => 'Main']);
        $this->branch->restaurant_id = $this->restaurant->id;
        $this->branch->save();
        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor']);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '12',
            'public_token' => DiningTable::generateToken(), 'is_active' => true,
            'qr_generated_at' => now(),
        ]);
        $this->table->restaurant_id = $this->restaurant->id;
        $this->table->branch_id = $this->branch->id;
        $this->table->save();
    }

    private function scan(array $location = [], string $ip = self::SHOP_IP): string
    {
        return $this->withServerVariables(['REMOTE_ADDR' => $ip])
            ->postJson("/api/public/tables/{$this->table->public_token}/sessions", $location)
            ->assertCreated()
            ->json('data.session_token');
    }

    private function order(?string $session, ?string $phone, string $ip = self::SHOP_IP, float $amount = 50)
    {
        return $this->withServerVariables(['REMOTE_ADDR' => $ip])
            ->postJson('/api/public/restaurants/cafe/orders', array_filter([
                'items' => $this->dinerItems([['name' => 'Latte', 'qty' => 1, 'line_total' => $amount]]),
                'total' => $amount,
                'session_token' => $session,
                'customer_phone' => $phone,
                'customer_name' => 'Guest',
            ], fn ($v) => $v !== null));
    }

    private function lastRound(): OrderRound
    {
        return OrderRound::withoutGlobalScopes()->latest('id')->firstOrFail();
    }

    private function knownCustomer(string $phone): void
    {
        $c = new Customer(['phone' => $phone, 'name' => 'Regular']);
        $c->restaurant_id = $this->restaurant->id;
        $c->save();
    }

    private function fence(): void
    {
        $this->branch->forceFill(['geofence' => self::FENCE, 'geofence_enabled' => true])->save();
    }

    // ── AC-1 / AC-2 / AC-3: the phone ─────────────────────────────────────

    public function test_a_first_time_phone_flags_the_round_new_customer(): void
    {
        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertSame(['new_customer'], $this->lastRound()->review_reasons);
    }

    public function test_a_returning_phone_with_no_other_signal_is_not_flagged(): void
    {
        $this->knownCustomer('01012345678');

        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_a_returning_phone_typed_in_arabic_digits_is_still_recognised(): void
    {
        $this->knownCustomer('01012345678');

        $this->order($this->scan(), '٠١٠١٢٣٤٥٦٧٨')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_no_phone_flags_the_round_no_phone(): void
    {
        $this->order($this->scan(), null)->assertCreated();

        $this->assertSame(['no_phone'], $this->lastRound()->review_reasons);
    }

    public function test_a_failed_directory_upsert_flags_no_phone_and_still_takes_the_order(): void
    {
        Customer::saving(fn () => throw new \RuntimeException('directory down'));

        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertSame(['no_phone'], $this->lastRound()->review_reasons);
    }

    public function test_a_failure_working_out_the_flag_never_refuses_the_order(): void
    {
        $this->app->instance(RoundReviewSignals::class, new class extends RoundReviewSignals
        {
            public function __construct() {}

            public function reasons(MenuSession $session, ?bool $phoneKnown, ?string $clientIp): ?array
            {
                throw new \RuntimeException('signals down');
            }
        });

        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    // ── AC-4: the branch Wi-Fi ────────────────────────────────────────────

    public function test_an_order_from_outside_the_known_wifi_is_flagged_off_network(): void
    {
        $this->knownCustomer('01012345678');
        $this->branch->forceFill(['egress_ips_manual' => [self::SHOP_IP]])->save();

        $this->order($this->scan(ip: self::MOBILE_IP), '01012345678', self::MOBILE_IP)->assertCreated();

        $this->assertSame(['off_network'], $this->lastRound()->review_reasons);
    }

    public function test_an_order_from_the_known_wifi_is_not_flagged(): void
    {
        $this->knownCustomer('01012345678');
        $this->branch->forceFill(['egress_ips_manual' => [self::SHOP_IP]])->save();

        $this->order($this->scan(), '01012345678', self::SHOP_IP)->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_a_branch_that_knows_no_wifi_addresses_never_flags_off_network(): void
    {
        $this->knownCustomer('01012345678');

        $this->order($this->scan(ip: self::MOBILE_IP), '01012345678', self::MOBILE_IP)->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    // ── AC-5: the geofence as a signal ────────────────────────────────────

    public function test_the_table_context_asks_for_location_only_as_a_signal_for_a_fenced_branch(): void
    {
        $this->getJson("/api/public/tables/{$this->table->public_token}")
            ->assertOk()->assertJsonPath('data.location_requested', false);

        $this->fence();

        $this->getJson("/api/public/tables/{$this->table->public_token}")
            ->assertOk()
            ->assertJsonPath('data.location_requested', true)
            ->assertJsonPath('data.geofence_required', false);
    }

    public function test_a_fenced_branch_flags_a_scan_without_location_off_site_and_still_takes_it(): void
    {
        $this->knownCustomer('01012345678');
        $this->fence();

        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertSame(['off_site'], $this->lastRound()->review_reasons);
    }

    public function test_a_fenced_branch_flags_a_location_outside_the_fence_off_site(): void
    {
        $this->knownCustomer('01012345678');
        $this->fence();

        $this->order($this->scan(self::OUTSIDE), '01012345678')->assertCreated();

        $this->assertSame(['off_site'], $this->lastRound()->review_reasons);
    }

    public function test_a_location_inside_the_fence_is_not_flagged(): void
    {
        $this->knownCustomer('01012345678');
        $this->fence();

        $this->order($this->scan(self::INSIDE), '01012345678')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_while_the_fence_is_enforced_off_site_never_fires(): void
    {
        config(['platform.presence.geofence_enforcement' => true]);
        $this->knownCustomer('01012345678');
        $this->fence();

        $this->getJson("/api/public/tables/{$this->table->public_token}")
            ->assertJsonPath('data.location_requested', false)
            ->assertJsonPath('data.geofence_required', true);
        $this->order($this->scan(self::INSIDE), '01012345678')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_several_signals_are_all_recorded_strongest_first(): void
    {
        $this->fence();
        $this->branch->forceFill(['egress_ips_manual' => [self::SHOP_IP]])->save();

        $this->order($this->scan(ip: self::MOBILE_IP), null, self::MOBILE_IP)->assertCreated();

        $this->assertSame(['off_site', 'off_network', 'no_phone'], $this->lastRound()->review_reasons);
    }

    // ── AC-6: what is never checked ───────────────────────────────────────

    public function test_an_order_with_no_table_session_is_never_flagged(): void
    {
        $this->order(null, null)->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    public function test_a_whatsapp_mode_table_order_is_never_flagged(): void
    {
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::WHATSAPP])->save();
        $this->restaurant->features()->updateOrCreate(['feature_key' => 'whatsapp_ordering'], ['is_enabled' => true]);

        $this->order($this->scan(), '01012345678')->assertCreated();

        $this->assertNull($this->lastRound()->review_reasons);
    }

    // ── AC-10 / BR-1: a flag changes nothing else ─────────────────────────

    public function test_a_flagged_round_is_priced_versioned_and_kept_exactly_like_a_trusted_one(): void
    {
        $this->knownCustomer('01011111111');
        $session = $this->scan();

        $this->order($session, '01011111111')->assertCreated();
        $trusted = $this->lastRound();
        $visit = TableVisit::withoutGlobalScopes()->firstOrFail();
        $versionAfterTrusted = (int) $visit->fresh()->check_version;

        $this->order($session, '01099999999')->assertCreated();
        $flagged = $this->lastRound();

        $this->assertNull($trusted->review_reasons);
        $this->assertSame(['new_customer'], $flagged->review_reasons);
        $this->assertSame($trusted->order_id, $flagged->order_id, 'the flagged round joins the same table bill');
        $this->assertSame((string) $trusted->total, (string) $flagged->total);
        $this->assertSame($versionAfterTrusted + 1, (int) $visit->fresh()->check_version, 'bumped exactly as any round');
        $this->assertNull($flagged->checked_at);
    }
}
