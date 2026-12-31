<?php

namespace Tests\Feature;

use App\Enums\RestaurantStatus;
use App\Enums\SubscriptionStatus;
use App\Enums\TenantCapability as Cap;
use App\Models\Branch;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Services\QrCodeService;
use App\Support\QrDesign;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use SimpleSoftwareIO\QrCode\Facades\QrCode;
use Tests\TestCase;

/**
 * QR code builder, part A (design and downloads) and part B (template data):
 * docs/features/dynamic-qr AC-16, AC-17, AC-18, AC-20, AC-21 (data), AC-22,
 * AC-23, AC-24, BR-9, BR-13, BR-14.
 *
 * "Same URL encoded" is proven by comparing each endpoint's image with
 * QrCodeService's rendering of the expected URL in the same design; no QR
 * decoder is installed (TECHNICAL Q2). A person still scans printed codes
 * (AC-19).
 */
class QrDesignTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private User $admin;

    private const DESIGN = [
        'fg' => '#1A2B5C', 'bg' => '#FFFFFF', 'gradient' => null,
        'style' => 'dot', 'eye' => 'circle', 'eye_color' => '#7A1030',
        'logo' => 'none', 'logo_url' => null, 'frame' => true,
        'cta_en' => 'Scan to order', 'cta_ar' => 'امسح للطلب', 'quiet_zone' => 3,
    ];

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->create([
            'status' => RestaurantStatus::ACTIVE, 'slug' => 'bistro',
        ]);
        // qr_menu is on in the default feature set at provisioning, but only as
        // a row: a restaurant without it has the builder switched off.
        foreach (['qr_menu', 'table_management', 'guest_paging'] as $key) {
            $this->restaurant->features()->create(['feature_key' => $key, 'is_enabled' => true]);
        }
        $this->admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
    }

    private function qr(): QrCodeService
    {
        return app(QrCodeService::class);
    }

    private function design(array $over = []): QrDesign
    {
        return QrDesign::fromArray(array_merge(self::DESIGN, $over), $this->restaurant->fresh());
    }

    private function save(array $over = [], ?User $as = null)
    {
        return $this->actingAs($as ?? $this->admin)->putJson('/api/dashboard/qr-design', array_merge(self::DESIGN, $over));
    }

    private function staff(array $caps): User
    {
        $role = new Role(['name' => 'Scoped '.uniqid()]);
        $role->forceFill([
            'restaurant_id' => $this->restaurant->id,
            'capabilities' => Cap::expand($caps),
        ])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    private function table(string $label = 'T1', bool $active = true, ?Restaurant $for = null): DiningTable
    {
        $for ??= $this->restaurant;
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

    private function streamed($res): string
    {
        ob_start();
        $res->baseResponse->sendContent();

        return ob_get_clean();
    }

    // ----------------------------------------------------------- reading

    public function test_a_restaurant_without_a_design_gets_todays_plain_codes(): void
    {
        $res = $this->actingAs($this->admin)->getJson('/api/dashboard/qr-design')->assertOk();

        $this->assertTrue($res->json('data.is_default'));
        $this->assertNull($res->json('data.design'));
        $this->assertSame(
            $this->qr()->svgForUrl($this->restaurant->publicUrl()),
            $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->json('data.svg'),
        );
    }

    /**
     * The no-design path must be the exact pre-feature output: the same
     * facade call with the same options QrCodeService made before (svg 320,
     * margin 1, M; png 600, margin 2, M).
     */
    public function test_no_design_output_is_byte_identical_to_the_pre_feature_code(): void
    {
        $url = $this->restaurant->publicUrl();
        $oldSvg = (string) QrCode::format('svg')->size(320)->margin(1)->errorCorrection('M')->generate($url);
        $oldPng = (string) QrCode::format('png')->size(600)->margin(2)->errorCorrection('M')->generate($url);

        $this->assertSame($oldSvg, $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->json('data.svg'));
        $this->assertSame($oldPng, $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download')));
    }

    // ----------------------------------------------------------- AC-16 / BR-13

    public function test_every_dashboard_code_uses_the_saved_design_and_keeps_its_url(): void
    {
        $table = $this->table();
        $this->save()->assertOk()->assertJsonPath('data.is_default', false);
        $design = $this->design();

        $restaurantRes = $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->assertOk();
        $this->assertSame($this->restaurant->publicUrl(), $restaurantRes->json('data.public_url'));
        $this->assertSame($this->qr()->svgForUrl($this->restaurant->publicUrl(), 320, $design), $restaurantRes->json('data.svg'));
        $this->assertStringContainsString('data-qr-frame="1"', $restaurantRes->json('data.svg'));

        $counter = $this->actingAs($this->admin)->getJson('/api/dashboard/pager-qr')->assertOk();
        $this->assertSame($this->qr()->svgForUrl($this->restaurant->pagerJoinUrl(), 320, $design), $counter->json('data.svg'));

        $tableRes = $this->actingAs($this->admin)->getJson("/api/dashboard/tables/{$table->id}/qr")->assertOk();
        $this->assertSame($table->publicUrl(), $tableRes->json('data.url'));
        $this->assertSame($this->qr()->svgForUrl($table->publicUrl(), 320, $design), $tableRes->json('data.svg'));

        $png = $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download')->assertOk());
        $this->assertSame($this->qr()->pngForUrl($this->restaurant->publicUrl(), 600, $design), $png);
        $this->assertNotSame($this->qr()->pngForUrl($this->restaurant->publicUrl()), $png);

        $tablePng = $this->streamed($this->actingAs($this->admin)->get("/api/dashboard/tables/{$table->id}/qr/download")->assertOk());
        $this->assertSame($this->qr()->pngForUrl($table->publicUrl(), 600, $design), $tablePng);
    }

    public function test_the_bulk_zip_uses_the_design_and_keeps_its_file_names(): void
    {
        $table = $this->table('Patio 1');
        $this->save()->assertOk();

        $res = $this->actingAs($this->admin)->post('/api/dashboard/tables/qr/download-bulk', ['ids' => [$table->id]])->assertOk();
        $zip = new \ZipArchive;
        $zip->open($res->baseResponse->getFile()->getPathname());
        $entry = $this->qr()->tableZipEntryName($table);

        $this->assertSame($this->qr()->pngForUrl($table->fresh()->publicUrl(), 600, $this->design()), $zip->getFromName($entry));
        $zip->close();
    }

    // ----------------------------------------------------------- AC-17

    public function test_a_logo_from_the_uploads_disk_is_embedded_with_high_error_correction(): void
    {
        Storage::fake('public');
        $file = UploadedFile::fake()->image('logo.png', 400, 400);
        $url = $this->actingAs($this->admin)->post('/api/uploads/image', ['image' => $file, 'folder' => 'logos'])
            ->assertCreated()->json('data.url');

        $this->save(['logo' => 'upload', 'logo_url' => $url])->assertOk()->assertJsonPath('data.logo_ok', true);
        $design = $this->design(['logo' => 'upload', 'logo_url' => $url]);
        $this->assertSame('H', $design->errorCorrection());

        $svg = $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->json('data.svg');
        $this->assertStringContainsString('data-qr-logo="1"', $svg);
        $this->assertStringContainsString('data:image/png;base64,', $svg);
        // The logo box is 20% of the 320 px code: 64 px, never more.
        $this->assertMatchesRegularExpression('/data-qr-logo="1"><rect x="128" y="128" width="64" height="64"/', $svg);

        $png = $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download'));
        $this->assertNotSame($this->qr()->pngForUrl($this->restaurant->publicUrl(), 600, $this->design()), $png);
    }

    public function test_a_logo_from_another_website_is_refused_and_never_fetched(): void
    {
        $this->save(['logo' => 'upload', 'logo_url' => 'https://evil.example/logo.png'])
            ->assertUnprocessable()->assertJsonValidationErrors('logo_url');
    }

    /** BR-22, BR-23: the tagline is saved and handed to the print page; the footer cannot be switched off (D10). */
    public function test_tagline_is_saved_and_the_footer_cannot_be_switched_off(): void
    {
        $this->save(['tagline_en' => 'Place to recharge', 'tagline_ar' => 'مكان للراحة', 'powered_by' => false])->assertOk();

        $stored = $this->restaurant->fresh()->qr_design;
        $this->assertArrayNotHasKey('layout', $stored);
        $this->assertSame('Place to recharge', $stored['tagline_en']);
        $this->assertArrayNotHasKey('powered_by', $stored);

        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates')->assertOk()
            ->assertJsonPath('data.design.tagline_ar', 'مكان للراحة')
            ->assertJsonMissingPath('data.design.powered_by');
    }

    /** The builder's live layout preview needs the names it prints (additive field). */
    public function test_the_builder_payload_carries_the_restaurant_names(): void
    {
        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-design')->assertOk()
            ->assertJsonPath('data.restaurant_name.en', $this->restaurant->name_en ?: $this->restaurant->name)
            ->assertJsonPath('data.restaurant_name.ar', $this->restaurant->name_ar ?: $this->restaurant->name);
    }

    public function test_a_long_tagline_is_a_validation_error_and_a_layout_key_is_ignored(): void
    {
        $this->save(['layout' => 'block'])->assertOk();
        $this->assertArrayNotHasKey('layout', $this->restaurant->fresh()->qr_design);
        $this->save(['tagline_en' => str_repeat('a', 61)])->assertUnprocessable()->assertJsonValidationErrors('tagline_en');
    }

    /** AC-26: the print text is print-only; the code image never changes with it. */
    public function test_the_print_text_never_changes_the_code_image(): void
    {
        $this->save()->assertOk();
        $before = $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download'));
        $this->save(['tagline_en' => 'Hi', 'tagline_ar' => 'أهلاً'])->assertOk();

        $this->assertSame($before, $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download')));
    }

    /** D8: the rust-on-grey colours of a client's existing poster can now be saved. */
    public function test_a_three_to_one_design_can_be_saved(): void
    {
        $this->save(['fg' => '#C8513A', 'bg' => '#F7F7F7', 'eye_color' => null])->assertOk();
        $this->save(['fg' => '#999999', 'bg' => '#FFFFFF', 'eye_color' => null])->assertUnprocessable()->assertJsonValidationErrors('fg');
    }

    public function test_two_gradient_codes_never_share_a_gradient_id(): void
    {
        $design = QrDesign::fromArray(['gradient' => ['to' => '#7A1030', 'type' => 'diagonal']]);
        $a = $this->qr()->svgForUrl('https://example.test/a', 320, $design);
        $b = $this->qr()->svgForUrl('https://example.test/a', 320, $design);

        preg_match_all('/\bid="([^"]+)"/', $a, $idsA);
        preg_match_all('/\bid="([^"]+)"/', $b, $idsB);
        $this->assertNotEmpty($idsA[1]);
        $this->assertSame([], array_intersect($idsA[1], $idsB[1]));
        foreach ($idsA[1] as $id) {
            $this->assertStringContainsString('url(#'.$id.')', $a);
        }
    }

    public function test_a_look_alike_uploads_path_on_another_host_is_refused(): void
    {
        $this->save(['logo' => 'upload', 'logo_url' => 'https://evil.example/storage/logos/x.webp'])
            ->assertUnprocessable()->assertJsonValidationErrors('logo_url');
    }

    public function test_a_missing_restaurant_logo_falls_back_to_no_logo_with_a_warning(): void
    {
        Storage::fake('public');
        $this->restaurant->forceFill(['logo_url' => '/storage/logos/gone.webp'])->save();

        $this->save(['logo' => 'restaurant'])->assertOk()->assertJsonPath('data.logo_ok', false);

        $svg = $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->assertOk()->json('data.svg');
        $this->assertStringNotContainsString('data-qr-logo', $svg);
        $this->actingAs($this->admin)->get('/api/dashboard/qr/download')->assertOk();
    }

    // ----------------------------------------------------------- AC-18

    public function test_a_low_contrast_or_inverted_design_is_refused_and_the_previous_one_stays(): void
    {
        $this->save()->assertOk();

        $this->save(['fg' => '#CCCCCC'])->assertUnprocessable()->assertJsonValidationErrors('fg');
        $this->save(['fg' => '#FFFFFF', 'bg' => '#000000'])->assertUnprocessable()->assertJsonValidationErrors('fg');

        $this->assertSame('#1A2B5C', $this->restaurant->fresh()->qr_design['fg']);
    }

    public function test_the_preview_draws_a_refused_design_and_says_why(): void
    {
        $res = $this->actingAs($this->admin)
            ->postJson('/api/dashboard/qr-design/preview', array_merge(self::DESIGN, ['fg' => '#CCCCCC']))
            ->assertOk();

        $this->assertStringContainsString('<svg', $res->json('data.svg'));
        $this->assertSame(__('xorder.validation.qr_design_low_contrast'), $res->json('data.problem'));
        $this->assertNull($this->restaurant->fresh()->qr_design);
    }

    public function test_invalid_values_are_validation_errors(): void
    {
        $this->save(['style' => 'hearts', 'quiet_zone' => 0, 'fg' => 'red'])
            ->assertUnprocessable()->assertJsonValidationErrors(['style', 'quiet_zone', 'fg']);
    }

    // ----------------------------------------------------------- AC-22 / AC-24

    public function test_saving_or_resetting_a_design_changes_no_url_or_token(): void
    {
        $table = $this->table();
        $before = [$this->restaurant->publicUrl(), $this->restaurant->slug, $table->public_token, $table->publicUrl()];

        $this->save()->assertOk();
        $this->actingAs($this->admin)->deleteJson('/api/dashboard/qr-design')->assertOk();

        $r = $this->restaurant->fresh();
        $t = $table->fresh();
        $this->assertSame($before, [$r->publicUrl(), $r->slug, $t->public_token, $t->publicUrl()]);
    }

    public function test_reset_returns_todays_plain_code(): void
    {
        $this->save()->assertOk();
        $this->actingAs($this->admin)->deleteJson('/api/dashboard/qr-design')
            ->assertOk()->assertJsonPath('data.is_default', true);

        $this->assertNull($this->restaurant->fresh()->qr_design);
        $png = $this->streamed($this->actingAs($this->admin)->get('/api/dashboard/qr/download'));
        $this->assertSame($this->qr()->pngForUrl($this->restaurant->publicUrl()), $png);
    }

    // ----------------------------------------------------------- AC-23 and gates

    public function test_settings_view_only_can_read_and_preview_but_not_save(): void
    {
        $viewer = $this->staff([Cap::SETTINGS_VIEW->value]);

        $this->actingAs($viewer)->getJson('/api/dashboard/qr-design')->assertOk();
        $this->actingAs($viewer)->postJson('/api/dashboard/qr-design/preview', self::DESIGN)->assertOk();
        $this->save([], $viewer)->assertForbidden();
        $this->actingAs($viewer)->deleteJson('/api/dashboard/qr-design')->assertForbidden();
    }

    public function test_tables_view_only_can_print_designed_table_templates_but_not_change_the_design(): void
    {
        $table = $this->table();
        $this->save()->assertOk();
        $waiter = $this->staff([Cap::TABLES_VIEW->value]);

        $this->actingAs($waiter)->getJson('/api/dashboard/qr-templates')->assertOk()
            ->assertJsonPath('data.tables.0.id', $table->id);
        $this->actingAs($waiter)->getJson('/api/dashboard/qr-design')->assertOk();
        $this->assertSame(
            $this->qr()->svgForUrl($table->publicUrl(), 320, $this->design()),
            $this->actingAs($waiter)->getJson("/api/dashboard/tables/{$table->id}/qr")->json('data.svg'),
        );
        $this->actingAs($waiter)->postJson('/api/dashboard/qr-design/preview', self::DESIGN)->assertForbidden();
        $this->save([], $waiter)->assertForbidden();
    }

    public function test_a_role_with_neither_capability_is_refused(): void
    {
        $cook = $this->staff([Cap::ORDERS_VIEW->value]);

        $this->actingAs($cook)->getJson('/api/dashboard/qr-design')->assertForbidden();
        $this->actingAs($cook)->getJson('/api/dashboard/qr-templates')->assertForbidden();
    }

    public function test_a_read_only_subscription_cannot_save_the_design(): void
    {
        $this->restaurant->forceFill(['subscription_status' => SubscriptionStatus::EXPIRED])->save();

        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-design')->assertOk();
        $this->save()->assertForbidden();
        $this->assertNull($this->restaurant->fresh()->qr_design);
    }

    public function test_qr_menu_switched_off_hides_the_builder_but_not_the_existing_qr_routes(): void
    {
        $this->restaurant->features()->where('feature_key', 'qr_menu')->update(['is_enabled' => false]);

        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-design')->assertForbidden();
        $this->actingAs($this->admin)->getJson('/api/dashboard/qr')->assertOk();
    }

    public function test_the_design_is_never_mass_assignable_through_the_profile(): void
    {
        $this->assertNotContains('qr_design', $this->restaurant->getFillable());
    }

    // ----------------------------------------------------------- tenant boundary

    public function test_a_design_belongs_to_the_signed_in_restaurant_only(): void
    {
        $other = Restaurant::factory()->create(['status' => RestaurantStatus::ACTIVE, 'slug' => 'rival']);
        $other->features()->create(['feature_key' => 'qr_menu', 'is_enabled' => true]);
        $theirAdmin = User::factory()->restaurantAdmin($other->id)->create();

        $this->save()->assertOk();

        $this->assertNull($other->fresh()->qr_design);
        $this->actingAs($theirAdmin)->getJson('/api/dashboard/qr-design')->assertOk()->assertJsonPath('data.is_default', true);
        $this->assertSame(
            $this->qr()->svgForUrl($other->publicUrl()),
            $this->actingAs($theirAdmin)->getJson('/api/dashboard/qr')->json('data.svg'),
        );
    }

    // ----------------------------------------------------------- every code follows the design (D11)

    /** D11: the design controls ALL the restaurant's codes, the Super Admin view and the public demo code too. */
    public function test_super_admin_and_public_codes_follow_the_design(): void
    {
        $this->save()->assertOk();
        $restaurant = $this->restaurant->fresh();
        $designed = $this->qr()->svgForUrl($restaurant->publicUrl(), 320, QrDesign::of($restaurant));
        $this->assertNotSame($this->qr()->svgForUrl($restaurant->publicUrl()), $designed);

        $this->assertSame($designed, $this->get('/api/public/restaurants/bistro/qr')->assertOk()->getContent());

        $super = User::factory()->superAdmin()->create();
        $this->assertSame(
            $designed,
            $this->actingAs($super)->getJson("/api/admin/restaurants/{$restaurant->id}/qr")->json('data.svg'),
        );
    }

    /** D11: the tables JSON export (dashboard and Super Admin) carries the designed PNGs, still decodable. */
    public function test_the_tables_json_export_uses_the_design(): void
    {
        $body = ['ids' => [$this->table()->id], 'format' => 'json'];
        $plain = $this->actingAs($this->admin)->postJson('/api/dashboard/tables/qr/download-bulk', $body)->assertOk()->json('data.0.qr_png_base64');
        $this->save()->assertOk();
        $designed = $this->actingAs($this->admin)->postJson('/api/dashboard/tables/qr/download-bulk', $body)->assertOk()->json('data.0.qr_png_base64');

        $this->assertNotNull($designed);
        $this->assertNotSame($plain, $designed);
        $this->assertNotFalse(imagecreatefromstring(base64_decode($designed, true)));
    }

    // ----------------------------------------------------------- BR-9 audit

    public function test_a_design_change_is_audited_with_the_actor(): void
    {
        $dir = storage_path('framework/testing/audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $dir.'/activity.log']);
        Log::forgetChannel('activity');

        try {
            $this->save()->assertOk();

            $file = $dir.'/activity-'.now()->format('Y-m-d').'.log';
            $events = array_map(fn ($l) => json_decode($l, true), array_values(array_filter(explode("\n", (string) @file_get_contents($file)))));
            $update = collect($events)->firstWhere('action', 'restaurant.updated');

            $this->assertNotNull($update);
            $this->assertArrayHasKey('qr_design', $update['properties']['changes'] ?? []);
            $this->assertSame($this->admin->id, $update['actor_id'] ?? $update['user_id'] ?? null);
        } finally {
            Log::forgetChannel('activity');
            File::deleteDirectory($dir);
        }
    }

    // ----------------------------------------------------------- part B: templates

    public function test_template_data_lists_active_tables_with_current_urls_and_designed_codes(): void
    {
        $tables = collect(range(1, 10))->map(fn ($i) => $this->table("T{$i}"));
        $this->table('Closed', active: false);
        $this->save()->assertOk();

        $res = $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates')->assertOk();

        $this->assertCount(10, $res->json('data.tables'));
        foreach ($res->json('data.tables') as $row) {
            $t = $tables->firstWhere('id', $row['id']);
            $this->assertSame($t->label, $row['label']);
            $this->assertSame($t->publicUrl(), $row['url']);
            $this->assertSame($this->qr()->svgForUrl($t->publicUrl(), 320, $this->design()), $row['svg']);
        }
        $this->assertSame($this->restaurant->publicUrl(), $res->json('data.menu.url'));
        $this->assertSame($this->restaurant->pagerJoinUrl(), $res->json('data.counter.url'));

        $all = $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates?include_inactive=1')->assertOk();
        $this->assertCount(11, $all->json('data.tables'));
    }

    public function test_template_data_follows_the_menu_languages(): void
    {
        $this->restaurant->forceFill(['bilingual' => false, 'default_language' => 'ar'])->save();
        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates')
            ->assertOk()->assertJsonPath('data.languages', ['ar']);

        $this->restaurant->forceFill(['bilingual' => true, 'default_language' => 'en'])->save();
        $this->actingAs($this->admin->fresh())->getJson('/api/dashboard/qr-templates')
            ->assertOk()->assertJsonPath('data.languages', ['en', 'ar']);
    }

    public function test_template_data_without_table_management_has_no_tables(): void
    {
        $this->table();
        $this->restaurant->features()->where('feature_key', 'table_management')->update(['is_enabled' => false]);

        $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates')
            ->assertOk()->assertJsonPath('data.tables', []);
    }

    public function test_template_tables_are_this_restaurants_only(): void
    {
        $other = Restaurant::factory()->create(['status' => RestaurantStatus::ACTIVE]);
        $this->table('Theirs', for: $other);
        $mine = $this->table('Mine');

        $rows = $this->actingAs($this->admin)->getJson('/api/dashboard/qr-templates')->json('data.tables');
        $this->assertSame([$mine->id], array_column($rows, 'id'));
    }
}
