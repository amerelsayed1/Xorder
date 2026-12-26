<?php

namespace Tests\Feature\Pos;

use App\Enums\RoleEnum;
use App\Models\PosWaiterDevice;
use App\Models\Restaurant;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/**
 * XORD-072 (owner decision 2026-12-14): the cloud waiter sign-in counts
 * failures per username as well as per device/address; only that username's
 * own correct sign-in clears its count; each lockout in a row doubles from one
 * minute up to 15; and a right PIN without pos.operate gets exactly the wrong
 * PIN's answer and counts as a failure. Same policy as the till (XORD-068).
 *
 * Every guess comes from its own address unless the test says otherwise, so
 * the per-address count (and the route's throttle) cannot be what locks.
 */
class WaiterSignInLockoutTest extends TestCase
{
    use RefreshDatabase;

    private Restaurant $restaurant;

    private int $ip = 1;

    protected function setUp(): void
    {
        parent::setUp();

        $this->restaurant = Restaurant::factory()->create(['slug' => 'alpha', 'currency' => 'EGP']);
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $this->staff('amer', '1234');
        $this->staff('manager', '9876');
    }

    private function staff(string $username, string $pin, bool $operate = true): User
    {
        $hash = PosPin::make($pin);
        $attrs = ['username' => $username, 'pos_pin_salt' => $hash['salt'], 'pos_pin_hash' => $hash['hash']];
        if (! $operate) {
            $attrs += ['role' => RoleEnum::RESTAURANT_STAFF, 'role_id' => null];
        }

        return User::factory()->restaurantAdmin($this->restaurant->id)->create($attrs);
    }

    private function attempt(string $username, string $pin, ?string $ip = null): TestResponse
    {
        $ip ??= '10.0.0.'.($this->ip++);

        return $this->withServerVariables(['REMOTE_ADDR' => $ip])
            ->postJson('/api/pos/waiter/alpha/v1/sign-in', ['username' => $username, 'pin' => $pin]);
    }

    private function failTimes(string $username, int $n): void
    {
        for ($i = 0; $i < $n; $i++) {
            $this->attempt($username, '0000')->assertUnauthorized()->assertJsonPath('code', 'PIN_WRONG');
        }
    }

    public function test_guesses_from_many_addresses_lock_the_username(): void
    {
        $this->failTimes('manager', 5);

        // Even the right PIN, from a fresh address, is not looked at now.
        $this->attempt('manager', '9876')
            ->assertStatus(429)->assertJsonPath('code', 'TOO_MANY_ATTEMPTS');
    }

    public function test_signing_in_as_yourself_between_guesses_does_not_reset_a_colleagues_count(): void
    {
        $ip = '10.9.9.9';
        for ($i = 0; $i < 4; $i++) {
            $this->attempt('manager', '0000', $ip)->assertUnauthorized();
            $this->attempt('amer', '1234', $ip)->assertOk();
        }
        // Eight guesses at the manager, a correct own sign-in after each one:
        // the manager's count was never cleared, so the fifth guess locks.
        $this->attempt('manager', '0000', $ip)->assertUnauthorized();
        $this->attempt('manager', '9876')->assertStatus(429);
    }

    public function test_the_usernames_own_correct_sign_in_clears_its_count(): void
    {
        $this->failTimes('manager', 4);
        $this->attempt('manager', '9876')->assertOk();

        $this->failTimes('manager', 4);
        $this->attempt('manager', '9876')->assertOk();
    }

    public function test_an_unknown_username_is_counted_like_a_known_one(): void
    {
        $this->failTimes('ghost', 5);
        $this->attempt('ghost', '1234')->assertStatus(429)->assertJsonPath('code', 'TOO_MANY_ATTEMPTS');
    }

    public function test_usernames_are_counted_without_regard_to_case_or_spaces(): void
    {
        $this->failTimes('Manager', 2);
        $this->failTimes(' manager ', 3);
        $this->attempt('manager', '9876')->assertStatus(429);
    }

    public function test_each_lockout_in_a_row_waits_twice_as_long_up_to_fifteen_minutes(): void
    {
        $expected = [60, 120, 240, 480, 900, 900];

        foreach ($expected as $wait) {
            $this->failTimes('manager', 5);
            $this->assertSame($wait, $this->attempt('manager', '9876')->assertStatus(429)->json('retry_after'));

            $this->travel($wait - 1)->seconds();
            $this->attempt('manager', '9876')->assertStatus(429);
            $this->travel(1)->seconds();
        }

        // The door opens after the last wait, and a correct sign-in clears the run.
        $this->attempt('manager', '9876')->assertOk();
        $this->failTimes('manager', 5);
        $this->assertSame(60, $this->attempt('manager', '9876')->assertStatus(429)->json('retry_after'));
    }

    public function test_a_right_pin_without_pos_operate_gets_the_wrong_pin_answer(): void
    {
        $this->staff('nobody', '4321', operate: false);

        $right = $this->attempt('nobody', '4321')->assertUnauthorized();
        $wrong = $this->attempt('nobody', '0000')->assertUnauthorized();

        $this->assertSame($wrong->json(), $right->json());
        $this->assertSame(['code' => 'PIN_WRONG'], array_intersect_key($right->json(), ['code' => 1]));
        $this->assertArrayNotHasKey('reason', $right->json());
        $this->assertSame(0, PosWaiterDevice::count());
    }

    public function test_a_right_pin_without_pos_operate_counts_as_a_failure(): void
    {
        $this->staff('nobody', '4321', operate: false);

        for ($i = 0; $i < 5; $i++) {
            $this->attempt('nobody', '4321')->assertUnauthorized();
        }
        $this->attempt('nobody', '4321')->assertStatus(429);
    }

    public function test_one_device_is_still_locked_by_its_own_failures(): void
    {
        $ip = '10.8.8.8';
        foreach (['a', 'b', 'c', 'd', 'e'] as $name) {
            $this->attempt($name, '0000', $ip)->assertUnauthorized();
        }
        $this->attempt('amer', '1234', $ip)->assertStatus(429);
        // Another address is not affected.
        $this->attempt('amer', '1234')->assertOk();
    }

    public function test_a_successful_sign_in_keeps_its_answer(): void
    {
        $res = $this->attempt('amer', '1234')->assertOk();

        $this->assertSame(['session', 'staff', 'device_token'], array_keys($res->json()));
        $this->assertSame(['id', 'name', 'capabilities'], array_keys($res->json('staff')));
    }

    public function test_another_restaurants_lockout_does_not_reach_this_one(): void
    {
        $other = Restaurant::factory()->create(['slug' => 'beta', 'currency' => 'EGP']);
        $other->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        for ($i = 0; $i < 5; $i++) {
            $this->withServerVariables(['REMOTE_ADDR' => '10.7.0.'.$i])
                ->postJson('/api/pos/waiter/beta/v1/sign-in', ['username' => 'manager', 'pin' => '0000'])
                ->assertUnauthorized();
        }

        $this->attempt('manager', '9876')->assertOk();
    }
}
