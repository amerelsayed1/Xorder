<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\PosTerminal;
use App\Models\Restaurant;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Str;

/**
 * Guest paging per till (docs/features/guest-paging-per-terminal), Stage 1: each
 * till's own counter QR lists that till's paid orders of the last few minutes;
 * the guest taps theirs. Real till sales, so orders carry the till, status and
 * received time the platform really stores.
 */
class TerminalPagerTest extends PosTestCase
{
    private MenuItem $burger;

    private TenderType $cash;

    /** @var array{token: string, terminal: PosTerminal} */
    private array $till;

    protected function setUp(): void
    {
        parent::setUp();

        $this->restaurant->features()->create(['feature_key' => 'guest_paging', 'is_enabled' => true]);
        $this->restaurant->forceFill(['slug' => 'demo'])->save();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $this->burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id,
            'price' => 100.00, 'discounted_price' => null,
        ]);

        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->till = $this->claimTerminal();
    }

    /** A till sale on the given till (default: the first one), paid in full unless told otherwise. */
    private function sell(array $overrides = [], ?string $deviceToken = null, int $paidMinor = 10000): Order
    {
        $res = $this->postJson('/api/pos/orders', array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Classic Burger']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $paidMinor]],
        ], $overrides), $this->deviceHeaders($deviceToken ?? $this->till['token']))->assertCreated();

        return Order::withoutGlobalScopes()->findOrFail($res->json('data.id'));
    }

    private function qrToken(?PosTerminal $terminal = null): string
    {
        return PosTerminal::withoutGlobalScopes()->findOrFail(($terminal ?? $this->till['terminal'])->id)->pager_token;
    }

    private function list(?string $token = null, string $slug = 'demo')
    {
        $this->app['auth']->forgetGuards();

        return $this->getJson('/api/public/restaurants/'.$slug.'/pager/'.($token ?? $this->qrToken()));
    }

    private function confirm(int $orderId, ?string $token = null, string $slug = 'demo')
    {
        $this->app['auth']->forgetGuards();

        return $this->postJson('/api/public/restaurants/'.$slug.'/pager/'.($token ?? $this->qrToken()).'/confirm', ['order_id' => $orderId]);
    }

    private function tail(Order $order): string
    {
        return (string) (int) substr($order->invoice_number, -6);
    }

    // AC-1: newest first, at most three, numbers only.
    public function test_the_till_qr_lists_its_last_paid_orders_newest_first(): void
    {
        $orders = [];
        for ($i = 0; $i < 4; $i++) {
            $orders[] = $this->sell();
            $this->travel(5)->seconds();
        }

        $res = $this->list()->assertOk()
            ->assertJsonPath('data.terminal.name', 'Till 1')
            ->assertJsonCount(3, 'data.orders');

        $this->assertSame(
            [$orders[3]->id, $orders[2]->id, $orders[1]->id],
            array_column($res->json('data.orders'), 'id'),
        );
        $res->assertJsonPath('data.orders.0.ref', $this->tail($orders[3]));
        $res->assertJsonPath('data.orders.0.shift_ref', null);

        // BR-6: nothing beyond numbers.
        $this->assertSame(['id', 'ref', 'shift_ref'], array_keys($res->json('data.orders.0')));
        $this->assertStringNotContainsString('Burger', $res->getContent());
    }

    // AC-3: another till of the same branch is never offered.
    public function test_another_tills_orders_are_not_offered(): void
    {
        $other = $this->claimTerminal(['fingerprint' => 'sha256:second-device']);
        $mine = $this->sell();
        $theirs = $this->sell([], $other['token']);

        $ids = array_column($this->list()->assertOk()->json('data.orders'), 'id');
        $this->assertSame([$mine->id], $ids);

        $ids = array_column($this->list($this->qrToken($other['terminal']))->assertOk()->json('data.orders'), 'id');
        $this->assertSame([$theirs->id], $ids);

        $this->assertNotSame($this->qrToken(), $this->qrToken($other['terminal']));
    }

    // D6: the window counts from when the cloud received the sale, not the till's clock.
    public function test_the_window_follows_the_time_the_cloud_received_the_sale(): void
    {
        $old = $this->sell();
        Order::withoutGlobalScopes()->whereKey($old->id)->update(['received_at' => now()->subMinutes(11)]);

        // A till whose clock is an hour behind still pages.
        $wrongClock = $this->sell(['created_at' => now()->subHour()->toIso8601String()]);

        $ids = array_column($this->list()->assertOk()->json('data.orders'), 'id');
        $this->assertSame([$wrongClock->id], $ids);
    }

    // F3 / O6: only orders paid in full; never a dine-in order.
    public function test_part_paid_and_dine_in_orders_are_not_offered(): void
    {
        $this->sell([], null, 5000);
        $this->sell(['order_type' => 'dine_in']);
        $paid = $this->sell();

        $ids = array_column($this->list()->assertOk()->json('data.orders'), 'id');
        $this->assertSame([$paid->id], $ids);
    }

    // AC-5
    public function test_an_empty_till_lists_nothing(): void
    {
        $this->list()->assertOk()->assertJsonCount(0, 'data.orders');
    }

    // AC-4, BR-11, BR-13
    public function test_unknown_revoked_and_other_restaurants_tokens_are_not_found(): void
    {
        $this->sell();

        $this->list(Str::random(40))->assertNotFound();
        $this->list('short')->assertNotFound();

        $other = Restaurant::factory()->create(['slug' => 'other']);
        $other->features()->create(['feature_key' => 'guest_paging', 'is_enabled' => true]);
        // This restaurant's real token under another restaurant's host: nothing.
        $this->list(null, 'other')->assertNotFound();

        PosTerminal::withoutGlobalScopes()->whereKey($this->till['terminal']->id)
            ->update(['state' => PosTerminal::STATE_REVOKED]);
        $this->list()->assertNotFound();
    }

    // AC-2: the guest taps theirs; a second tap or a second phone gets the same token.
    public function test_confirming_links_the_phone_and_is_idempotent(): void
    {
        $order = $this->sell();

        $first = $this->confirm($order->id)->assertOk()->assertJsonPath('data.state', 'found')->json('data.tracking_token');
        $this->assertNotEmpty($first);

        $fresh = $order->fresh();
        $this->assertSame($first, $fresh->pickup_token);
        $this->assertSame('PREPARING', $fresh->pickup_status->value);
        $this->assertSame($this->tail($order), $fresh->pickup_display_ref);

        $this->confirm($order->id)->assertOk()->assertJsonPath('data.tracking_token', $first);

        // The tracking page opens with that token and shows the number.
        $this->getJson('/api/public/orders/track/'.$first)->assertOk()->assertJsonPath('data.ref', $this->tail($order));
    }

    // BR-4, BR-13: an order id alone is worth nothing.
    public function test_an_order_outside_the_tills_list_cannot_be_confirmed(): void
    {
        $other = $this->claimTerminal(['fingerprint' => 'sha256:second-device']);
        $theirs = $this->sell([], $other['token']);
        $this->confirm($theirs->id)->assertNotFound()->assertJsonPath('data.state', 'not_found');

        $old = $this->sell();
        Order::withoutGlobalScopes()->whereKey($old->id)->update(['received_at' => now()->subMinutes(30)]);
        $this->confirm($old->id)->assertNotFound();

        $partPaid = $this->sell([], null, 5000);
        $this->confirm($partPaid->id)->assertNotFound();

        $this->assertNull($theirs->fresh()->pickup_token);
        $this->assertNull($old->fresh()->pickup_token);

        $this->confirm(0)->assertUnprocessable();
    }

    // AC-11
    public function test_confirming_is_rate_limited(): void
    {
        for ($i = 0; $i < 120; $i++) {
            $this->confirm(999999)->assertNotFound();
        }
        $this->confirm(999999)->assertStatus(429);
    }

    // The feature switched off hides the page, as for the shared QR.
    public function test_without_guest_paging_the_page_is_closed(): void
    {
        $this->restaurant->features()->where('feature_key', 'guest_paging')->update(['is_enabled' => false]);

        $this->list()->assertForbidden();
    }

    // D7: every till gets its own token at creation, and the till's own API never sees it.
    public function test_each_till_gets_a_secret_token_the_till_api_never_returns(): void
    {
        $token = $this->qrToken();
        $this->assertSame(40, strlen($token));

        $this->assertStringNotContainsString($token, json_encode($this->till['response']));
        $this->assertStringNotContainsString('pager_token', json_encode($this->till['response']));

        $list = $this->actingAs($this->owner)->getJson('/api/dashboard/pos/terminals')->assertOk();
        $this->assertStringNotContainsString($token, $list->getContent());
    }

    // AC-9: the dashboard lists each active till with its own QR.
    public function test_the_owner_gets_one_counter_qr_per_active_till(): void
    {
        $second = $this->claimTerminal(['fingerprint' => 'sha256:second-device']);

        $res = $this->actingAs($this->owner)->getJson('/api/dashboard/pager-qr/terminals')->assertOk()
            ->assertJsonCount(2, 'data');

        $row = collect($res->json('data'))->firstWhere('id', $this->till['terminal']->id);
        $this->assertSame('Till 1', $row['name']);
        $this->assertSame($this->branch->id, $row['branch']['id']);
        $this->assertStringEndsWith('/p/'.$this->qrToken(), $row['join_url']);
        $this->assertStringContainsString('<svg', $row['svg']);

        $this->actingAs($this->owner)
            ->get('/api/dashboard/pager-qr/terminals/'.$second['terminal']->id.'/download')
            ->assertOk()->assertHeader('Content-Type', 'image/png');

        // A revoked till drops out of the list and cannot be downloaded.
        PosTerminal::withoutGlobalScopes()->whereKey($second['terminal']->id)
            ->update(['state' => PosTerminal::STATE_REVOKED]);
        $this->actingAs($this->owner)->getJson('/api/dashboard/pager-qr/terminals')->assertJsonCount(1, 'data');
        $this->actingAs($this->owner)
            ->get('/api/dashboard/pager-qr/terminals/'.$second['terminal']->id.'/download')
            ->assertNotFound();
    }

    // Tenant boundary: another restaurant's owner sees none of these tills.
    public function test_another_restaurant_never_sees_these_tills(): void
    {
        $other = Restaurant::factory()->create(['slug' => 'other']);
        $other->features()->create(['feature_key' => 'guest_paging', 'is_enabled' => true]);
        $otherOwner = User::factory()->restaurantAdmin($other->id)->create();

        $this->actingAs($otherOwner)->getJson('/api/dashboard/pager-qr/terminals')
            ->assertOk()->assertJsonCount(0, 'data');
        $this->actingAs($otherOwner)
            ->get('/api/dashboard/pager-qr/terminals/'.$this->till['terminal']->id.'/download')
            ->assertNotFound();
    }

    // The plan feature gates the dashboard endpoints.
    public function test_the_dashboard_list_needs_the_plan_feature(): void
    {
        $this->restaurant->features()->where('feature_key', 'guest_paging')->update(['is_enabled' => false]);

        // A fresh user: the one from setUp still holds the features it loaded.
        $owner = $this->owner->fresh();
        $this->actingAs($owner)->getJson('/api/dashboard/pager-qr/terminals')->assertForbidden();
        $this->actingAs($owner)->get('/api/dashboard/pager-qr/terminals/'.$this->till['terminal']->id.'/download')->assertForbidden();
    }
}
