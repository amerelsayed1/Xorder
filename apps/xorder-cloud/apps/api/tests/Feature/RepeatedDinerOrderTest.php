<?php

namespace Tests\Feature;

use App\Models\Customer;
use App\Models\Notification;
use App\Models\Order;
use App\Models\OrderRound;
use App\Models\Restaurant;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;
use Tests\TestCase;

/** XORD-155: a diner's order sent again after a lost answer is one order. */
class RepeatedDinerOrderTest extends TestCase
{
    use BuildsDinerOrders;
    use RefreshDatabase;

    private Restaurant $restaurant;

    private array $basket;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->withOrdering()->create(['slug' => 'demo']);
        $this->basket = [
            'items' => $this->dinerItems([['name' => 'Latte', 'qty' => 1, 'line_total' => 50]], $this->restaurant),
            'customer_name' => 'Amer', 'customer_phone' => '+201234567890',
            'order_type' => 'pickup', 'client_key' => (string) Str::uuid(),
        ];
    }

    private function send(array $over = [], string $slug = 'demo')
    {
        return $this->postJson("/api/public/restaurants/$slug/orders", $over + $this->basket);
    }

    private function orders(): int
    {
        return Order::withoutGlobalScopes()->count();
    }

    public function test_the_same_basket_twice_is_one_order_and_one_alert(): void
    {
        $first = $this->send()->assertCreated();
        $alerts = Notification::withoutGlobalScopes()->count();
        // One test app serves both requests: drop what the first one already ran.
        (fn () => $this->terminatingCallbacks = [])->call($this->app);

        $this->send()->assertOk()->assertExactJson($first->json());

        $this->assertSame(1, $this->orders());
        $this->assertSame(1, OrderRound::withoutGlobalScopes()->count());
        $this->assertSame($alerts, Notification::withoutGlobalScopes()->count());
    }

    public function test_language_names_and_shown_prices_do_not_make_it_another_basket(): void
    {
        $this->send(['lang' => 'ar', 'total' => 50])->assertCreated();
        $this->send(['lang' => 'en', 'total' => 60, 'client_key' => strtoupper($this->basket['client_key'])])->assertOk();

        $this->assertSame(1, $this->orders());
    }

    public function test_a_basket_changed_after_it_was_sent_is_told_so_and_not_ordered(): void
    {
        $code = $this->send()->assertCreated()->json('data.code');
        $more = $this->basket['items'];
        $more[0]['qty'] = 3;

        foreach ([['items' => $more], ['note' => 'No sugar'], ['order_type' => 'delivery', 'customer_address' => '12 Nile St']] as $change) {
            $res = $this->send($change)->assertStatus(409)->assertJsonPath('data.code', $code);
            $this->assertStringContainsString($code, $res->json('message'));
        }
        $this->assertSame(1, $this->orders());

        $this->withHeader('X-Locale', 'ar');
        $this->assertStringContainsString('وصل إلى المطعم', $this->send(['items' => $more])->json('message'));

        $this->send(['items' => $more, 'client_key' => (string) Str::uuid()])->assertCreated();
        $this->assertSame(2, $this->orders());
    }

    public function test_the_first_order_is_confirmed_even_after_ordering_was_paused(): void
    {
        $first = $this->send()->assertCreated();
        $this->restaurant->forceFill(['accepts_orders' => false])->save();

        $this->send()->assertOk()->assertJsonPath('data.id', $first->json('data.id'));
        $this->send(['client_key' => (string) Str::uuid()])->assertStatus(422);
    }

    public function test_a_refused_order_does_not_use_up_its_key(): void
    {
        $this->restaurant->forceFill(['accepts_orders' => false])->save();
        $this->send()->assertStatus(422);
        $this->restaurant->forceFill(['accepts_orders' => true])->save();

        $this->send()->assertCreated();
    }

    public function test_a_key_means_nothing_at_another_restaurant(): void
    {
        $other = Restaurant::factory()->withOrdering()->create(['slug' => 'other']);
        $this->send()->assertCreated();

        $this->send(['items' => $this->dinerItems([['name' => 'Tea', 'qty' => 1, 'line_total' => 20]], $other)], 'other')->assertCreated();
        $this->assertSame(1, Order::withoutGlobalScopes()->where('restaurant_id', $other->id)->count());
    }

    /** Both requests pass the first look; the database lets one in. */
    public function test_two_at_the_same_moment_are_one_order(): void
    {
        $winner = null;
        // Saved after the first look and before the order's own transaction.
        Customer::created(function () use (&$winner) {
            if ($winner === null) {
                $winner = false; // the inner request must not start another
                $winner = $this->send()->assertCreated()->json('data.id');
            }
        });

        $this->send()->assertOk()->assertJsonPath('data.id', $winner);
        $this->assertSame(1, $this->orders());
        $this->assertSame(1, OrderRound::withoutGlobalScopes()->count());
    }

    public function test_an_older_menu_without_a_key_works_as_before(): void
    {
        $this->send(['client_key' => null])->assertCreated();
        $this->send(['client_key' => null])->assertCreated();
        $this->assertSame(2, $this->orders());

        $this->send(['client_key' => 'not-a-uuid'])->assertStatus(422);
    }
}
