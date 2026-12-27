<?php

namespace Tests\Feature\Pos;

use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\RateLimiter;
use Tests\TestCase;

/**
 * POS-BE-038 on the cloud waiter wire (dine-in-order-review-flag AC-7…AC-9):
 * the handheld sees `rounds_to_check` and clears it as the signed-in waiter.
 */
class WaiterRoundCheckTest extends TestCase
{
    use RefreshDatabase;

    private DiningTable $table;

    private MenuItem $coffee;

    private User $waiter;

    protected function setUp(): void
    {
        parent::setUp();
        RateLimiter::clear('waiter-signin');
        [, , $this->table, $this->coffee, $this->waiter] = $this->seedRestaurant('alpha');
    }

    /** @return array{Restaurant, Branch, DiningTable, MenuItem, User} */
    private function seedRestaurant(string $slug): array
    {
        $restaurant = Restaurant::factory()->create(['slug' => $slug, 'currency' => 'EGP']);
        $restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);
        $branch = new Branch(['name_en' => 'Main']);
        $branch->restaurant_id = $restaurant->id;
        $branch->save();
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $restaurant->id;
        $area->save();
        $table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $table->restaurant_id = $restaurant->id;
        $table->branch_id = $branch->id;
        $table->save();
        $category = Category::factory()->create(['restaurant_id' => $restaurant->id, 'is_active' => true]);
        $item = MenuItem::factory()->create([
            'restaurant_id' => $restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $pin = PosPin::make('1234');
        $user = User::factory()->restaurantAdmin($restaurant->id)->create([
            'name' => 'Amer', 'username' => 'amer', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash'],
        ]);

        return [$restaurant, $branch, $table, $item, $user];
    }

    private function url(string $path, string $slug = 'alpha'): string
    {
        return "/api/pos/waiter/{$slug}/v1/{$path}";
    }

    private function signIn(string $slug = 'alpha'): array
    {
        $res = $this->postJson($this->url('sign-in', $slug), [
            'username' => 'amer', 'pin' => '1234', 'device_name' => 'Amer · Android',
        ])->assertOk();
        $h = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($this->url('shift/start', $slug), [], $h)->assertOk();

        return $h;
    }

    private function sendFlaggedRound(array $h): OrderRound
    {
        $this->postJson($this->url("tables/{$this->table->id}/ops"), [
            'ops' => [['op' => 'add', 'product_id' => $this->coffee->id, 'qty' => 1], ['op' => 'send']],
            'version' => 0,
        ], $h)->assertOk();
        $round = OrderRound::withoutGlobalScopes()->latest('id')->firstOrFail();
        $round->forceFill(['review_reasons' => ['off_site']])->save();

        return $round;
    }

    public function test_the_waiter_sees_the_flag_and_clears_it_as_themself(): void
    {
        $h = $this->signIn();
        $round = $this->sendFlaggedRound($h);

        $floor = collect($this->getJson($this->url('floor'), $h)->assertOk()->json('tables'))->firstWhere('id', $this->table->id);
        $this->assertSame(1, $floor['rounds_to_check']);
        $this->getJson($this->url("tables/{$this->table->id}/check"), $h)
            ->assertOk()->assertJsonPath('rounds_to_check.0.reasons', ['off_site']);

        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked"), [], $h)
            ->assertOk()->assertJsonMissingPath('rounds_to_check');

        $round->refresh();
        $this->assertSame($this->waiter->id, (int) $round->checked_by_user_id);
        $this->assertNull($round->checked_by_terminal_id, 'no till on a waiter clear');
    }

    // AC-6: only a diner's own round is ever flagged; staff entry never is.
    public function test_a_round_the_waiter_sends_is_never_flagged(): void
    {
        $h = $this->signIn();
        $this->postJson($this->url("tables/{$this->table->id}/ops"), [
            'ops' => [['op' => 'add', 'product_id' => $this->coffee->id, 'qty' => 1], ['op' => 'send']],
            'version' => 0,
        ], $h)->assertOk()->assertJsonMissingPath('rounds_to_check');

        $this->assertNull(OrderRound::withoutGlobalScopes()->latest('id')->firstOrFail()->review_reasons);
    }

    public function test_a_waiter_who_lost_pos_operate_after_signing_in_cannot_clear(): void
    {
        $role = new Role(['name' => 'Waiter']);
        $role->restaurant_id = $this->table->restaurant_id;
        $role->forceFill(['capabilities' => ['pos.operate']])->save();
        $pin = PosPin::make('5678');
        User::factory()->staff($this->table->restaurant_id, $role->id)->create([
            'username' => 'sami', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash'],
        ]);
        $res = $this->postJson($this->url('sign-in'), [
            'username' => 'sami', 'pin' => '5678', 'device_name' => 'Sami · Android',
        ])->assertOk();
        $h = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($this->url('shift/start'), [], $h)->assertOk();
        $round = $this->sendFlaggedRound($h);

        $role->forceFill(['capabilities' => []])->save();

        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked"), [], $h)
            ->assertStatus(403)->assertJsonPath('code', 'NOT_PERMITTED');
        $this->assertNull($round->fresh()->checked_at);
    }

    public function test_a_repeat_clear_and_an_unknown_round_behave(): void
    {
        $h = $this->signIn();
        $this->sendFlaggedRound($h);

        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked"), [], $h)->assertOk();
        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked"), [], $h)->assertOk();
        $this->postJson($this->url("tables/{$this->table->id}/rounds/7/checked"), [], $h)->assertStatus(404);
    }

    public function test_another_restaurants_waiter_cannot_clear_this_round(): void
    {
        $h = $this->signIn();
        $round = $this->sendFlaggedRound($h);
        $this->seedRestaurantForBeta();
        $beta = $this->signIn('beta');

        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked", 'beta'), [], $beta)->assertStatus(404);

        $this->assertNull($round->fresh()->checked_at);
    }

    public function test_without_a_signed_in_waiter_nothing_is_cleared(): void
    {
        $h = $this->signIn();
        $round = $this->sendFlaggedRound($h);

        $this->postJson($this->url("tables/{$this->table->id}/rounds/1/checked"), [])->assertStatus(401);

        $this->assertNull($round->fresh()->checked_at);
    }

    private function seedRestaurantForBeta(): void
    {
        RateLimiter::clear('waiter-signin');
        $this->seedRestaurant('beta');
    }
}
