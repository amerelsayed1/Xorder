<?php

namespace Tests\Feature\Pos;

use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TaxRule;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

/**
 * XORD-107 — a bill closed at 0.00 ("free bill"): approved by a supervisor,
 * with a reason and a recipient, accepted only when the SERVER's total is 0,
 * idempotent, audited and counted in the shift and sales reports.
 */
class PosFreeBillTest extends PosTestCase
{
    private MenuItem $burger;

    private TenderType $cash;

    private array $h;

    private User $supervisor;

    private string $auditDir;

    protected function setUp(): void
    {
        parent::setUp();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $this->burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id,
            'price' => 100.00, 'discounted_price' => null,
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->supervisor = $this->staffWith([TenantCapability::POS_OPERATE, TenantCapability::POS_DISCOUNT]);
        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);

        $this->auditDir = storage_path('framework/testing/free-bill-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->auditDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->auditDir);

        parent::tearDown();
    }

    private function staffWith(array $caps, ?Restaurant $r = null): User
    {
        $r ??= $this->restaurant;
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill(['restaurant_id' => $r->id, 'capabilities' => TenantCapability::expand(array_map(fn ($c) => $c instanceof TenantCapability ? $c->value : $c, $caps)), 'is_system' => false])->save();

        return User::factory()->staff($r->id, $role->id)->create();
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

    private function freeBill(array $overrides = []): array
    {
        return array_replace_recursive([
            'approved_by_user_id' => $this->supervisor->id,
            'reason_code' => 'COMP_COMPLAINT',
            'reason' => 'Cold food',
            'recipient' => ['kind' => 'customer', 'name' => 'Mona Adel', 'phone' => '01000000000'],
        ], $overrides);
    }

    /** Two burgers (20000) discounted to 0, nothing paid. */
    private function sale(array $overrides = []): array
    {
        return array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => now()->toIso8601String(),
            'lines' => [[
                'menu_item_id' => $this->burger->id, 'quantity' => 2, 'name_snapshot' => 'Burger',
                'discount' => ['amount_minor' => 20000, 'reason' => 'comp'],
            ]],
            'payments' => [],
            'free_bill' => $this->freeBill(),
        ], $overrides);
    }

    // -------------------------------------------------------------- orders

    public function test_a_customer_free_bill_closes_paid_with_its_record(): void
    {
        $body = $this->postJson('/api/pos/orders', $this->sale(), $this->h)->assertCreated()->json('data');

        $this->assertSame(0, $body['totals']['total_minor']);
        $this->assertSame('PAID', $body['settlement_status']);
        $this->assertSame('completed', strtolower($body['status']));
        $this->assertSame([], $body['payments']);
        $this->assertSame($this->supervisor->id, $body['free_bill']['approved_by']['user_id']);
        $this->assertSame('COMP_COMPLAINT', $body['free_bill']['reason_code']);
        $this->assertSame('customer', $body['free_bill']['recipient']['kind']);
        $this->assertSame('01000000000', $body['free_bill']['recipient']['phone']);
        // Server-computed: the same lines without their discount.
        $this->assertSame(20000, $body['free_bill']['value_given_minor']);

        $order = Order::where('client_transaction_id', $body['client_transaction_id'])->sole();
        $this->assertSame('Mona Adel', $order->customer_name);
        $this->assertSame('01000000000', $order->customer_phone);

        $events = $this->auditEvents('pos_order.free_bill');
        $this->assertCount(1, $events);
        // No audit row of this sale carries the customer's phone.
        $this->assertStringNotContainsString('01000000000', (string) @file_get_contents($this->auditDir.'/activity-'.now()->format('Y-m-d').'.log'));

        // The dashboard's order resource carries it too.
        $this->actingAs($this->owner)->getJson('/api/dashboard/orders/'.$order->id)
            ->assertOk()->assertJsonPath('data.free_bill.value_given_minor', 20000);
    }

    public function test_value_given_includes_the_tax_the_engine_adds_on_the_gross(): void
    {
        $rule = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
        $rule->restaurant_id = $this->restaurant->id;
        $rule->save();

        $this->postJson('/api/pos/orders', $this->sale(), $this->h)->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 0)
            ->assertJsonPath('data.free_bill.value_given_minor', 22800);
    }

    public function test_a_staff_meal_names_the_staff_member_and_needs_no_phone(): void
    {
        $cook = $this->staffWith([TenantCapability::POS_OPERATE]);

        $body = $this->postJson('/api/pos/orders', $this->sale([
            'free_bill' => [
                'approved_by_user_id' => $this->supervisor->id, 'reason_code' => 'STAFF_MEAL',
                'recipient' => ['kind' => 'staff', 'staff_user_id' => $cook->id],
            ],
        ]), $this->h)->assertCreated()->json('data');

        $this->assertSame('PAID', $body['settlement_status']);
        $this->assertSame($cook->id, $body['free_bill']['recipient']['staff_user_id']);
        $this->assertSame($cook->name, $body['free_bill']['recipient']['name']);
        $this->assertNull($body['free_bill']['recipient']['phone']);
        $this->assertNull(Order::where('client_transaction_id', $body['client_transaction_id'])->sole()->customer_phone);
    }

    public function test_missing_approver_reason_or_phone_is_422(): void
    {
        $this->postJson('/api/pos/orders', $this->sale(['free_bill' => [
            'reason_code' => 'X', 'recipient' => ['kind' => 'customer', 'name' => 'A', 'phone' => '1'],
        ]]), $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->postJson('/api/pos/orders', $this->sale(['free_bill' => [
            'approved_by_user_id' => $this->supervisor->id, 'recipient' => ['kind' => 'customer', 'name' => 'A', 'phone' => '1'],
        ]]), $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->postJson('/api/pos/orders', $this->sale(['free_bill' => [
            'approved_by_user_id' => $this->supervisor->id, 'reason_code' => 'X', 'recipient' => ['kind' => 'customer', 'name' => 'A'],
        ]]), $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->postJson('/api/pos/orders', $this->sale(['free_bill' => [
            'approved_by_user_id' => $this->supervisor->id, 'reason_code' => 'X', 'recipient' => ['kind' => 'staff'],
        ]]), $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, Order::count());
    }

    public function test_an_approver_or_staff_member_of_another_restaurant_is_refused(): void
    {
        $other = Restaurant::factory()->create();
        $foreignBoss = User::factory()->restaurantAdmin($other->id)->create();

        $this->postJson('/api/pos/orders', $this->sale([
            'free_bill' => $this->freeBill(['approved_by_user_id' => $foreignBoss->id]),
        ]), $this->h)->assertStatus(422)->assertJsonStructure(['details' => ['errors' => ['free_bill.approved_by_user_id']]]);

        $this->postJson('/api/pos/orders', $this->sale([
            'free_bill' => [
                'approved_by_user_id' => $this->supervisor->id, 'reason_code' => 'STAFF_MEAL',
                'recipient' => ['kind' => 'staff', 'staff_user_id' => $foreignBoss->id],
            ],
        ]), $this->h)->assertStatus(422)->assertJsonStructure(['details' => ['errors' => ['free_bill.recipient.staff_user_id']]]);

        $this->assertSame(0, Order::count());
    }

    public function test_an_approver_without_pos_discount_is_refused(): void
    {
        $cashier = $this->staffWith([TenantCapability::POS_OPERATE]);

        $this->postJson('/api/pos/orders', $this->sale([
            'free_bill' => $this->freeBill(['approved_by_user_id' => $cashier->id]),
        ]), $this->h)->assertStatus(403)->assertJsonPath('code', 'POS_CAPABILITY_MISSING');

        $this->assertSame(0, Order::count());
    }

    public function test_a_free_bill_on_a_bill_that_is_not_zero_is_422(): void
    {
        $this->postJson('/api/pos/orders', $this->sale([
            'lines' => [['menu_item_id' => $this->burger->id, 'quantity' => 2, 'name_snapshot' => 'Burger',
                'discount' => ['amount_minor' => 19999]]],
        ]), $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED')
            ->assertJsonStructure(['details' => ['errors' => ['free_bill']]]);

        $this->assertSame(0, Order::count());
    }

    public function test_an_old_till_without_free_bill_is_unchanged(): void
    {
        $body = $this->postJson('/api/pos/orders', $this->sale(['free_bill' => null]), $this->h)
            ->assertCreated()->json('data');

        $this->assertSame('UNPAID', $body['settlement_status']);
        $this->assertSame('new', strtolower($body['status']));
        $this->assertNull($body['free_bill']);

        $paid = $this->postJson('/api/pos/orders', $this->sale(['free_bill' => null, 'lines' => [
            ['menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Burger'],
        ], 'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => 10000]]]), $this->h)
            ->assertCreated()->json('data');
        $this->assertSame('PAID', $paid['settlement_status']);
        $this->assertNull($paid['free_bill']);
        $this->assertCount(0, $this->auditEvents('pos_order.free_bill'));
    }

    public function test_a_replay_is_not_recorded_twice_and_a_changed_approval_is_a_mismatch(): void
    {
        $sale = $this->sale();

        $first = $this->postJson('/api/pos/orders', $sale, $this->h)->assertCreated()->json('data');
        $again = $this->postJson('/api/pos/orders', $sale, $this->h)->assertOk()->json('data');

        $this->assertSame($first, $again);
        $this->assertSame(1, Order::count());
        $this->assertCount(1, $this->auditEvents('pos_order.free_bill'));

        $other = $this->staffWith([TenantCapability::POS_DISCOUNT]);
        $this->postJson('/api/pos/orders', array_merge($sale, ['free_bill' => $this->freeBill(['approved_by_user_id' => $other->id])]), $this->h)
            ->assertStatus(422)->assertJsonPath('code', 'IDEMPOTENCY_PAYLOAD_MISMATCH');
    }

    // ------------------------------------------------------------- reports

    public function test_shift_and_sales_reports_count_free_bills_and_value_given(): void
    {
        $this->restaurant->features()->create(['feature_key' => 'product_analytics', 'is_enabled' => true]);
        $shiftKey = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $shiftKey, 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();

        $this->postJson('/api/pos/orders', $this->sale(['shift_client_id' => $shiftKey]), $this->h)->assertCreated();
        $this->postJson('/api/pos/orders', $this->sale(['shift_client_id' => $shiftKey, 'lines' => [[
            'menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Burger', 'discount' => ['amount_minor' => 10000],
        ]]]), $this->h)->assertCreated();
        // A paid sale and an unapproved 0.00 sale are not free bills.
        $this->postJson('/api/pos/orders', $this->sale(['shift_client_id' => $shiftKey, 'free_bill' => null, 'lines' => [
            ['menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Burger'],
        ], 'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => 10000]]]), $this->h)
            ->assertCreated();
        $this->postJson('/api/pos/orders', $this->sale(['shift_client_id' => $shiftKey, 'free_bill' => null]), $this->h)->assertCreated();

        $this->getJson("/api/pos/shifts/{$shiftKey}/report", $this->h)->assertOk()
            ->assertJsonPath('data.free_bills_count', 2)
            ->assertJsonPath('data.free_bills_value_minor', 30000);

        $shiftId = Order::whereNotNull('pos_shift_id')->value('pos_shift_id');
        // The owner instance cached its restaurant (and features) on an
        // earlier request; read them afresh after enabling analytics.
        $this->owner->refresh();
        $this->actingAs($this->owner)->getJson("/api/dashboard/pos/shifts/{$shiftId}")->assertOk()
            ->assertJsonPath('data.summary.free_bills_count', 2)
            ->assertJsonPath('data.summary.free_bills_value_minor', 30000);

        $this->actingAs($this->owner)->getJson('/api/dashboard/reports/products-by-time')->assertOk()
            ->assertJsonPath('data.totals.free_bills.count', 2)
            ->assertJsonPath('data.totals.free_bills.value_minor', 30000)
            ->assertJsonPath('data.totals.free_bills.value', 300);
    }

    // --------------------------------------------------------------- tables

    private function zeroPricedTable(): array
    {
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $table->restaurant_id = $this->restaurant->id;
        $table->branch_id = $this->branch->id;
        $table->save();

        $water = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $this->burger->category_id,
            'name_en' => 'Tap water', 'price' => '0.00', 'discounted_price' => null,
        ]);

        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();

        $check = $this->postJson("/api/pos/tables/{$table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $water->id, 'modifier_ids' => [], 'qty' => 2],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk()->json();

        return [$table, $check];
    }

    public function test_a_zero_table_settles_with_no_payments_under_a_free_bill_and_replays(): void
    {
        [$table, $check] = $this->zeroPricedTable();
        $this->assertSame(0, $check['total_minor']);

        $base = ['check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id];

        // Without a free bill, no payments is refused exactly as before.
        $this->postJson("/api/pos/tables/{$table->id}/settle", $base + ['payments' => []], $this->h)
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $body = $base + ['payments' => [], 'free_bill' => $this->freeBill()];
        $first = $this->postJson("/api/pos/tables/{$table->id}/settle", $body, $this->h)->assertCreated()->json('data');
        $this->assertSame('PAID', $first['settlement_status']);
        $this->assertSame('COMPLETED', strtoupper($first['status']));
        $this->assertSame('COMP_COMPLAINT', $first['free_bill']['reason_code']);

        // Absent payments replays the same order; nothing is recorded twice.
        $replay = $this->postJson("/api/pos/tables/{$table->id}/settle", collect($body)->except('payments')->all(), $this->h)
            ->assertOk()->json('data');
        $this->assertSame($first['id'], $replay['id']);
        $this->assertCount(1, $this->auditEvents('pos_order.free_bill'));

        $order = Order::findOrFail($first['id']);
        $this->assertSame('table_settle', $order->pos_meta['via']);
        $this->assertSame('Mona Adel', $order->customer_name);
        $this->assertSame(TableVisitStatus::CLOSED, TableVisit::where('table_id', $table->id)->sole()->status);
    }

    public function test_a_table_that_is_not_zero_refuses_a_free_bill(): void
    {
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);
        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '2', 'seats_count' => 2, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $table->restaurant_id = $this->restaurant->id;
        $table->branch_id = $this->branch->id;
        $table->save();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
        $check = $this->postJson("/api/pos/tables/{$table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->burger->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk()->json();

        $this->postJson("/api/pos/tables/{$table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id, 'payments' => [], 'free_bill' => $this->freeBill(),
        ], $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED')
            ->assertJsonStructure(['details' => ['errors' => ['free_bill']]]);

        $this->assertSame(TableVisitStatus::OPEN, TableVisit::where('table_id', $table->id)->sole()->status);
    }
}
