<?php

namespace Tests\Feature\Pos;

use Illuminate\Support\Facades\RateLimiter;

/**
 * XORD-082 — a bare `throttle:N,1` keys on the client IP alone, so every such
 * route shares ONE counter per address whatever its own limit. A venue's tills,
 * waiters' phones and diners sit behind one router: a till polling at its
 * 240/min allowance used up the waiter sign-in's 30/min, and diners reading the
 * menu used up the guest-order 20/min. Each group now has its own bucket.
 */
class RateLimitBucketsTest extends PosTestCase
{
    protected function setUp(): void
    {
        parent::setUp();
        RateLimiter::clear('waiter-signin');
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);
    }

    public function test_a_tills_polling_does_not_lock_waiter_sign_in_out(): void
    {
        $headers = $this->deviceHeaders($this->claimTerminal()['token']);

        // Thirty till requests from the venue's one address: well inside the
        // till's own 240/min, and the whole of the sign-in's 30/min.
        for ($i = 0; $i < 30; $i++) {
            $this->getJson('/api/pos/shifts/current', $headers);
        }

        $status = $this->postJson("/api/pos/waiter/{$this->restaurant->slug}/v1/sign-in", [
            'username' => 'nobody', 'pin' => '0000', 'device_name' => 'Phone A',
        ])->status();

        $this->assertNotSame(429, $status, 'Waiter sign-in was throttled by the till\'s traffic.');
    }

    public function test_diners_reading_the_menu_do_not_use_up_the_order_limit(): void
    {
        $slug = $this->restaurant->slug;

        for ($i = 0; $i < 20; $i++) {
            $this->getJson("/api/public/restaurants/{$slug}/menu");
        }

        $status = $this->postJson("/api/public/restaurants/{$slug}/orders", [])->status();

        $this->assertNotSame(429, $status, 'A guest order was throttled by other diners reading the menu.');
    }

    public function test_each_group_still_has_its_own_limit(): void
    {
        $slug = $this->restaurant->slug;

        // The sign-in's 30/min still holds on its own.
        for ($i = 0; $i < 30; $i++) {
            $this->getJson("/api/pos/waiter/{$slug}/v1/hello");
        }
        $this->getJson("/api/pos/waiter/{$slug}/v1/hello")->assertOk();

        $last = null;
        for ($i = 0; $i < 31; $i++) {
            $last = $this->postJson("/api/pos/waiter/{$slug}/v1/sign-in", [
                'username' => 'nobody'.$i, 'pin' => '0000', 'device_name' => 'Phone A',
            ]);
        }
        $last->assertStatus(429);
    }
}
