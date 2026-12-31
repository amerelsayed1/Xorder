<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Enums\SubscriptionStatus;
use App\Enums\TenantCapability as Cap;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\DynamicQr;
use App\Models\DynamicQrScanDay;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Services\DynamicQrService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

/**
 * QR code builder, part C: dynamic QR codes (docs/features/dynamic-qr
 * AC-1 to AC-14, BR-1 to BR-10).
 */
class DynamicQrTest extends TestCase
{
    use RefreshDatabase;

    private const BROWSER = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148 Safari/604.1';

    private Restaurant $restaurant;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        // The path form, whatever MENU_DOMAIN the environment sets (CI copies .env.example).
        config(['platform.menu_domain' => null]);
        $this->restaurant = $this->tenant('bistro');
        $this->admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
    }

    private function tenant(string $slug): Restaurant
    {
        $r = Restaurant::factory()->create(['status' => RestaurantStatus::ACTIVE, 'slug' => $slug]);
        foreach (['qr_menu', 'table_management'] as $key) {
            $r->features()->create(['feature_key' => $key, 'is_enabled' => true]);
        }

        return $r;
    }

    private function table(Restaurant $for, string $label = 'T1', bool $active = true): DiningTable
    {
        $branch = new Branch(['name_en' => 'Main']);
        $branch->restaurant_id = $for->id;
        $branch->save();
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $for->id;
        $area->save();
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label, 'is_active' => $active,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $for->id;
        $t->branch_id = $branch->id;
        $t->save();

        return $t;
    }

    private function create(array $body, ?User $as = null)
    {
        return $this->actingAs($as ?? $this->admin)->postJson('/api/dashboard/dynamic-qrs', $body);
    }

    private function menuCode(): DynamicQr
    {
        $id = $this->create(['label' => 'Window flyer', 'target_type' => 'menu'])->assertCreated()->json('data.id');

        return DynamicQr::withoutGlobalScopes()->findOrFail($id);
    }

    private function scan(string $code, string $ua = self::BROWSER)
    {
        return $this->withHeaders(['User-Agent' => $ua])->get("/q/{$code}");
    }

    private function scans(DynamicQr $qr): int
    {
        return (int) DynamicQrScanDay::query()->where('dynamic_qr_id', $qr->id)->sum('scans');
    }

    private function staff(array $caps): User
    {
        $role = new Role(['name' => 'Scoped '.uniqid()]);
        $role->forceFill(['restaurant_id' => $this->restaurant->id, 'capabilities' => Cap::expand($caps)])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    // ------------------------------------------------------------ AC-1, BR-1, BR-2

    public function test_creating_a_menu_code_issues_a_unique_short_code_and_its_image(): void
    {
        $res = $this->create(['label' => 'Window flyer', 'target_type' => 'menu'])->assertCreated();
        $code = $res->json('data.code');

        $this->assertMatchesRegularExpression('/^[2-9A-HJ-NP-Z]{8}$/', $code);
        $this->assertSame(url("/q/{$code}"), $res->json('data.url'));
        $this->assertStringNotContainsString('bistro', $res->json('data.url'));
        $this->assertStringContainsString('<svg', $res->json('data.svg'));
        $this->assertSame($this->restaurant->publicUrl(), $res->json('data.destination'));

        $second = $this->create(['label' => 'Other', 'target_type' => 'menu'])->json('data.code');
        $this->assertNotSame($code, $second);

        $this->actingAs($this->admin)->get('/api/dashboard/dynamic-qrs/'.$res->json('data.id').'/download')
            ->assertOk()->assertHeader('Content-Type', 'image/png');
    }

    public function test_a_deleted_code_is_never_issued_again(): void
    {
        $qr = $this->menuCode();
        $qr->delete();

        // The generator offers the deleted code first; it must be skipped.
        $offers = [$qr->code, 'BBBBBBBB'];
        $this->assertSame('BBBBBBBB', DynamicQr::generateCode(function () use (&$offers) {
            return array_shift($offers);
        }));
    }

    // ------------------------------------------------------------ AC-2, BR-3, BR-5

    public function test_scanning_an_active_menu_code_redirects_to_the_current_menu_without_caching(): void
    {
        $qr = $this->menuCode();

        $res = $this->scan($qr->code)->assertStatus(302);
        $res->assertRedirect($this->restaurant->publicUrl());
        $this->assertStringContainsString('no-store', $res->headers->get('Cache-Control'));
        $this->assertSame(1, $this->scans($qr));
    }

    public function test_a_menu_code_follows_a_slug_change(): void
    {
        $qr = $this->menuCode();
        $this->restaurant->forceFill(['slug' => 'bistro-new'])->save();

        $this->scan($qr->code)->assertRedirect($this->restaurant->fresh()->publicUrl());
    }

    // ------------------------------------------------------------ AC-3, BR-4

    public function test_a_table_code_survives_the_table_token_being_regenerated(): void
    {
        $table = $this->table($this->restaurant);
        $code = $this->create(['label' => 'T1 sticker', 'target_type' => 'table', 'dining_table_id' => $table->id])
            ->assertCreated()->json('data.code');

        $this->scan($code)->assertRedirect($table->publicUrl());

        $this->actingAs($this->admin)->postJson("/api/dashboard/tables/{$table->id}/qr/regenerate")->assertOk();
        $fresh = $table->fresh();

        $this->scan($code)->assertRedirect($fresh->publicUrl());
        $this->assertNotSame($table->public_token, $fresh->public_token);
    }

    // ------------------------------------------------------------ AC-4

    public function test_retargeting_takes_effect_on_the_next_scan(): void
    {
        $qr = $this->menuCode();
        $table = $this->table($this->restaurant);
        $this->scan($qr->code)->assertRedirect($this->restaurant->publicUrl());

        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", [
            'target_type' => 'table', 'dining_table_id' => $table->id,
        ])->assertOk()->assertJsonPath('data.table_label', 'T1');

        $this->scan($qr->code)->assertRedirect($table->publicUrl());

        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", ['target_type' => 'menu'])
            ->assertOk()->assertJsonPath('data.dining_table_id', null);
        $this->scan($qr->code)->assertRedirect($this->restaurant->publicUrl());
    }

    // ------------------------------------------------------------ AC-5, AC-6, BR-6

    public function test_unknown_disabled_deleted_and_inactive_table_codes_all_answer_the_same_and_count_nothing(): void
    {
        $unknown = $this->scan('ZZZZ9999')->assertNotFound();
        $page = $unknown->getContent();
        $this->assertStringContainsString('This code is not available', $page);
        $this->assertStringNotContainsString('bistro', $page);

        $disabled = $this->menuCode();
        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$disabled->id}", ['is_active' => false])->assertOk();
        $this->assertSame($page, $this->scan($disabled->code)->assertNotFound()->getContent());

        $deleted = $this->menuCode();
        $this->actingAs($this->admin)->deleteJson("/api/dashboard/dynamic-qrs/{$deleted->id}")->assertOk();
        $this->assertSame($page, $this->scan($deleted->code)->assertNotFound()->getContent());

        $table = $this->table($this->restaurant);
        $tableCode = DynamicQr::withoutGlobalScopes()->findOrFail(
            $this->create(['label' => 'T', 'target_type' => 'table', 'dining_table_id' => $table->id])->json('data.id')
        );
        $table->forceFill(['is_active' => false])->save();
        $this->assertSame($page, $this->scan($tableCode->code)->assertNotFound()->getContent());

        foreach ([$disabled, $deleted, $tableCode] as $qr) {
            $this->assertSame(0, $this->scans($qr));
        }
    }

    public function test_a_code_whose_table_was_deleted_shows_the_friendly_page(): void
    {
        $table = $this->table($this->restaurant);
        $code = $this->create(['label' => 'T', 'target_type' => 'table', 'dining_table_id' => $table->id])->json('data.code');
        $table->delete();

        $this->scan($code)->assertNotFound();
    }

    // ------------------------------------------------------------ AC-7, AC-8, BR-7, BR-8

    public function test_a_browser_scan_counts_and_a_bot_or_preview_does_not(): void
    {
        $qr = $this->menuCode();

        $this->scan($qr->code, 'WhatsApp/2.23.20.0')->assertStatus(302);
        $this->scan($qr->code, 'Googlebot/2.1')->assertStatus(302);
        $this->assertSame(0, $this->scans($qr));

        $this->scan($qr->code)->assertStatus(302);
        $this->assertSame(1, $this->scans($qr));
    }

    public function test_scans_on_two_days_give_one_count_per_day_and_store_nothing_personal(): void
    {
        $qr = $this->menuCode();
        $service = app(DynamicQrService::class);

        Carbon::setTestNow('2026-12-14 10:00:00');
        $this->scan($qr->code);
        $this->scan($qr->code);
        Carbon::setTestNow('2026-12-15 09:00:00');
        $this->scan($qr->code);

        $rows = DynamicQrScanDay::query()->where('dynamic_qr_id', $qr->id)->orderBy('day')->get();
        $this->assertSame([2, 1], $rows->pluck('scans')->all());
        $this->assertSame(['id', 'dynamic_qr_id', 'day', 'scans'], array_keys($rows->first()->getAttributes()));

        $stats = $service->stats($qr, $this->restaurant->fresh());
        $this->assertSame(1, $stats['today']);
        $this->assertSame(3, $stats['last_7']);
        $this->assertCount(30, $stats['series']);
        Carbon::setTestNow();
    }

    /**
     * Sequential only: the first scan creates the day row, the second
     * increments it. The unique-violation retry for two truly concurrent
     * first scans is not exercised here (SQLite, one connection).
     */
    public function test_a_second_scan_increments_the_day_row_instead_of_adding_one(): void
    {
        $qr = $this->menuCode();
        $service = app(DynamicQrService::class);

        $service->recordScan($qr, $this->restaurant);
        $service->recordScan($qr, $this->restaurant);

        $this->assertSame(1, DynamicQrScanDay::query()->where('dynamic_qr_id', $qr->id)->count());
        $this->assertSame(2, $this->scans($qr));
    }

    public function test_scans_are_counted_on_the_restaurants_own_day(): void
    {
        $this->restaurant->forceFill(['timezone' => 'Africa/Cairo'])->save();
        $qr = $this->menuCode();

        // 23:30 UTC on the 14th is already 01:30 on the 15th in Cairo.
        Carbon::setTestNow('2026-12-14 23:30:00');
        $this->scan($qr->code);

        $row = DynamicQrScanDay::query()->where('dynamic_qr_id', $qr->id)->firstOrFail();
        $this->assertSame('2026-12-15', $row->day->toDateString());
        $this->assertSame(1, app(DynamicQrService::class)->stats($qr, $this->restaurant->fresh())['today']);
        Carbon::setTestNow();
    }

    public function test_the_short_link_uses_the_menu_domain_without_the_slug(): void
    {
        config(['platform.menu_domain' => 'xorder.test', 'platform.menu_secure' => true, 'platform.menu_port' => null]);

        $this->assertSame('https://xorder.test/q/ABCD2345', DynamicQr::urlFor('ABCD2345'));
    }

    // ------------------------------------------------------------ AC-9, AC-12 tenant boundary

    public function test_another_restaurant_cannot_list_read_retarget_download_or_delete_my_codes(): void
    {
        $qr = $this->menuCode();
        $rival = $this->tenant('rival');
        $theirs = User::factory()->restaurantAdmin($rival->id)->create();

        $this->actingAs($theirs)->getJson('/api/dashboard/dynamic-qrs')->assertOk()->assertJsonCount(0, 'data');
        $this->actingAs($theirs)->getJson("/api/dashboard/dynamic-qrs/{$qr->id}")->assertNotFound();
        $this->actingAs($theirs)->getJson("/api/dashboard/dynamic-qrs/{$qr->id}/download")->assertNotFound();
        $this->actingAs($theirs)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", ['label' => 'Hijack'])->assertNotFound();
        $this->actingAs($theirs)->deleteJson("/api/dashboard/dynamic-qrs/{$qr->id}")->assertNotFound();

        $this->assertSame('Window flyer', $qr->fresh()->label);
    }

    public function test_another_restaurants_table_cannot_be_a_destination(): void
    {
        $rivalTable = $this->table($this->tenant('rival'));

        $this->create(['label' => 'X', 'target_type' => 'table', 'dining_table_id' => $rivalTable->id])
            ->assertUnprocessable()->assertJsonValidationErrors('dining_table_id');

        $qr = $this->menuCode();
        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", [
            'target_type' => 'table', 'dining_table_id' => $rivalTable->id,
        ])->assertUnprocessable();
        $this->assertSame('menu', $qr->fresh()->target_type);
    }

    public function test_a_table_id_sent_alone_to_a_menu_code_is_never_stored(): void
    {
        $qr = $this->menuCode();
        $rivalTable = $this->table($this->tenant('rival'));

        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", ['dining_table_id' => $rivalTable->id])
            ->assertOk()->assertJsonPath('data.target_type', 'menu');
        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", ['dining_table_id' => 999999])
            ->assertOk();

        $this->assertNull($qr->fresh()->dining_table_id);
    }

    public function test_a_table_code_can_move_to_another_of_my_tables_but_not_a_rivals(): void
    {
        $t1 = $this->table($this->restaurant, 'T1');
        $t2 = $this->table($this->restaurant, 'T2');
        $id = $this->create(['label' => 'S', 'target_type' => 'table', 'dining_table_id' => $t1->id])->json('data.id');

        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$id}", ['dining_table_id' => $t2->id])
            ->assertOk()->assertJsonPath('data.dining_table_id', $t2->id);
        $rival = $this->table($this->tenant('rival'));
        $this->actingAs($this->admin)->patchJson("/api/dashboard/dynamic-qrs/{$id}", ['dining_table_id' => $rival->id])
            ->assertUnprocessable();
        $this->assertSame($t2->id, DynamicQr::withoutGlobalScopes()->find($id)->dining_table_id);
    }

    public function test_a_table_destination_needs_a_table_and_table_management(): void
    {
        $this->create(['label' => 'X', 'target_type' => 'table'])
            ->assertUnprocessable()->assertJsonValidationErrors('dining_table_id');

        $table = $this->table($this->restaurant);
        $this->restaurant->features()->where('feature_key', 'table_management')->update(['is_enabled' => false]);
        $this->create(['label' => 'X', 'target_type' => 'table', 'dining_table_id' => $table->id], $this->admin->fresh())
            ->assertUnprocessable()->assertJsonValidationErrors('dining_table_id');
    }

    // ------------------------------------------------------------ AC-10, AC-11

    public function test_settings_view_can_list_but_not_write(): void
    {
        $qr = $this->menuCode();
        $viewer = $this->staff([Cap::SETTINGS_VIEW->value]);

        $this->actingAs($viewer)->getJson('/api/dashboard/dynamic-qrs')->assertOk()->assertJsonCount(1, 'data');
        $this->create(['label' => 'X', 'target_type' => 'menu'], $viewer)->assertForbidden();
        $this->actingAs($viewer)->patchJson("/api/dashboard/dynamic-qrs/{$qr->id}", ['label' => 'Y'])->assertForbidden();
        $this->actingAs($viewer)->deleteJson("/api/dashboard/dynamic-qrs/{$qr->id}")->assertForbidden();

        $cook = $this->staff([Cap::ORDERS_VIEW->value]);
        $this->actingAs($cook)->getJson('/api/dashboard/dynamic-qrs')->assertForbidden();
    }

    public function test_a_read_only_subscription_refuses_writes(): void
    {
        $this->restaurant->forceFill(['subscription_status' => SubscriptionStatus::EXPIRED])->save();

        $this->actingAs($this->admin)->getJson('/api/dashboard/dynamic-qrs')->assertOk();
        $this->create(['label' => 'X', 'target_type' => 'menu'])->assertForbidden();
        $this->assertSame(0, DynamicQr::withoutGlobalScopes()->count());
    }

    // ------------------------------------------------------------ AC-13, BR-10

    public function test_existing_static_routes_are_unchanged(): void
    {
        // The legacy path keeps answering as before (MenuShellController::legacy).
        $this->get('/r/bistro')->assertOk();
        $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->assertOk()
            ->assertJsonPath('data.public_url', $this->restaurant->publicUrl());
    }

    // ------------------------------------------------------------ AC-14

    public function test_too_many_scans_from_one_address_are_throttled_and_not_counted(): void
    {
        config(['platform.qr_scan_per_minute' => 3]);
        $qr = $this->menuCode();

        for ($i = 0; $i < 3; $i++) {
            $this->scan($qr->code)->assertStatus(302);
        }
        $this->scan($qr->code)->assertStatus(429);

        $this->assertSame(3, $this->scans($qr));
    }
}
