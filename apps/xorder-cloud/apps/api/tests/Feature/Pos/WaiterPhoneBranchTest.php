<?php

namespace Tests\Feature\Pos;

use App\Enums\UserStatus;
use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\OrderRound;
use App\Models\PosWaiterDevice;
use App\Models\PosWaiterSession;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Support\PosPin;
use Closure;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\RateLimiter;
use Tests\TestCase;

/**
 * XORD-203: a waiter's phone tied to a branch works that branch's tables only,
 * and nobody works on it once that branch is deleted or deactivated.
 */
class WaiterPhoneBranchTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private Branch $a;

    private Branch $b;

    private DiningTable $tableA;

    private DiningTable $tableB;

    private MenuItem $coffee;

    private User $owner;

    private string $auditDir;

    protected function setUp(): void
    {
        parent::setUp();
        RateLimiter::clear('waiter-signin');

        $this->restaurant = $this->restaurant('alpha');
        $this->a = $this->branch($this->restaurant, 'Zamalek');
        $this->b = $this->branch($this->restaurant, 'Maadi');
        $this->tableA = $this->table($this->a, 'A1');
        $this->tableB = $this->table($this->b, 'B1');
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $this->owner = $this->person($this->restaurant, 'amer');

        $this->auditDir = storage_path('framework/testing/waiter-phone-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->auditDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->auditDir);
        parent::tearDown();
    }

    private function restaurant(string $slug): Restaurant
    {
        $restaurant = Restaurant::factory()->create(['slug' => $slug, 'currency' => 'EGP']);
        $restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        return $restaurant;
    }

    private function branch(Restaurant $restaurant, string $name): Branch
    {
        $branch = new Branch(['name_en' => $name]);
        $branch->restaurant_id = $restaurant->id;
        $branch->save();

        return $branch;
    }

    private function table(Branch $branch, string $label): DiningTable
    {
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $branch->restaurant_id;
        $area->save();
        $table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label, 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $table->restaurant_id = $branch->restaurant_id;
        $table->branch_id = $branch->id;
        $table->save();

        return $table;
    }

    private function person(Restaurant $restaurant, string $username): User
    {
        $pin = PosPin::make('1234');

        return User::factory()->restaurantAdmin($restaurant->id)->create([
            'name' => ucfirst($username), 'username' => $username, 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash'],
        ]);
    }

    private function url(string $path, string $slug = 'alpha'): string
    {
        return "/api/pos/waiter/{$slug}/v1/{$path}";
    }

    /** Sign-in as the phone holding [$token], or as a new phone. */
    private function attempt(?string $token = null, string $username = 'amer', string $pin = '1234', string $slug = 'alpha')
    {
        return $this->postJson($this->url('sign-in', $slug), [
            'username' => $username, 'pin' => $pin, 'device_name' => 'Phone',
        ], $token !== null ? ['Authorization' => 'Device '.$token] : []);
    }

    /** A phone signed in and on the clock. @return array<string,string> its headers */
    private function phone(?string $token = null, string $slug = 'alpha'): array
    {
        $res = $this->attempt($token, slug: $slug)->assertOk();
        $h = ['Authorization' => 'Device '.($token ?? $res->json('device_token')), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($this->url('shift/start', $slug), [], $h)->assertOk();

        return $h;
    }

    private function token(array $h): string
    {
        return substr($h['Authorization'], strlen('Device '));
    }

    private function choose(?int $branchId, ?PosWaiterDevice $device = null, ?User $as = null)
    {
        $res = $this->actingAs($as ?? $this->owner)->patchJson(
            '/api/dashboard/waiter-devices/'.($device ?? PosWaiterDevice::latest('id')->first())->id.'/branch',
            ['branch_id' => $branchId],
        );
        $this->app['auth']->forgetGuards();

        return $res;
    }

    /** @return list<string> the labels on this phone's floor */
    private function floor(array $h): array
    {
        return array_column($this->getJson($this->url('floor'), $h)->assertOk()->json('tables'), 'label');
    }

    private function send(array $h, DiningTable $table)
    {
        return $this->postJson($this->url("tables/{$table->id}/ops"), [
            'ops' => [['op' => 'add', 'product_id' => $this->coffee->id, 'qty' => 1], ['op' => 'send']], 'version' => 0,
        ], $h);
    }

    /** @return list<array<string,mixed>> */
    private function audited(): array
    {
        $file = $this->auditDir.'/activity-'.now()->format('Y-m-d').'.log';
        $lines = file_exists($file) ? array_filter(explode("\n", file_get_contents($file))) : [];

        return array_values(array_filter(
            array_map(fn ($l) => json_decode($l, true), $lines),
            fn ($e) => $e['action'] === 'pos_waiter_device.branch_changed',
        ));
    }

    // -------------------------------------------------- phones from before

    public function test_a_phone_registered_before_branches_keeps_every_branch(): void
    {
        $h = $this->phone();
        // As the migration leaves an existing row: the column default.
        PosWaiterDevice::sole()->forceFill(['branch_scope' => 'all'])->save();

        $this->assertEqualsCanonicalizing(['A1', 'B1'], $this->floor($h));
        $this->send($h, $this->tableA)->assertOk();
        $this->send($h, $this->tableB)->assertOk();
    }

    public function test_the_column_default_is_every_branch(): void
    {
        $id = DB::table('pos_waiter_devices')->insertGetId([
            'restaurant_id' => $this->restaurant->id, 'name' => 'Old', 'token_hash' => str_repeat('a', 64),
        ]);

        $this->assertNull(PosWaiterDevice::find($id)->tableBranchId());
        $this->assertFalse(PosWaiterDevice::find($id)->branchClosed());
    }

    // ------------------------------------------------------ one branch only

    public function test_a_phone_with_a_branch_works_only_that_branchs_tables(): void
    {
        $h = $this->phone();
        $this->choose($this->a->id)->assertOk()->assertJsonPath('data.branch.id', $this->a->id);

        $this->assertSame(['A1'], $this->floor($h));
        $this->send($h, $this->tableA)->assertOk();
        $this->getJson($this->url("tables/{$this->tableA->id}/check"), $h)->assertOk();

        // Another branch's table answers as one that does not exist.
        $orders = Order::withoutGlobalScopes()->count();
        $this->getJson($this->url("tables/{$this->tableB->id}/check"), $h)->assertNotFound()->assertJsonPath('code', 'NOT_FOUND');
        $this->send($h, $this->tableB)->assertNotFound()->assertJsonPath('code', 'NOT_FOUND');
        $this->assertSame($orders, Order::withoutGlobalScopes()->count());
    }

    public function test_a_flagged_round_in_another_branch_cannot_be_cleared(): void
    {
        $h = $this->phone();
        $this->choose($this->b->id)->assertOk();
        $this->send($h, $this->tableB)->assertOk();
        $round = OrderRound::withoutGlobalScopes()->latest('id')->firstOrFail();
        $round->forceFill(['review_reasons' => ['off_site']])->save();

        $this->choose($this->a->id)->assertOk();
        $this->postJson($this->url("tables/{$this->tableB->id}/rounds/1/checked"), [], $h)->assertNotFound();
        $this->assertNull($round->fresh()->checked_at);

        $this->choose($this->b->id)->assertOk();
        $this->postJson($this->url("tables/{$this->tableB->id}/rounds/1/checked"), [], $h)->assertOk();
        $this->assertNotNull($round->fresh()->checked_at);
    }

    public function test_changing_the_branch_takes_effect_without_signing_in_again(): void
    {
        $h = $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->assertSame(['A1'], $this->floor($h));
        $this->choose($this->b->id)->assertOk();
        $this->assertSame(['B1'], $this->floor($h));
        $this->choose(null)->assertOk()->assertJsonPath('data.branch_scope', 'all')->assertJsonPath('data.branch', null);
        $this->assertEqualsCanonicalizing(['A1', 'B1'], $this->floor($h));
    }

    // ------------------------------------------------- the branch is closed

    public function test_deleting_the_branch_signs_the_waiter_out_until_another_is_chosen(): void
    {
        $h = $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->floor($h);

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/branches/{$this->a->id}")->assertOk();
        $this->app['auth']->forgetGuards();

        $this->getJson($this->url('floor'), $h)->assertStatus(401)->assertJsonPath('code', 'SIGN_IN_REQUIRED');
        $this->assertSame(0, PosWaiterSession::count());
        $this->assertBlockedUntil($h, fn () => $this->choose($this->b->id)->assertOk(), ['B1']);

        // Nobody lost their account with the branch.
        $this->assertSame(UserStatus::ACTIVE, $this->owner->fresh()->status);
    }

    public function test_deactivating_the_branch_does_the_same_and_reactivating_lets_them_back(): void
    {
        $h = $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->floor($h);

        $this->a->update(['is_active' => false]);

        foreach (['floor', 'menu', 'shift'] as $path) {
            $this->getJson($this->url($path), $h)->assertStatus(401)->assertJsonPath('code', 'SIGN_IN_REQUIRED');
        }
        $this->assertBlockedUntil($h, fn () => $this->a->update(['is_active' => true]), ['A1']);
    }

    /** @param list<string> $tables what the phone lists once [$fix] has run */
    private function assertBlockedUntil(array $h, Closure $fix, array $tables): void
    {
        $token = $this->token($h);
        $this->attempt($token)->assertForbidden()
            ->assertJsonPath('code', 'NOT_PERMITTED')->assertJsonPath('reason', 'branch_not_set');
        // The PIN is judged first: a guesser learns nothing from the branch.
        $this->attempt($token, pin: '9999')->assertStatus(401)->assertJsonPath('code', 'PIN_WRONG');
        $this->assertSame(0, PosWaiterSession::count());
        $this->assertSame(1, PosWaiterDevice::count());

        $fix();
        // The old session does not come back to life; signing in does.
        $this->getJson($this->url('floor'), $h)->assertStatus(401);
        $this->assertSame($tables, $this->floor($this->phone($token)));
    }

    public function test_closing_one_branch_leaves_other_phones_alone(): void
    {
        $h = $this->phone();
        $this->choose($this->b->id)->assertOk();
        $this->a->update(['is_active' => false]);

        $this->assertSame(['B1'], $this->floor($h));
    }

    public function test_a_waiter_whose_account_is_disabled_or_deleted_is_signed_out(): void
    {
        $h = $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->floor($h);

        $this->owner->forceFill(['status' => UserStatus::SUSPENDED])->save();
        $this->getJson($this->url('floor'), $h)->assertStatus(401)->assertJsonPath('code', 'SIGN_IN_REQUIRED');

        $this->owner->forceFill(['status' => UserStatus::ACTIVE])->save();
        $this->getJson($this->url('floor'), $h)->assertOk();
        $this->owner->delete();
        $this->getJson($this->url('floor'), $h)->assertStatus(401)->assertJsonPath('code', 'SIGN_IN_REQUIRED');
    }

    // ----------------------------------------------------------- new phones

    public function test_a_new_phone_lists_no_tables_until_the_dashboard_chooses(): void
    {
        $h = $this->phone();

        $this->assertSame([], $this->floor($h));
        $this->getJson($this->url("tables/{$this->tableA->id}/check"), $h)->assertNotFound();
        $this->send($h, $this->tableA)->assertNotFound();

        $this->choose($this->a->id)->assertOk();
        $this->assertSame(['A1'], $this->floor($h));
    }

    public function test_forgetting_the_phone_is_not_a_way_out_of_its_branch(): void
    {
        $this->phone();
        $this->choose($this->a->id)->assertOk();

        // The app's "forget" drops the token; the next sign-in is a new phone.
        $this->assertSame([], $this->floor($this->phone()));
        $this->assertSame(2, PosWaiterDevice::count());
    }

    public function test_forgetting_the_phone_is_not_a_way_out_of_a_closed_branch_either(): void
    {
        $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->a->update(['is_active' => false]); // one active branch is left

        $h = $this->phone();
        $this->assertSame([], $this->floor($h));
        $this->send($h, $this->tableA)->assertNotFound();
        $this->send($h, $this->tableB)->assertNotFound();

        // Nor once the closed branch is deleted.
        $this->a->delete();
        $this->assertSame([], $this->floor($this->phone()));
    }

    public function test_in_a_one_branch_restaurant_a_new_phone_works_at_once(): void
    {
        $solo = $this->restaurant('solo');
        $this->table($this->branch($solo, 'Only'), 'S1');
        $this->person($solo, 'amer');

        $h = $this->phone(slug: 'solo');
        $this->assertSame(['S1'], array_column($this->getJson($this->url('floor', 'solo'), $h)->assertOk()->json('tables'), 'label'));
        $this->assertSame('all', PosWaiterDevice::sole()->branch_scope);
    }

    /** What phones registered before a second branch opened keep, until the dashboard says otherwise. */
    public function test_a_phone_from_before_the_second_branch_keeps_every_branch(): void
    {
        $this->b->update(['is_active' => false]);
        $h = $this->phone();
        $this->b->update(['is_active' => true]);

        $this->assertEqualsCanonicalizing(['A1', 'B1'], $this->floor($h));
        $this->assertSame([], $this->floor($this->phone()));
    }

    public function test_a_waiting_phone_cannot_clear_a_round_and_choosing_does_not_unrevoke(): void
    {
        $h = $this->phone();
        $this->postJson($this->url("tables/{$this->tableA->id}/rounds/1/checked"), [], $h)->assertNotFound();

        $device = PosWaiterDevice::sole();
        $device->forceFill(['revoked_at' => now()])->save();
        $this->choose($this->a->id)->assertOk();
        $this->getJson($this->url('floor'), $h)->assertForbidden()->assertJsonPath('code', 'DEVICE_REVOKED');
    }

    // ------------------------------------------------------- the dashboard

    public function test_the_list_names_each_phones_branch_and_what_can_be_chosen(): void
    {
        $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->b->update(['is_active' => false]);

        $list = $this->actingAs($this->owner)->getJson('/api/dashboard/waiter-devices')->assertOk()
            ->assertJsonPath('data.0.branch.name_en', 'Zamalek')
            ->assertJsonPath('data.0.branch_closed', false)
            ->assertJsonMissingPath('data.0.token_hash');
        $this->assertSame([$this->a->id], array_column($list->json('branches'), 'id'));

        $this->a->update(['is_active' => false]);
        $this->getJson('/api/dashboard/waiter-devices')->assertJsonPath('data.0.branch_closed', true);
    }

    public function test_only_an_active_branch_of_this_restaurant_can_be_chosen(): void
    {
        $this->phone();
        $foreign = $this->branch($this->restaurant('beta'), 'Beta');
        $this->b->update(['is_active' => false]);

        foreach ([$foreign->id, $this->b->id, 999999] as $id) {
            $this->choose($id)->assertStatus(422)->assertJsonValidationErrors('branch_id');
        }
        $device = PosWaiterDevice::sole();
        // Nothing sent is a mistake, never "every branch".
        $this->actingAs($this->owner)->patchJson("/api/dashboard/waiter-devices/{$device->id}/branch", [])
            ->assertStatus(422)->assertJsonValidationErrors('branch_id');
        $this->assertSame('waiting', $device->fresh()->branch_scope);
        $this->assertSame([], $this->audited());
    }

    public function test_another_restaurant_cannot_choose_for_my_phone(): void
    {
        $this->phone();
        $beta = $this->restaurant('beta');
        $theirs = $this->branch($beta, 'Beta');

        $this->choose($theirs->id, as: $this->person($beta, 'zed'))->assertNotFound();
        $this->choose(null, as: User::where('username', 'zed')->sole())->assertNotFound();
        $this->assertSame('waiting', PosWaiterDevice::sole()->branch_scope);
    }

    public function test_choosing_needs_tables_update(): void
    {
        $this->phone();
        $role = new Role(['name' => 'Floor']);
        $role->forceFill([
            'restaurant_id' => $this->restaurant->id, 'capabilities' => ['tables.view'], 'is_system' => false,
        ])->save();
        $staff = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $this->choose($this->a->id, as: $staff)->assertForbidden();
        $role->forceFill(['capabilities' => ['tables.view', 'tables.update']])->save();
        $this->choose($this->a->id, as: $staff->fresh())->assertOk();
    }

    public function test_a_change_is_audited_once_with_who_and_what(): void
    {
        $this->phone();
        $this->choose($this->a->id)->assertOk();
        $this->choose($this->a->id)->assertOk(); // the same again: nothing changed
        $this->choose($this->b->id)->assertOk();

        $events = $this->audited();
        $this->assertCount(2, $events);
        $this->assertSame($this->owner->id, $events[1]['actor_id']);
        $this->assertSame($this->a->id, $events[1]['properties']['before']['branch_id']);
        $this->assertSame($this->b->id, $events[1]['properties']['after']['branch_id']);
    }
}
