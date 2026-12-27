<?php

namespace Tests\Feature\Pos;

use App\Enums\TableVisitStatus;
use App\Enums\TenantCapability;
use App\Models\Category;
use App\Models\Charge;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TaxRule;
use App\Models\TenderType;
use App\Models\User;
use App\Support\PosPin;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;

/**
 * XORD-149 — a custom amount (a line with no menu item, priced as the cashier
 * typed it) on a platform table check. The till sent it as `product_id: -1`
 * and the platform refused it as `unknown_product`, so the till's bill held
 * lines the platform's check did not and the table could not be paid.
 */
class PosTableCustomLineTest extends PosTestCase
{
    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $t = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '10', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $t->restaurant_id = $this->restaurant->id;
        $t->branch_id = $this->branch->id;
        $t->save();
        $this->table = $t;

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function ops(array $ops, int $base = 0, ?User $as = null)
    {
        return $this->postJson('/api/pos/tables/'.$this->table->id.'/ops', [
            'base_version' => $base, 'acting_user_id' => ($as ?? $this->owner)->id,
            'ops' => array_map(fn ($o) => ['client_op_id' => (string) Str::uuid()] + $o, $ops),
        ], $this->h);
    }

    private function custom(string $name, int $unit, int $qty = 1): array
    {
        return ['op' => 'add', 'custom' => ['name' => $name, 'unit_price_minor' => $unit], 'qty' => $qty];
    }

    private function staffWith(array $caps): User
    {
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill(['restaurant_id' => $this->restaurant->id, 'capabilities' => TenantCapability::expand($caps), 'is_system' => false])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    public function test_a_custom_line_is_a_draft_priced_as_typed_and_says_what_it_is(): void
    {
        $check = $this->ops([$this->custom('Corkage', 2500, 2)])->assertOk()->json();

        $line = $check['lines'][0];
        $this->assertNull($line['product_id']);
        $this->assertSame(['name' => 'Corkage', 'unit_price_minor' => 2500], $line['custom']);
        $this->assertSame('Corkage', $line['name']['en']);
        $this->assertSame('draft', $line['stage']);
        $this->assertSame(2, $line['qty']);
        $this->assertSame(2500, $line['unit_price_minor']);
        $this->assertSame(5000, $line['total_minor']);
        $this->assertSame(5000, $check['total_minor']);
    }

    public function test_the_same_custom_line_merges_and_a_different_price_does_not(): void
    {
        $check = $this->ops([
            $this->custom('Cake', 1000),
            $this->custom('Cake', 1000, 2),
            $this->custom('Cake', 1500),
        ])->assertOk()->json();

        $this->assertCount(2, $check['lines']);
        $this->assertSame(3, $check['lines'][0]['qty']);
        $this->assertSame(1500, $check['lines'][1]['unit_price_minor']);
        $this->assertSame(4500, $check['total_minor']);
    }

    public function test_a_table_with_menu_and_custom_lines_sends_and_settles_at_the_tills_total(): void
    {
        $sent = $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            $this->custom('Custom amount', 25000, 3),
            ['op' => 'send'],
        ])->assertOk()->json();

        $custom = collect($sent['lines'])->firstWhere('product_id', null);
        $this->assertSame('sent', $custom['stage']);
        $this->assertSame('Custom amount', $custom['name']['en']);
        $this->assertSame(75000, $custom['total_minor']);
        $this->assertSame(76000, $sent['total_minor']);

        $item = OrderItem::whereNull('menu_item_id')->sole();
        $this->assertSame('Custom amount', $item->name);
        $this->assertSame(25000, (int) $item->unit_price_minor);

        $key = (string) Str::uuid();
        $body = $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $sent['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 76000]],
        ], $this->h)->assertCreated()->json('data');

        $this->assertSame(76000, $body['totals']['total_minor']);
        $this->assertFalse($body['totals_mismatch'] ?? false);
        $this->assertSame('PAID', $body['settlement_status']);
        $this->assertSame(TableVisitStatus::CLOSED, TableVisit::sole()->status);
        $this->assertSame(76000, (int) Order::where('client_transaction_id', $key)->sole()->total_minor);
    }

    public function test_the_acting_user_needs_pos_price_override(): void
    {
        $cashier = $this->staffWith(['pos.operate']);

        $this->ops([$this->custom('Corkage', 2500)], 0, $cashier)
            ->assertForbidden()
            ->assertJsonPath('code', 'POS_CAPABILITY_MISSING')
            ->assertJsonPath('details.capability', 'pos.price_override');
        $this->assertSame(0, TableVisit::count() === 0 ? 0 : (int) TableVisit::sole()->check_version);

        $manager = $this->staffWith(['pos.operate', 'pos.price_override']);
        $this->ops([$this->custom('Corkage', 2500)], 0, $manager)->assertOk();
    }

    public function test_a_custom_line_needs_a_name_and_a_whole_non_negative_price(): void
    {
        $refused = fn (array $custom, string $reason) => $this->ops([['op' => 'add', 'custom' => $custom, 'qty' => 1]])
            ->assertStatus(422)->assertJsonPath('reason', $reason);

        $refused(['name' => '  ', 'unit_price_minor' => 100], 'bad_custom_name');
        $refused(['name' => str_repeat('x', 121), 'unit_price_minor' => 100], 'bad_custom_name');
        $refused(['name' => 'Cake', 'unit_price_minor' => -1], 'bad_custom_price');
        $refused(['name' => 'Cake', 'unit_price_minor' => 12.5], 'bad_custom_price');
        $refused(['name' => 'Cake'], 'bad_custom_price');

        $this->ops([['op' => 'add', 'custom' => ['name' => 'Cake', 'unit_price_minor' => 100], 'qty' => 0]])
            ->assertStatus(422)->assertJsonPath('reason', 'bad_quantity');
    }

    public function test_a_custom_line_can_be_removed_and_its_quantity_changed(): void
    {
        $check = $this->ops([$this->custom('Cake', 1000, 2)])->assertOk()->json();
        $key = $check['lines'][0]['key'];

        $check = $this->ops([['op' => 'qty', 'line' => $key, 'delta' => 1]], $check['version'])->assertOk()->json();
        $this->assertSame(3000, $check['total_minor']);

        $this->ops([['op' => 'remove', 'line' => $key]], $check['version'])
            ->assertOk()->assertJsonPath('lines', [])->assertJsonPath('total_minor', 0);
    }

    public function test_with_vat_and_service_a_custom_line_is_taxed_and_charged_like_a_menu_line(): void
    {
        $vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
        $vat->restaurant_id = $this->restaurant->id;
        $vat->save();
        $service = new Charge(['name' => 'Service', 'kind' => 'percent', 'rate_bp' => 1200, 'taxable' => true]);
        $service->restaurant_id = $this->restaurant->id;
        $service->save();

        $sent = $this->ops([
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            $this->custom('Cake', 2500),
            ['op' => 'send'],
        ])->assertOk()->json();

        // 3500 food; service 12% = 420; VAT 14% on 3920 = 548.8 -> 549.
        $this->assertSame(3500, $sent['subtotal_minor']);
        $this->assertSame(4469, $sent['total_minor']);

        $body = $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $sent['version'], 'client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 4469]],
        ], $this->h)->assertCreated()->json('data');

        $this->assertSame(4469, $body['totals']['total_minor']);
        $this->assertSame('PAID', $body['settlement_status']);
    }

    public function test_the_waiter_reads_a_tills_custom_draft_and_can_send_it(): void
    {
        $check = $this->ops([$this->custom('Corkage', 2500)])->assertOk()->json();

        RateLimiter::clear('waiter-signin');
        $pin = PosPin::make('1234');
        $this->owner->forceFill(['username' => 'boss', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash']])->save();
        $url = fn (string $p) => "/api/pos/waiter/{$this->restaurant->slug}/v1/{$p}";
        $res = $this->postJson($url('sign-in'), ['username' => 'boss', 'pin' => '1234', 'device_name' => 'Phone'])->assertOk();
        $wh = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($url('shift/start'), [], $wh)->assertOk();

        $seen = $this->getJson($url("tables/{$this->table->id}/check"), $wh)->assertOk()->json();
        $this->assertNull($seen['lines'][0]['product_id']);
        $this->assertSame('Corkage', $seen['lines'][0]['name']['en']);
        $this->assertSame(2500, $seen['total_minor']);

        $after = $this->postJson($url("tables/{$this->table->id}/ops"), ['version' => $seen['version'], 'ops' => [
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send'],
        ]], $wh)->assertOk()->json();

        $this->assertSame(3500, $after['total_minor']);
        $this->assertSame(['sent', 'sent'], array_column($after['lines'], 'stage'));
        $this->assertSame(1, OrderItem::whereNull('menu_item_id')->where('name', 'Corkage')->count());
    }

    public function test_the_waiter_wire_cannot_add_a_custom_line(): void
    {
        RateLimiter::clear('waiter-signin');
        $pin = PosPin::make('1234');
        $this->owner->forceFill(['username' => 'boss', 'pos_pin_salt' => $pin['salt'], 'pos_pin_hash' => $pin['hash']])->save();
        $url = fn (string $p) => "/api/pos/waiter/{$this->restaurant->slug}/v1/{$p}";

        $res = $this->postJson($url('sign-in'), ['username' => 'boss', 'pin' => '1234', 'device_name' => 'Phone'])->assertOk();
        $wh = ['Authorization' => 'Device '.$res->json('device_token'), 'X-Waiter-Session' => $res->json('session')];
        $this->postJson($url('shift/start'), [], $wh)->assertOk();

        $this->postJson($url("tables/{$this->table->id}/ops"), ['ops' => [$this->custom('Cake', 1000)]], $wh)
            ->assertStatus(400)->assertJsonPath('code', 'BAD_REQUEST');
    }
}
