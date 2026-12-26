<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TaxRule;
use App\Models\TenderType;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;

/**
 * Table-check discounts (amendment 2026-12-14 to POS-BE-034): the till sets
 * or clears a line and a bill discount on an open table check through the
 * `ops` batch; the platform prices them with PosPricingEngine, returns them on
 * the check, settles to the discounted total and closes a 0 table as a free bill.
 */
class PosTableDiscountTest extends PosTestCase
{
    use BuildsDinerOrders;

    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    private string $shiftKey;

    private string $auditDir;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $this->table = $this->makeTable($this->restaurant, $this->branch);
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id,
            'name_en' => 'Coffee', 'price' => '10.00', 'discounted_price' => null,
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);

        $this->auditDir = storage_path('framework/testing/table-discount-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->auditDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->auditDir);

        parent::tearDown();
    }

    // ------------------------------------------------------------ helpers

    private function makeTable(Restaurant $r, Branch $branch, string $label = '1'): DiningTable
    {
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $r->id;
        $area->save();
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => $label, 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $r->id;
        $t->branch_id = $branch->id;
        $t->save();

        return $t;
    }

    private function openShift(): void
    {
        $this->shiftKey = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $this->shiftKey, 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function ops(array $ops, int $base, ?User $as = null, ?int $table = null)
    {
        return $this->postJson('/api/pos/tables/'.($table ?? $this->table->id).'/ops', [
            'base_version' => $base, 'acting_user_id' => ($as ?? $this->owner)->id,
            'ops' => array_map(fn ($o) => ['client_op_id' => (string) Str::uuid()] + $o, $ops),
        ], $this->h);
    }

    /** Two coffees (2000) sent to the kitchen. */
    private function sendCoffee(int $qty = 2): array
    {
        $this->openShift();

        return $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => $qty], ['op' => 'send']], 0)
            ->assertOk()->json();
    }

    private function settle(int $version, array $extra = [])
    {
        return $this->postJson("/api/pos/tables/{$this->table->id}/settle", array_merge([
            'check_version' => $version, 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
        ], $extra), $this->h);
    }

    private function pay(int $amount): array
    {
        return ['payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $amount]]];
    }

    private function staffWith(array $caps): User
    {
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill(['restaurant_id' => $this->restaurant->id, 'capabilities' => TenantCapability::expand($caps), 'is_system' => false])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    /** @return list<array<string,mixed>> */
    private function auditEvents(string $action): array
    {
        $file = $this->auditDir.'/activity-'.now()->format('Y-m-d').'.log';
        if (! file_exists($file)) {
            return [];
        }

        return array_values(array_filter(
            array_map(fn ($l) => json_decode($l, true), array_filter(explode("\n", file_get_contents($file)))),
            fn ($e) => ($e['action'] ?? null) === $action,
        ));
    }

    // -------------------------------------------------------------- set/clear

    public function test_a_percent_line_discount_and_an_amount_bill_discount_are_priced_and_returned(): void
    {
        $check = $this->sendCoffee();
        $line = $check['lines'][0]['key'];

        $res = $this->ops([
            ['op' => 'line_discount', 'line' => $line, 'discount' => ['percent_bp' => 1000, 'reason' => 'Regular']],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 300]],
        ], $check['version'])->assertOk();

        $res->assertJsonPath('results.0.result', 'applied')
            ->assertJsonPath('subtotal_minor', 2000)
            ->assertJsonPath('discount_minor', 500)
            ->assertJsonPath('total_minor', 1500)
            ->assertJsonPath('lines.0.total_minor', 1800)
            ->assertJsonPath('lines.0.discount.percent_bp', 1000)
            ->assertJsonPath('lines.0.discount.amount_minor', null)
            ->assertJsonPath('lines.0.discount.reason', 'Regular')
            ->assertJsonPath('lines.0.discount.by_user_id', $this->owner->id)
            ->assertJsonPath('lines.0.discount.applied_minor', 200)
            ->assertJsonPath('order_discount.amount_minor', 300)
            ->assertJsonPath('order_discount.applied_minor', 300)
            ->assertJsonPath('version', $check['version'] + 1);

        // The stored bill follows at once (not only at settle).
        $order = Order::sole();
        $this->assertSame(1500, (int) $order->total_minor);
        $this->assertSame(500, (int) $order->discount_minor);
        $this->assertSame(1800, (int) OrderItem::sole()->line_total_minor);

        // The same check on a fresh read, and on the floor.
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()
            ->assertJsonPath('total_minor', 1500)->assertJsonPath('lines.0.discount.applied_minor', 200)
            ->assertJsonPath('order_discount.applied_minor', 300);
        $this->getJson('/api/pos/floor', $this->h)->assertOk()->assertJsonPath('tables.0.total_minor', 1500);
    }

    public function test_an_amount_line_discount_and_a_capped_percent_bill_discount(): void
    {
        $check = $this->sendCoffee();

        $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 500]],
            // 50% of 1500 is 750, held to its 400 ceiling.
            ['op' => 'order_discount', 'discount' => ['percent_bp' => 5000, 'max_minor' => 400]],
        ], $check['version'])->assertOk()
            ->assertJsonPath('lines.0.discount.amount_minor', 500)
            ->assertJsonPath('lines.0.discount.applied_minor', 500)
            ->assertJsonPath('order_discount.applied_minor', 400)
            ->assertJsonPath('discount_minor', 900)
            ->assertJsonPath('total_minor', 1100);
    }

    public function test_clearing_puts_the_bill_back(): void
    {
        $check = $this->sendCoffee();
        $line = $check['lines'][0]['key'];
        $set = $this->ops([
            ['op' => 'line_discount', 'line' => $line, 'discount' => ['amount_minor' => 500]],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 100]],
        ], $check['version'])->assertOk()->json();

        $cleared = $this->ops([
            ['op' => 'line_discount', 'line' => $line, 'discount' => null],
            ['op' => 'order_discount', 'discount' => null],
        ], $set['version'])->assertOk()->assertJsonPath('total_minor', 2000)->assertJsonPath('discount_minor', 0)->json();

        $this->assertArrayNotHasKey('discount', $cleared['lines'][0]);
        $this->assertArrayNotHasKey('order_discount', $cleared);
        $this->assertSame(2000, (int) OrderItem::sole()->line_total_minor);
        $this->assertSame(2000, (int) Order::sole()->total_minor);
        $this->assertCount(2, $this->auditEvents('pos_table.discount_set'));
        $this->assertCount(2, $this->auditEvents('pos_table.discount_cleared'));
    }

    public function test_no_line_or_bill_goes_below_zero(): void
    {
        $check = $this->sendCoffee();

        $zero = $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 999999]],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 5000]],
        ], $check['version'])->assertOk()
            ->assertJsonPath('lines.0.total_minor', 0)
            ->assertJsonPath('lines.0.discount.applied_minor', 2000)
            ->assertJsonPath('discount_minor', 2000)
            ->assertJsonPath('total_minor', 0)->json();

        // A bill discount that comes to 0 is dropped, as the till drops it,
        // so it does not come back when a later round raises the bill.
        $this->assertArrayNotHasKey('order_discount', $zero);
        $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            ['op' => 'send'],
        ], $zero['version'])->assertOk()->assertJsonPath('total_minor', 1000)->assertJsonMissingPath('order_discount');
    }

    public function test_the_tills_own_discount_details_are_stored_and_echoed_never_priced(): void
    {
        $check = $this->sendCoffee();
        $supervisor = $this->staffWith(['pos.operate', 'pos.discount']);

        $this->ops([['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => [
            'percent_bp' => 2000, 'name' => 'Happy hour', 'discount_id' => 7, 'reason_id' => 3,
            'approved_by_user_id' => $supervisor->id,
        ]]], $check['version'])->assertOk()
            ->assertJsonPath('lines.0.discount.name', 'Happy hour')
            ->assertJsonPath('lines.0.discount.discount_id', 7)
            ->assertJsonPath('lines.0.discount.reason_id', 3)
            ->assertJsonPath('lines.0.discount.approved_by_user_id', $supervisor->id)
            ->assertJsonPath('lines.0.discount.applied_minor', 400)
            ->assertJsonPath('total_minor', 1600);

        // Another restaurant's user is no approver here.
        $stranger = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();
        $this->ops([['op' => 'order_discount', 'discount' => ['amount_minor' => 100, 'approved_by_user_id' => $stranger->id]]], $check['version'] + 1)
            ->assertStatus(422)->assertJsonPath('reason', 'bad_discount');
    }

    public function test_a_diners_qr_round_on_a_discounted_table_is_settled_at_the_discounted_total(): void
    {
        $check = $this->sendCoffee();
        $set = $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 200]],
            ['op' => 'order_discount', 'discount' => ['percent_bp' => 1000]],
        ], $check['version'])->assertOk()->assertJsonPath('total_minor', 1620)->json();

        $this->dinerOrders(15.0);

        $now = $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()->json();
        // 10% of (2000 − 200 + 1500) = 330; bill 3300 − 330.
        $this->assertSame(330, $now['order_discount']['applied_minor']);
        $this->assertSame(2970, $now['total_minor']);
        $this->assertSame(200, $now['lines'][0]['discount']['applied_minor']);
        $this->assertArrayNotHasKey('discount', $now['lines'][1]);
        $this->assertGreaterThan($set['version'], $now['version']);

        $this->settle($now['version'], $this->pay(2970))->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 2970)
            ->assertJsonPath('data.totals.discount_minor', 530);

        $order = Order::sole();
        $items = OrderItem::where('order_id', $order->id)->orderBy('id')->get();
        $this->assertSame([1800, 1500], $items->pluck('line_total_minor')->map(fn ($v) => (int) $v)->all());
        // The legacy projection was rewritten too (it lines up by name here).
        $this->assertSame([18.0, 15.0], array_map(fn ($l) => (float) $l['line_total'], $order->items));
    }

    /** A diner at this table orders [$amount] through the QR menu (as PosTableChecksTest). */
    private function dinerOrders(float $amount): void
    {
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::SYSTEM, 'status' => RestaurantStatus::ACTIVE])->save();
        foreach (['system_ordering', 'qr_menu', 'dine_in'] as $key) {
            $this->restaurant->features()->updateOrCreate(['feature_key' => $key], ['is_enabled' => true]);
        }
        $session = new MenuSession([
            'branch_id' => $this->table->branch_id, 'dining_area_id' => $this->table->dining_area_id,
            'table_id' => $this->table->id, 'language' => 'en', 'session_token' => Str::random(40),
            'started_at' => now(), 'last_activity_at' => now(), 'expires_at' => now()->addHours(4),
        ]);
        $session->restaurant_id = $this->restaurant->id;
        $session->save();

        $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders", [
            'items' => $this->dinerItems([['name' => 'Cake', 'qty' => 1, 'line_total' => $amount]], $this->restaurant),
            'total' => $amount,
            'session_token' => $session->session_token,
        ])->assertCreated();
    }

    public function test_a_malformed_discount_is_refused_and_changes_nothing(): void
    {
        $check = $this->sendCoffee();
        $line = $check['lines'][0]['key'];

        foreach ([
            ['amount_minor' => 100, 'percent_bp' => 1000],   // both
            [],                                               // neither
            ['percent_bp' => 10001],
            ['amount_minor' => 0],
            ['amount_minor' => -5],
            ['amount_minor' => 1.5],
            ['amount_minor' => 100, 'max_minor' => 50],       // a ceiling on a fixed amount
            'ten percent',
        ] as $bad) {
            $this->ops([['op' => 'line_discount', 'line' => $line, 'discount' => $bad]], $check['version'])
                ->assertStatus(422)->assertJsonPath('reason', 'bad_discount');
        }
        $this->ops([['op' => 'order_discount']], $check['version'])->assertStatus(422)->assertJsonPath('reason', 'bad_discount');

        $this->assertSame($check['version'], (int) TableVisit::sole()->check_version);
        $this->assertSame(2000, (int) Order::sole()->total_minor);
    }

    public function test_a_bill_discount_needs_a_sent_round_but_works_after_send_in_one_batch(): void
    {
        $this->openShift();
        $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 100]],
        ], 0)->assertStatus(422)->assertJsonPath('reason', 'nothing_sent');

        $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            ['op' => 'send'],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 100]],
        ], 0)->assertOk()->assertJsonPath('total_minor', 900)->assertJsonPath('order_discount.applied_minor', 100);
    }

    // ------------------------------------------------- capability and tenancy

    public function test_the_acting_user_needs_pos_discount(): void
    {
        $check = $this->sendCoffee();
        $cashier = $this->staffWith(['pos.operate']);

        $this->ops([['op' => 'order_discount', 'discount' => ['amount_minor' => 100]]], $check['version'], $cashier)
            ->assertForbidden()
            ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
            ->assertJsonPath('details.capability', 'pos.discount');

        $this->assertSame($check['version'], (int) TableVisit::sole()->check_version);
        $this->assertSame(2000, (int) Order::sole()->total_minor);

        // The same cashier still works the table otherwise.
        $this->ops([['op' => 'guests', 'guests' => 2]], $check['version'], $cashier)->assertOk();

        $manager = $this->staffWith(['pos.operate', 'pos.discount']);
        $this->ops([['op' => 'order_discount', 'discount' => ['amount_minor' => 100]]], $check['version'] + 1, $manager)
            ->assertOk()->assertJsonPath('order_discount.by_user_id', $manager->id);
    }

    public function test_another_tenants_or_branchs_table_and_another_tables_line_are_404(): void
    {
        $check = $this->sendCoffee();

        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $foreign = $this->makeTable($other, $otherBranch);

        $this->ops([['op' => 'order_discount', 'discount' => ['amount_minor' => 100]]], 0, null, $foreign->id)->assertNotFound();

        // A line of the table next door is not on this check.
        $next = $this->makeTable($this->restaurant, $this->branch, '2');
        $there = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send']], 0, null, $next->id)
            ->assertOk()->json();
        $this->ops([['op' => 'line_discount', 'line' => $there['lines'][0]['key'], 'discount' => ['amount_minor' => 100]]], $check['version'])
            ->assertNotFound();
        $this->ops([['op' => 'line_discount', 'line' => 'snope', 'discount' => ['amount_minor' => 100]]], $check['version'])
            ->assertNotFound();

        $this->assertSame(1000, (int) Order::where('table_id', $next->id)->sole()->total_minor);
        $this->assertSame(2000, (int) Order::where('table_id', $this->table->id)->sole()->total_minor);
    }

    // -------------------------------------------- idempotency and versions

    public function test_a_replayed_discount_op_is_a_duplicate_and_audited_once(): void
    {
        $check = $this->sendCoffee();
        $body = ['base_version' => $check['version'], 'acting_user_id' => $this->owner->id, 'ops' => [
            ['client_op_id' => (string) Str::uuid(), 'op' => 'order_discount', 'discount' => ['percent_bp' => 1000]],
        ]];

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)->assertOk()
            ->assertJsonPath('results.0.result', 'applied')->assertJsonPath('total_minor', 1800);
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)->assertOk()
            ->assertJsonPath('results.0.result', 'duplicate')->assertJsonPath('total_minor', 1800)
            ->assertJsonPath('version', $check['version'] + 1);

        $events = $this->auditEvents('pos_table.discount_set');
        $this->assertCount(1, $events);
        $this->assertSame(1000, $events[0]['properties']['percent_bp']);
        $this->assertSame('order', $events[0]['properties']['scope']);
        $this->assertSame(1800, $events[0]['properties']['check_total_minor']);
    }

    public function test_a_stale_version_is_a_409_with_the_current_check(): void
    {
        $check = $this->sendCoffee();
        $this->ops([['op' => 'guests', 'guests' => 3]], $check['version'])->assertOk();

        $this->ops([['op' => 'order_discount', 'discount' => ['amount_minor' => 100]]], $check['version'])
            ->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED')
            ->assertJsonPath('check.total_minor', 2000);
        $this->assertSame(2000, (int) Order::sole()->total_minor);
    }

    // -------------------------------------- quantity changes and new rounds

    public function test_discounts_survive_a_new_round_the_percent_re_applies_and_a_fixed_amount_stays(): void
    {
        $check = $this->sendCoffee(); // 2000
        $set = $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 300]],
            ['op' => 'order_discount', 'discount' => ['percent_bp' => 1000]],
        ], $check['version'])->assertOk()
            ->assertJsonPath('order_discount.applied_minor', 170) // 10% of 1700
            ->assertJsonPath('total_minor', 1530)->json();

        // A second round of three coffees.
        $after = $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 3],
            ['op' => 'send'],
        ], $set['version'])->assertOk()->json();

        $this->assertSame(300, $after['lines'][0]['discount']['applied_minor']);
        $this->assertArrayNotHasKey('discount', $after['lines'][1]);
        // 10% of (5000 − 300) = 470, the bill 4700 − 470.
        $this->assertSame(470, $after['order_discount']['applied_minor']);
        $this->assertSame(4230, $after['total_minor']);
        $this->assertSame(4230, (int) Order::sole()->total_minor);
        $this->assertSame(770, (int) Order::sole()->discount_minor);
    }

    public function test_a_draft_line_discount_follows_its_quantity_and_moves_with_the_line_when_sent(): void
    {
        $this->openShift();
        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2]], 0)->assertOk()->json();
        $key = $draft['lines'][0]['key'];

        $pct = $this->ops([['op' => 'line_discount', 'line' => $key, 'discount' => ['percent_bp' => 5000]]], $draft['version'])
            ->assertOk()->assertJsonPath('lines.0.discount.applied_minor', 1000)->assertJsonPath('total_minor', 1000)->json();

        // The percent re-applies to the new quantity...
        $more = $this->ops([['op' => 'qty', 'line' => $key, 'delta' => 1]], $pct['version'])
            ->assertOk()->assertJsonPath('lines.0.discount.applied_minor', 1500)->assertJsonPath('total_minor', 1500)->json();

        // ...a fixed amount is capped at it.
        $fixed = $this->ops([
            ['op' => 'line_discount', 'line' => $key, 'discount' => ['amount_minor' => 2500]],
            ['op' => 'qty', 'line' => $key, 'delta' => -1],
        ], $more['version'])->assertOk()
            ->assertJsonPath('lines.0.discount.applied_minor', 2000)->assertJsonPath('total_minor', 0)->json();

        $back = $this->ops([['op' => 'qty', 'line' => $key, 'delta' => 1]], $fixed['version'])
            ->assertOk()->assertJsonPath('lines.0.discount.applied_minor', 2500)->assertJsonPath('total_minor', 500)->json();

        // Sent: the same discount, now on the sent line's key.
        $sent = $this->ops([['op' => 'send']], $back['version'])->assertOk()
            ->assertJsonPath('lines.0.stage', 'sent')
            ->assertJsonPath('lines.0.discount.amount_minor', 2500)
            ->assertJsonPath('lines.0.discount.applied_minor', 2500)
            ->assertJsonPath('total_minor', 500)->json();
        $this->assertStringStartsWith('s', $sent['lines'][0]['key']);
        $this->assertSame(500, (int) OrderItem::sole()->line_total_minor);
        $this->assertSame(500, (int) Order::sole()->total_minor);
    }

    public function test_removing_a_discounted_draft_line_takes_its_discount_with_it(): void
    {
        $this->openShift();
        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]], 0)->assertOk()->json();
        $key = $draft['lines'][0]['key'];
        $set = $this->ops([['op' => 'line_discount', 'line' => $key, 'discount' => ['amount_minor' => 300]]], $draft['version'])->assertOk()->json();

        $this->ops([['op' => 'remove', 'line' => $key], ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]], $set['version'])
            ->assertOk()->assertJsonPath('total_minor', 1000)->assertJsonPath('discount_minor', 0);
    }

    // ------------------------------------------------------------- settle

    public function test_settle_takes_the_discounted_total_and_keeps_the_discounts_on_record(): void
    {
        $check = $this->sendCoffee();
        $set = $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 200]],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 300]],
        ], $check['version'])->assertOk()->json();

        $this->settle($set['version'], $this->pay(2000))->assertStatus(422)
            ->assertJsonPath('reason', 'payment_total')->assertJsonPath('total_minor', 1500);

        $body = $this->settle($set['version'], $this->pay(1500))->assertCreated()->json('data');
        $this->assertSame(1500, $body['totals']['total_minor']);
        $this->assertSame(500, $body['totals']['discount_minor']);
        $this->assertSame(1800, $body['lines'][0]['line_total_minor']);
        $this->assertSame('PAID', $body['settlement_status']);

        $order = Order::sole();
        $this->assertSame('COMPLETED', $order->status->value);
        $this->assertSame('table_settle', $order->pos_meta['via']);
        $this->assertSame(300, $order->pos_meta['table_discounts']['order']['amount_minor']);
        $this->assertSame(18.0, (float) $order->items[0]['line_total']);
        $this->assertSame(TableVisitStatus::CLOSED, TableVisit::sole()->status);
    }

    public function test_a_table_discounted_to_zero_settles_as_a_free_bill_with_the_value_before_discounts(): void
    {
        $vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
        $vat->restaurant_id = $this->restaurant->id;
        $vat->save();

        $check = $this->sendCoffee();
        $this->assertSame(2280, $check['total_minor']);

        $zero = $this->ops([['op' => 'order_discount', 'discount' => ['percent_bp' => 10000, 'reason' => 'Complaint']]], $check['version'])
            ->assertOk()->assertJsonPath('total_minor', 0)->assertJsonPath('order_discount.applied_minor', 2000)->json();

        $freeBill = ['free_bill' => [
            'approved_by_user_id' => $this->owner->id, 'reason_code' => 'COMP_COMPLAINT',
            'recipient' => ['kind' => 'customer', 'name' => 'Mona', 'phone' => '01000000000'],
        ]];
        $body = $this->settle($zero['version'], $freeBill + ['payments' => []])->assertCreated()->json('data');

        $this->assertSame(0, $body['totals']['total_minor']);
        $this->assertSame('PAID', $body['settlement_status']);
        // The bill before discounts: 2000 + 14% VAT.
        $this->assertSame(2280, $body['free_bill']['value_given_minor']);
        $this->assertSame('COMPLETED', Order::sole()->status->value);
    }

    // --------------------------------------------------------------- waiter

    public function test_the_waiter_wire_cannot_discount_but_reads_the_discounts_and_works_as_before(): void
    {
        RateLimiter::clear('waiter-signin');
        $pin = PosPin::make('1234');
        $this->owner->forceFill(['username' => 'boss', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash']])->save();
        $url = fn (string $p) => "/api/pos/waiter/{$this->restaurant->slug}/v1/{$p}";

        $res = $this->postJson($url('sign-in'), ['username' => 'boss', 'pin' => '1234', 'device_name' => 'Phone'])->assertOk();
        $wh = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($url('shift/start'), [], $wh)->assertOk();

        // An undiscounted check carries no discount keys (byte-for-byte as before).
        $plain = $this->postJson($url("tables/{$this->table->id}/ops"), ['ops' => [
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2], ['op' => 'send'],
        ]], $wh)->assertOk()->json();
        $this->assertArrayNotHasKey('order_discount', $plain);
        $this->assertArrayNotHasKey('discount', $plain['lines'][0]);
        $this->assertSame(2000, $plain['total_minor']);

        // The waiter (even an owner) cannot send a discount op: unknown op, as before.
        $this->postJson($url("tables/{$this->table->id}/ops"), ['version' => $plain['version'], 'ops' => [
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 100]],
        ]], $wh)->assertStatus(400)->assertJsonPath('code', 'BAD_REQUEST');

        // The till discounts; the waiter sees it and keeps adding rounds.
        $this->openShift();
        $this->ops([['op' => 'order_discount', 'discount' => ['percent_bp' => 1000]]], $plain['version'])->assertOk();

        $seen = $this->getJson($url("tables/{$this->table->id}/check"), $wh)->assertOk()
            ->assertJsonPath('total_minor', 1800)->assertJsonPath('order_discount.applied_minor', 200)->json();
        $this->postJson($url("tables/{$this->table->id}/ops"), ['version' => $seen['version'], 'ops' => [
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send'],
        ]], $wh)->assertOk()->assertJsonPath('total_minor', 2700)->assertJsonPath('order_discount.applied_minor', 300);
    }

    // -------------------------------------------------------------- reports

    public function test_a_discounted_table_counts_in_reports_as_the_same_counter_sale_does(): void
    {
        $this->restaurant->features()->create(['feature_key' => 'product_analytics', 'is_enabled' => true]);

        $check = $this->sendCoffee();
        $set = $this->ops([
            ['op' => 'line_discount', 'line' => $check['lines'][0]['key'], 'discount' => ['amount_minor' => 200]],
            ['op' => 'order_discount', 'discount' => ['amount_minor' => 300]],
        ], $check['version'])->assertOk()->json();
        $this->settle($set['version'], $this->pay(1500))->assertCreated();

        // The same basket and discounts rung up as a counter sale.
        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'order_type' => 'dine_in', 'created_at' => now()->toIso8601String(), 'shift_client_id' => $this->shiftKey,
            'acting_user_id' => $this->owner->id,
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee', 'discount' => ['amount_minor' => 200]]],
            'order_discount' => ['amount_minor' => 300],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => 1500]],
        ], $this->h)->assertCreated();

        [$table, $counter] = [Order::where('source', 'waiter')->sole(), Order::where('source', 'pos')->sole()];
        foreach (['subtotal_minor', 'discount_minor', 'tax_minor', 'charges_minor', 'total_minor'] as $col) {
            $this->assertSame((int) $counter->{$col}, (int) $table->{$col}, $col);
        }
        $this->assertSame((int) $counter->orderItems()->sole()->line_total_minor, (int) $table->orderItems()->sole()->line_total_minor);
        $this->assertSame((float) $counter->items[0]['line_total'], (float) $table->items[0]['line_total']);

        $this->getJson("/api/pos/shifts/{$this->shiftKey}/report", $this->h)->assertOk()
            ->assertJsonPath('data.orders_count', 2)
            ->assertJsonPath('data.sales_by_tender.0.amount_minor', 3000);

        $this->owner->refresh();
        $this->actingAs($this->owner)->getJson('/api/dashboard/reports/products-by-time')->assertOk()
            ->assertJsonPath('data.totals.orders', 2)
            ->assertJsonPath('data.totals.sales', 36);
    }
}
