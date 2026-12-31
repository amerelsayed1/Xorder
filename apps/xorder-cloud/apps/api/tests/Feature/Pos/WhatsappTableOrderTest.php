<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\OrderPayment;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;

/**
 * XORD-119, owner decision (b) of 2026-12-14: in WhatsApp ordering mode a
 * table-QR order waits PENDING for staff, linked to the table and its visit;
 * accepting it puts it on the table's bill exactly as a system-mode QR round
 * would be; the table cannot be settled while one is still waiting.
 */
class WhatsappTableOrderTest extends PosTestCase
{
    use BuildsDinerOrders;

    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    private MenuSession $session;

    protected function setUp(): void
    {
        parent::setUp();

        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::WHATSAPP, 'status' => RestaurantStatus::ACTIVE])->save();
        foreach (['table_management', 'whatsapp_ordering', 'qr_menu', 'dine_in'] as $key) {
            $this->restaurant->features()->updateOrCreate(['feature_key' => $key], ['is_enabled' => true]);
        }

        $this->table = $this->makeTable($this->restaurant, $this->branch);
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
        $this->session = $this->sessionAt($this->restaurant, $this->table);
    }

    private function makeTable(Restaurant $r, Branch $branch): DiningTable
    {
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $r->id;
        $area->save();
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => 'T2', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $r->id;
        $t->branch_id = $branch->id;
        $t->save();

        return $t;
    }

    private function sessionAt(Restaurant $r, DiningTable $table): MenuSession
    {
        $session = new MenuSession([
            'branch_id' => $table->branch_id, 'dining_area_id' => $table->dining_area_id,
            'table_id' => $table->id, 'language' => 'en', 'session_token' => Str::random(40),
            'started_at' => now(), 'last_activity_at' => now(), 'expires_at' => now()->addHours(4),
        ]);
        $session->restaurant_id = $r->id;
        $session->save();

        return $session;
    }

    /** A diner at the table orders [$amount] through the QR menu, in WhatsApp mode. */
    private function waOrder(float $amount, ?MenuSession $session = null): int
    {
        return $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders", [
            'items' => $this->dinerItems([['name' => 'Cake', 'qty' => 1, 'line_total' => $amount]], $this->restaurant),
            'total' => $amount,
            'customer_name' => 'Guest',
            'customer_phone' => '+201234567890',
            'session_token' => ($session ?? $this->session)->session_token,
        ])->assertCreated()->json('data.id');
    }

    private function openShift(): void
    {
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id, 'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function sendCoffee(int $qty = 2): array
    {
        $this->openShift();

        return $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => $qty],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk()->json();
    }

    private function check(): array
    {
        return $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()->json();
    }

    private function settle(int $version, int $amount)
    {
        return $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $version, 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $amount]],
        ], $this->h);
    }

    private function accept(int $id, ?User $as = null)
    {
        return $this->actingAs($as ?? $this->owner)->postJson("/api/dashboard/orders/{$id}/accept");
    }

    private function visit(): TableVisit
    {
        return TableVisit::where('table_id', $this->table->id)->latest('id')->firstOrFail();
    }

    public function test_a_pending_table_order_is_linked_to_the_table_and_visit_while_it_waits(): void
    {
        $bill = $this->sendCoffee();
        $id = $this->waOrder(19);

        $pending = Order::findOrFail($id);
        $this->assertSame('PENDING', $pending->status->value);
        $this->assertSame($this->table->id, $pending->table_id);
        $this->assertSame($this->visit()->id, $pending->table_visit_id);
        $this->assertSame($this->session->id, $pending->menu_session_id);
        $this->assertSame('dine_in', $pending->order_type);

        // It waits beside the bill, never on it: the check and its version are unchanged.
        $this->assertSame(1, Order::where('status', 'NEW')->count());
        $this->assertNotSame($id, Order::where('status', 'NEW')->sole()->id);
        $check = $this->check();
        $this->assertSame($bill['total_minor'], $check['total_minor']);
        $this->assertSame($bill['version'], $check['version']);
    }

    /** XORD-155: also after staff put the order on the table's bill in between. */
    public function test_a_whatsapp_order_sent_twice_waits_once_and_lands_on_the_bill_once(): void
    {
        $this->sendCoffee();
        $body = [
            'items' => $this->dinerItems([['name' => 'Cake', 'qty' => 1, 'line_total' => 30]], $this->restaurant),
            'customer_phone' => '+201234567890', 'session_token' => $this->session->session_token, 'client_key' => (string) Str::uuid(),
        ];
        $url = "/api/public/restaurants/{$this->restaurant->slug}/orders";

        $id = $this->postJson($url, $body)->assertCreated()->json('data.id');
        $this->postJson($url, $body)->assertOk()->assertJsonPath('data.id', $id);
        $this->accept($id)->assertOk();
        $bill = $this->check();
        $this->postJson($url, $body)->assertOk();

        $this->assertSame(5000, $bill['subtotal_minor']);
        $this->assertSame($bill, $this->check());
        $this->assertSame(0, Order::where('status', 'PENDING')->count());
    }

    public function test_settle_is_refused_while_an_order_on_the_visit_is_pending(): void
    {
        $bill = $this->sendCoffee();
        $this->waOrder(19);

        $this->settle($bill['version'], $bill['total_minor'])
            ->assertStatus(422)->assertJsonPath('code', 'REFUSED')
            ->assertJsonPath('reason', 'pending_orders')->assertJsonPath('pending_orders', 1);

        $this->assertSame(0, OrderPayment::count());
        $this->assertSame('OPEN', $this->visit()->status->value);
    }

    public function test_a_visit_with_only_a_pending_order_is_refused_for_the_pending_order(): void
    {
        $this->openShift();
        $this->waOrder(19);
        $check = $this->check();

        $this->settle($check['version'], 1900)->assertStatus(422)->assertJsonPath('reason', 'pending_orders');
    }

    public function test_the_dashboard_cannot_close_a_table_as_paid_while_an_order_is_pending(): void
    {
        $this->sendCoffee();
        $this->waOrder(19);

        $this->actingAs($this->owner)->postJson("/api/dashboard/tables/{$this->table->id}/visit/finish", [
            'status' => 'CLOSED', 'visit_id' => $this->visit()->id, 'check_version' => $this->visit()->check_version,
        ])->assertStatus(422)->assertJsonPath('reason', 'pending_orders');
        $this->assertSame('OPEN', $this->visit()->status->value);
    }

    public function test_accepting_joins_the_tables_open_bill_and_the_table_settles_with_it(): void
    {
        $bill = $this->sendCoffee();
        $billId = Order::where('status', 'NEW')->sole()->id;
        $id = $this->waOrder(19);

        $this->accept($id)->assertOk();

        // One open bill on the visit, now holding both rounds.
        $open = Order::where('status', 'NEW')->sole();
        $this->assertSame($billId, $open->id);
        $this->assertSame([1, 2], $open->rounds()->pluck('sequence')->all());
        $this->assertSame(2, $open->orderItems()->count());

        $shell = Order::findOrFail($id);
        $this->assertSame($billId, $shell->mergedIntoOrderId());
        $this->assertSame(0, $shell->orderItems()->count());
        $this->assertSame([], $shell->items);
        $this->assertSame(0.0, (float) $shell->total);
        $this->assertNull($shell->cancelled_at, 'nobody rejected it');

        $check = $this->check();
        $this->assertSame($bill['total_minor'] + 1900, $check['total_minor']);
        $this->assertNotSame($bill['version'], $check['version'], 'accepting changes the check');

        // The till holding the older check is told before it takes money.
        $this->settle($bill['version'], $bill['total_minor'])->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');
        $this->settle($check['version'], $check['total_minor'])->assertCreated();

        $this->assertSame('COMPLETED', $open->refresh()->status->value);
        $this->assertSame($check['total_minor'], (int) $open->payments()->sum('amount_minor'));
        $this->assertSame('CLOSED', $this->visit()->status->value);
    }

    public function test_accepting_with_no_bill_yet_makes_it_the_tables_bill(): void
    {
        $this->openShift();
        $id = $this->waOrder(19);

        $this->accept($id)->assertOk()->assertJsonPath('data.status', 'NEW');

        $check = $this->check();
        $this->assertSame(1900, $check['total_minor']);
        $this->settle($check['version'], 1900)->assertCreated();
        $this->assertSame('COMPLETED', Order::findOrFail($id)->status->value);
    }

    public function test_accepting_onto_a_bill_counts_one_order_like_a_system_mode_round(): void
    {
        $this->sendCoffee();
        $id = $this->waOrder(19);

        $this->accept($id)->assertOk()
            ->assertJsonPath('data.id', $id)
            ->assertJsonPath('data.merged_into_order_id', Order::where('status', 'NEW')->sole()->id);

        // One table bill is one order on every count, as a system-mode QR
        // round on the same bill would be: never a second, zero-value one.
        $this->actingAs($this->owner)->getJson('/api/dashboard/stats')
            ->assertOk()->assertJsonPath('data.orders_today', 0)->assertJsonPath('data.new_orders', 1);
        // The bill was opened on the till (source waiter), so since
        // dashboard-pos-orders it is listed on the POS orders page, and the
        // Orders page's badge, which points there, does not count it.
        $this->actingAs($this->owner)->getJson('/api/dashboard/orders/new-count')
            ->assertJsonPath('data.new_orders', 0)->assertJsonPath('data.pending_orders', 0);
        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders')
            ->assertOk()->assertJsonPath('data.0.id', Order::where('status', 'NEW')->sole()->id);

        // The emptied order cannot be moved on by the generic status route either.
        $this->actingAs($this->owner)->patchJson("/api/dashboard/orders/{$id}/status", ['status' => 'COMPLETED'])
            ->assertStatus(422);

        $check = $this->check();
        $this->settle($check['version'], $check['total_minor'])->assertCreated();
        $this->assertSame(1, Order::where('status', 'COMPLETED')->count());
        $this->assertSame((float) $check['total_minor'] / 100, (float) Order::where('status', 'COMPLETED')->sum('total'));
        // Paid, it is one sale (only completed orders are; owner, 2026-12-29).
        $this->actingAs($this->owner)->getJson('/api/dashboard/stats')
            ->assertOk()->assertJsonPath('data.orders_today', 1)->assertJsonPath('data.new_orders', 0);
    }

    public function test_a_retried_accept_is_idempotent_and_the_round_lands_once(): void
    {
        $this->sendCoffee();
        $id = $this->waOrder(19);

        $this->accept($id)->assertOk();
        $version = $this->check()['version'];
        $this->accept($id)->assertOk();

        $open = Order::where('status', 'NEW')->sole();
        $this->assertSame(2, $open->rounds()->count());
        $this->assertSame(2, $open->orderItems()->count());
        $this->assertSame($version, $this->check()['version']);

        // Accepted is decided: it cannot be rejected afterwards.
        $this->actingAs($this->owner)->postJson("/api/dashboard/orders/{$id}/reject")->assertStatus(422)
            ->assertJsonPath('message', __('xorder.messages.order_joined_bill_elsewhere'));
        $this->assertSame(2, $open->rounds()->count());
    }

    public function test_the_diners_status_follows_the_bill_it_joined(): void
    {
        $this->sendCoffee();
        $id = $this->waOrder(19);
        $this->accept($id)->assertOk();

        $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$id}/status")
            ->assertOk()->assertJsonPath('data.status', 'NEW');

        $check = $this->check();
        $this->settle($check['version'], $check['total_minor'])->assertCreated();
        $this->getJson("/api/public/restaurants/{$this->restaurant->slug}/orders/{$id}/status")
            ->assertOk()->assertJsonPath('data.status', 'COMPLETED');
    }

    public function test_rejecting_a_pending_table_order_leaves_the_bill_untouched(): void
    {
        $bill = $this->sendCoffee();
        $id = $this->waOrder(19);

        $this->actingAs($this->owner)->postJson("/api/dashboard/orders/{$id}/reject", ['reason' => 'Out of cake'])
            ->assertOk()->assertJsonPath('data.status', 'CANCELLED');

        $check = $this->check();
        $this->assertSame($bill['total_minor'], $check['total_minor']);
        $this->assertSame($bill['version'], $check['version']);
        $this->assertSame(1, Order::where('status', 'NEW')->sole()->rounds()->count());

        $this->settle($check['version'], $check['total_minor'])->assertCreated();
    }

    public function test_accepting_after_the_table_was_closed_is_refused_and_it_can_still_be_rejected(): void
    {
        $bill = $this->sendCoffee();
        $id = $this->waOrder(19);

        $this->postJson("/api/pos/tables/{$this->table->id}/void", [
            'client_op_id' => (string) Str::uuid(), 'base_version' => $bill['version'],
            'acting_user_id' => $this->owner->id, 'reason' => 'guest left',
        ], $this->h)->assertOk();

        $this->accept($id)->assertStatus(422);
        $this->assertSame('PENDING', Order::findOrFail($id)->status->value);
        $this->assertSame(0, Order::where('status', 'NEW')->count());

        $this->actingAs($this->owner)->postJson("/api/dashboard/orders/{$id}/reject")->assertOk();
    }

    public function test_a_whatsapp_order_never_lands_on_another_tables_bill_and_another_tenant_gets_404(): void
    {
        $this->sendCoffee();
        $id = $this->waOrder(19);

        $other = Restaurant::factory()->create();
        $stranger = User::factory()->restaurantAdmin($other->id)->create();

        $this->accept($id, $stranger)->assertNotFound();
        $this->actingAs($stranger)->postJson("/api/dashboard/orders/{$id}/reject")->assertNotFound();
        $this->assertSame('PENDING', Order::withoutGlobalScopes()->findOrFail($id)->status->value);
        $bill = Order::withoutGlobalScopes()->where('status', 'NEW')->sole();
        $this->assertDatabaseCount('order_rounds', 2); // the bill's round and the pending order's own
        $this->assertSame(1, DB::table('order_rounds')->where('order_id', $bill->id)->count());
    }
}
