<?php

namespace Tests\Feature\Admin;

use App\Enums\Feature;
use App\Models\Plan;
use App\Models\Restaurant;
use App\Models\User;
use App\Services\RestaurantFeatureService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Tests\TestCase;

/**
 * XORD-121: a Super Admin save that does not change the plan must not re-derive
 * the restaurant's features (a trading restaurant lost `pos` and `purchasing`
 * on an unchanged save), and a plan change that does re-derive them is audited.
 */
class RestaurantSaveKeepsFeaturesTest extends TestCase
{
    use RefreshDatabase;

    private string $activityDir;

    protected function setUp(): void
    {
        parent::setUp();

        // The audit sink is the per-day activity file; point it somewhere
        // disposable, as LicenceRenewalUpgradeTest does.
        $this->activityDir = storage_path('framework/testing/activity-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->activityDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->activityDir);

        parent::tearDown();
    }

    /** A restaurant on "Basic" that holds pos and purchasing beyond the plan's current keys. */
    private function restaurantWithExtras(): Restaurant
    {
        Plan::create(['name' => 'Basic', 'currency' => 'EGP', 'feature_keys' => ['qr_menu', 'whatsapp_ordering']]);
        Plan::create(['name' => 'Menu Only', 'currency' => 'EGP', 'feature_keys' => ['qr_menu']]);

        $r = Restaurant::factory()->create(['slug' => 'keeps-feat', 'subscription_plan' => 'Basic']);
        app(RestaurantFeatureService::class)->apply($r, [
            'qr_menu' => true,
            'whatsapp_ordering' => true,
            'pos' => true,
            'purchasing' => true,
        ]);
        $this->assertTrue($r->fresh()->hasFeature(Feature::POS));

        return $r->fresh();
    }

    /** @return list<array<string,mixed>> */
    private function auditRows(string $action): array
    {
        $file = $this->activityDir.'/activity-'.now()->format('Y-m-d').'.log';
        if (! is_file($file)) {
            return [];
        }

        return collect(explode("\n", trim(file_get_contents($file))))
            ->map(fn ($l) => json_decode($l, true))
            ->filter(fn ($row) => ($row['action'] ?? null) === $action)
            ->values()
            ->all();
    }

    public function test_an_unchanged_restaurant_save_keeps_its_features(): void
    {
        $sa = User::factory()->superAdmin()->create();
        $r = $this->restaurantWithExtras();

        // What the form sends on an unchanged save: the same plan name back.
        $this->actingAs($sa)->putJson("/api/admin/restaurants/{$r->id}", [
            'name_en' => $r->name_en,
            'subscription_plan' => 'Basic',
            'ordering_mode' => $r->ordering_mode->value,
        ])->assertOk();

        $r->refresh()->load('features');
        $this->assertTrue($r->hasFeature(Feature::POS), 'pos survives an unchanged save');
        $this->assertTrue($r->hasFeature(Feature::PURCHASING), 'purchasing survives an unchanged save');
        $this->assertTrue($r->hasFeature(Feature::WHATSAPP_ORDERING));
        $this->assertSame([], $this->auditRows('restaurant.features_changed'), 'nothing changed, nothing audited');
    }

    public function test_an_unchanged_subscription_save_keeps_its_features(): void
    {
        $sa = User::factory()->superAdmin()->create();
        $r = $this->restaurantWithExtras();

        // Renewing the dates on the same plan.
        $this->actingAs($sa)->patchJson("/api/admin/restaurants/{$r->id}/subscription", [
            'subscription_status' => 'ACTIVE',
            'subscription_plan' => 'Basic',
            'subscription_start_date' => '2026-01-01',
            'subscription_end_date' => '2027-12-31',
        ])->assertOk();

        $r->refresh()->load('features');
        $this->assertTrue($r->hasFeature(Feature::POS));
        $this->assertTrue($r->hasFeature(Feature::PURCHASING));
    }

    public function test_a_plan_change_re_derives_features_and_is_audited(): void
    {
        $sa = User::factory()->superAdmin()->create();
        $r = $this->restaurantWithExtras();

        $this->actingAs($sa)->putJson("/api/admin/restaurants/{$r->id}", [
            'subscription_plan' => 'Menu Only',
        ])->assertOk();

        $r->refresh()->load('features');
        $this->assertTrue($r->hasFeature(Feature::QR_MENU));
        $this->assertFalse($r->hasFeature(Feature::POS));
        $this->assertFalse($r->hasFeature(Feature::WHATSAPP_ORDERING));

        $rows = $this->auditRows('restaurant.features_changed');
        $this->assertCount(1, $rows, 'one audit row for the re-derive');
        $this->assertSame($r->id, $rows[0]['tenant_id']);
        $this->assertSame($sa->id, $rows[0]['actor_id']);
        $this->assertEqualsCanonicalizing(['pos', 'purchasing', 'whatsapp_ordering'], $rows[0]['properties']['removed']);
        $this->assertSame([], $rows[0]['properties']['added']);
        $this->assertSame('Menu Only', $rows[0]['properties']['plan']);
    }

    public function test_a_subscription_plan_change_is_audited_too(): void
    {
        $sa = User::factory()->superAdmin()->create();
        $r = $this->restaurantWithExtras();

        $this->actingAs($sa)->patchJson("/api/admin/restaurants/{$r->id}/subscription", [
            'subscription_status' => 'ACTIVE',
            'subscription_plan' => 'Menu Only',
            'subscription_start_date' => '2026-01-01',
            'subscription_end_date' => '2027-12-31',
        ])->assertOk();

        $this->assertFalse($r->fresh()->hasFeature(Feature::POS));
        $this->assertCount(1, $this->auditRows('restaurant.features_changed'));
    }
}
