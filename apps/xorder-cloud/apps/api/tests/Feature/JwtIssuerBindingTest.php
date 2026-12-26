<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Restaurant;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Support\Facades\RateLimiter;
use Firebase\JWT\JWT as FirebaseJwt;
use Tests\Feature\Pos\PosTestCase;

/**
 * XORD-086 — a login token is accepted only by the stack that issued it.
 * Tokens carry `iss` and `aud` bound to the configured app URL; a token signed
 * with the same secret by another stack (a local or staging stack holding the
 * production JWT_SECRET) is refused. Tokens with no `iss`/`aud` (minted before
 * this change) are accepted only while `jwt.accept_unbound_tokens` is on.
 */
class JwtIssuerBindingTest extends PosTestCase
{
    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        $this->admin = User::factory()->superAdmin()->create(['username' => 'superadmin']);
    }

    private function mint(array $claims): string
    {
        $now = time();

        return FirebaseJwt::encode(array_merge([
            'sub' => $this->admin->id, 'iat' => $now, 'nbf' => $now, 'exp' => $now + 3600, 'rid' => null,
        ], $claims), (string) config('jwt.secret'), (string) config('jwt.algo'));
    }

    private function me(string $token)
    {
        $this->app['auth']->forgetGuards();

        return $this->withHeaders(['Authorization' => "Bearer {$token}"])->getJson('/api/auth/me');
    }

    private function claims(string $token): array
    {
        return json_decode(base64_decode(strtr(explode('.', $token)[1], '-_', '+/')), true);
    }

    public function test_a_login_token_carries_this_stacks_issuer_and_audience_and_works(): void
    {
        $token = $this->postJson('/api/auth/login', ['username' => 'superadmin', 'password' => 'password'])
            ->assertOk()->json('token');

        $claims = $this->claims($token);
        $this->assertSame(config('app.url'), $claims['iss']);
        $this->assertSame(rtrim((string) config('app.url'), '/'), $claims['aud']);

        $this->me($token)->assertOk()->assertJsonPath('data.role', 'SUPER_ADMIN');

        // With the grace window closed a fresh login still works.
        config(['jwt.accept_unbound_tokens' => false]);
        $this->me($token)->assertOk();
    }

    public function test_a_token_re_issued_by_a_password_change_works_with_the_grace_window_closed(): void
    {
        config(['jwt.accept_unbound_tokens' => false]);
        $token = $this->postJson('/api/auth/login', ['username' => 'superadmin', 'password' => 'password'])
            ->assertOk()->json('token');

        $new = $this->withHeaders(['Authorization' => "Bearer {$token}"])
            ->postJson('/api/auth/change-password', [
                'current_password' => 'password', 'password' => 'N3w-passw0rd!x', 'password_confirmation' => 'N3w-passw0rd!x',
            ])->assertOk()->json('token');

        $this->me($new)->assertOk();
    }

    public function test_a_token_signed_with_the_right_secret_by_another_issuer_is_refused(): void
    {
        $here = rtrim((string) config('app.url'), '/');

        // A local stack (APP_URL http://localhost:8080) holding the same secret.
        $this->me($this->mint(['iss' => 'http://localhost:8080', 'aud' => $here]))->assertUnauthorized();
        // Exactly what the code before this change minted on that stack: iss only.
        $this->me($this->mint(['iss' => 'http://localhost:8080']))->assertUnauthorized();
        // Right issuer, but meant for another audience.
        $this->me($this->mint(['iss' => $here, 'aud' => 'https://staging.example.test']))->assertUnauthorized();
        $this->me($this->mint(['iss' => $here, 'aud' => ['https://staging.example.test']]))->assertUnauthorized();
        // A non-string issuer is not this one.
        $this->me($this->mint(['iss' => ['x'], 'aud' => $here]))->assertUnauthorized();

        // Control: the same token with this stack's claims is accepted.
        $this->me($this->mint(['iss' => $here, 'aud' => $here]))->assertOk();
        $this->me($this->mint(['iss' => $here.'/', 'aud' => [$here]]))->assertOk();
    }

    public function test_a_token_without_an_issuer_is_accepted_during_the_grace_window_and_refused_after(): void
    {
        $here = (string) config('app.url');
        $noIssuer = $this->mint([]);
        // A live production session today: iss = app.url, no aud.
        $legacy = $this->mint(['iss' => $here]);

        $this->assertTrue((bool) config('jwt.accept_unbound_tokens'), 'the grace window defaults to open');
        $this->me($noIssuer)->assertOk();
        $this->me($legacy)->assertOk();

        config(['jwt.accept_unbound_tokens' => false]);
        $this->me($noIssuer)->assertUnauthorized();
        $this->me($legacy)->assertUnauthorized();
    }

    public function test_device_waiter_and_diner_credentials_do_not_go_through_the_login_token_check(): void
    {
        // Grace closed AND this stack now names itself differently: nothing
        // below may depend on the login token's issuer.
        config(['jwt.accept_unbound_tokens' => false, 'app.url' => 'https://elsewhere.example.test']);
        RateLimiter::clear('waiter-signin');

        // POS device token (auth:pos-device).
        $device = $this->claimTerminal()['token'];
        $this->getJson('/api/pos/bootstrap', $this->deviceHeaders($device))->assertOk();

        // Waiter: PIN sign-in, then a call under the waiter session.
        $this->restaurant->forceFill(['slug' => 'binding'])->save();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);
        $pin = PosPin::make('1234');
        User::factory()->restaurantAdmin($this->restaurant->id)->create([
            'username' => 'waiter1', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash'],
        ]);
        $this->app['auth']->forgetGuards();
        $res = $this->postJson('/api/pos/waiter/binding/v1/sign-in', [
            'username' => 'waiter1', 'pin' => '1234', 'device_name' => 'Phone',
        ])->assertOk();
        $this->postJson('/api/pos/waiter/binding/v1/shift/start', [], [
            'Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session'),
        ])->assertOk();

        // Diner: an order on the public menu needs no token at all.
        $diner = Restaurant::factory()->withOrdering()->create(['slug' => 'binding-diner', 'currency' => 'EGP']);
        $category = Category::factory()->for($diner)->create();
        $item = MenuItem::factory()->for($diner)->for($category)->create(['price' => 10, 'is_available' => true]);
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/public/restaurants/binding-diner/menu')->assertOk();
        $this->postJson('/api/public/restaurants/binding-diner/orders', [
            'items' => [['kind' => 'item', 'menu_item_id' => $item->id, 'qty' => 1]],
            'customer_name' => 'Nour', 'customer_phone' => '+201234567890', 'lang' => 'en',
        ])->assertCreated();
    }
}
