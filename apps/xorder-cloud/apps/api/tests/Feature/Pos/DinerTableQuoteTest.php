<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Models\Charge;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\TaxRule;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;

/**
 * XORD-083, owner decision of 2026-12-14: a table diner sees the tax and
 * service the till will bill. The server prices the cart (never the menu app)
 * with the branch's rules, exactly as the till's check does.
 */
class DinerTableQuoteTest extends PosTestCase
{
    use BuildsDinerOrders;

    private array $h;

    private DiningTable $table;

    private MenuSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::SYSTEM, 'status' => RestaurantStatus::ACTIVE])->save();
        foreach (['table_management', 'system_ordering', 'qr_menu', 'dine_in'] as $key) {
            $this->restaurant->features()->updateOrCreate(['feature_key' => $key], ['is_enabled' => true]);
        }

        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $this->table = new DiningTable([
            'dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now(),
        ]);
        $this->table->restaurant_id = $this->restaurant->id;
        $this->table->branch_id = $this->branch->id;
        $this->table->save();

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
        $this->session = $this->sessionFor($this->restaurant, $this->table);
    }

    private function sessionFor(Restaurant $r, DiningTable $t): MenuSession
    {
        $session = new MenuSession([
            'branch_id' => $t->branch_id, 'dining_area_id' => $t->dining_area_id,
            'table_id' => $t->id, 'language' => 'en', 'session_token' => Str::random(40),
            'started_at' => now(), 'last_activity_at' => now(), 'expires_at' => now()->addHours(4),
        ]);
        $session->restaurant_id = $r->id;
        $session->save();

        return $session;
    }

    private function rules(string $taxMode = 'exclusive'): void
    {
        $vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => $taxMode]);
        $vat->restaurant_id = $this->restaurant->id;
        $vat->save();
        $service = new Charge(['name' => 'Service', 'kind' => 'percent', 'rate_bp' => 1200, 'taxable' => true]);
        $service->restaurant_id = $this->restaurant->id;
        $service->save();
        $cover = new Charge(['name' => 'Cover', 'kind' => 'fixed', 'amount_minor' => 500, 'taxable' => false]);
        $cover->restaurant_id = $this->restaurant->id;
        $cover->save();
    }

    private function quote(array $items, ?string $token = null, ?string $slug = null)
    {
        return $this->postJson('/api/public/restaurants/'.($slug ?? $this->restaurant->slug).'/orders/quote', [
            'items' => $items, 'session_token' => $token ?? $this->session->session_token,
        ]);
    }

    private function order(array $items): void
    {
        $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders", [
            'items' => $items, 'session_token' => $this->session->session_token,
        ])->assertCreated();
    }

    private function check(): array
    {
        return $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()->json();
    }

    /** XORD-155: a round sent again after a lost answer is billed once. */
    public function test_a_table_round_sent_twice_is_billed_once(): void
    {
        $items = $this->dinerItems([['name' => 'Tea', 'qty' => 1, 'line_total' => 50]], $this->restaurant);
        $send = fn (string $key) => $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders", [
            'items' => $items, 'session_token' => $this->session->session_token, 'client_key' => $key,
        ]);
        $key = (string) Str::uuid();

        $id = $send($key)->assertCreated()->json('data.id');
        $before = $this->check();
        $send($key)->assertOk()->assertJsonPath('data.id', $id);

        $this->assertSame(5000, $before['subtotal_minor']);
        $this->assertSame($before, $this->check(), 'the check, its version included, is untouched');

        // Ordering the same thing again on purpose is a new basket, so a second round.
        $send((string) Str::uuid())->assertCreated()->assertJsonPath('data.id', $id);
        $this->assertSame(10000, $this->check()['subtotal_minor']);
    }

    public function test_the_quote_is_what_the_tills_check_bills_for_the_round(): void
    {
        $this->rules();
        $items = $this->dinerItems([['name' => 'Kofta', 'qty' => 3, 'line_total' => 133.35]], $this->restaurant);

        $quote = $this->quote($items)->assertOk()->json('data');
        $this->assertSame(0, Order::count(), 'a quote records nothing');

        $this->order($items);
        $check = $this->check();

        $this->assertSame($check['subtotal_minor'], $quote['subtotal_minor']);
        $this->assertSame($check['service_minor'], $quote['service_minor']);
        $this->assertSame($check['tax_minor'], $quote['tax_minor']);
        $this->assertSame($check['total_minor'], $quote['total_minor']);
        $this->assertGreaterThan($quote['subtotal_minor'] + $quote['service_minor'], $quote['total_minor']);
        $this->assertSame(0, $quote['tax_included_minor']);
        $this->assertSame('EGP', $quote['currency']);
    }

    public function test_a_later_rounds_quote_is_what_it_adds_to_the_bill(): void
    {
        $this->rules();
        $this->order($this->dinerItems([['name' => 'Tea', 'qty' => 1, 'line_total' => 17.5]], $this->restaurant));
        $before = $this->check();

        $items = $this->dinerItems([['name' => 'Cake', 'qty' => 2, 'line_total' => 41.9]], $this->restaurant);
        $quote = $this->quote($items)->assertOk()->json('data');
        $this->order($items);
        $after = $this->check();

        // The fixed cover is billed once, on the first round; the rounds add up to the bill.
        $this->assertSame($after['total_minor'] - $before['total_minor'], $quote['total_minor']);
        $this->assertSame($after['service_minor'] - $before['service_minor'], $quote['service_minor']);
        $this->assertSame($after['tax_minor'] - $before['tax_minor'], $quote['tax_minor']);
    }

    // ── XORD-199: a currency with three decimals (1000 minor units to the unit) ──

    private function useKwd(): void
    {
        $this->restaurant->forceFill(['currency' => 'KWD'])->save();
        $this->restaurant->refresh();
        $this->assertSame(3, $this->restaurant->currency->exponent());
    }

    public function test_a_three_decimal_currency_is_stored_quoted_and_billed_in_its_own_minor_units(): void
    {
        $this->useKwd();
        $items = $this->dinerItems([['name' => 'Tea', 'qty' => 2, 'line_total' => 3]], $this->restaurant); // 1.500 each

        $quote = $this->quote($items)->assertOk()->json('data');
        $this->order($items);
        $check = $this->check();

        $row = DB::table('order_items')->first();
        $this->assertSame(1500, (int) $row->unit_price_minor);
        $this->assertSame(3000, (int) $row->line_total_minor);
        $this->assertSame('1.50', number_format((float) $row->unit_price, 2), 'the decimal the dashboard reads is unchanged');

        $this->assertSame(3000, $quote['subtotal_minor']);
        $this->assertSame(3000, $quote['total_minor']);
        $this->assertSame(3, $quote['exponent']);
        $this->assertSame(3000, $check['subtotal_minor']);
        $this->assertSame(3000, $check['total_minor']);
    }

    public function test_in_a_three_decimal_currency_the_diners_line_and_the_tills_line_cost_the_same_and_settle_takes_the_sum(): void
    {
        $this->useKwd();
        $items = $this->dinerItems([['name' => 'Tea', 'qty' => 1, 'line_total' => 1.5]], $this->restaurant);
        $teaId = DB::table('menu_items')->value('id');
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();

        // The diner orders one tea by table QR; the cashier adds the same tea.
        $this->order($items);
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $this->check()['version'], 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $teaId, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk();
        $check = $this->check();

        $this->assertSame([1500, 1500], DB::table('order_items')->orderBy('id')->pluck('unit_price_minor')->map(fn ($v) => (int) $v)->all());
        $this->assertSame(3000, $check['total_minor']);

        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $pay = fn (int $amount) => $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $cash->id, 'amount_minor' => $amount]],
        ], $this->h);

        // One tenth for the diner's line was 1650: no longer the bill.
        $pay(1650)->assertStatus(422)->assertJsonPath('reason', 'payment_total');
        $pay(3000)->assertCreated();
        $this->assertSame(3000, (int) DB::table('orders')->value('total_minor'));
        $this->assertSame([3000], DB::table('order_payments')->pluck('amount_minor')->map(fn ($v) => (int) $v)->all());
    }

    public function test_in_a_three_decimal_currency_the_quote_is_what_the_tills_check_bills_with_tax_and_service(): void
    {
        $this->useKwd();
        $this->rules();
        $items = $this->dinerItems([['name' => 'Kofta', 'qty' => 3, 'line_total' => 133.35]], $this->restaurant);

        $quote = $this->quote($items)->assertOk()->json('data');
        $this->order($items);
        $check = $this->check();

        $this->assertSame(133350, $check['subtotal_minor']);
        foreach (['subtotal_minor', 'service_minor', 'tax_minor', 'total_minor'] as $k) {
            $this->assertSame($check[$k], $quote[$k], $k);
        }
        $this->assertSame('KWD', $quote['currency']);
    }

    public function test_inclusive_tax_is_reported_as_included_not_added(): void
    {
        $this->rules('inclusive');
        $quote = $this->quote($this->dinerItems([['name' => 'Kofta', 'qty' => 1, 'line_total' => 100]], $this->restaurant))
            ->assertOk()->json('data');

        $this->assertGreaterThan(0, $quote['tax_included_minor']);
        $this->assertSame($quote['tax_minor'], $quote['tax_included_minor']);
        $this->assertSame($quote['subtotal_minor'] + $quote['service_minor'], $quote['total_minor']);
    }

    public function test_with_no_rules_the_quote_is_the_menu_total(): void
    {
        $quote = $this->quote($this->dinerItems([['name' => 'Kofta', 'qty' => 2, 'line_total' => 50]], $this->restaurant))
            ->assertOk()->json('data');

        $this->assertSame(5000, $quote['subtotal_minor']);
        $this->assertSame(0, $quote['service_minor']);
        $this->assertSame(0, $quote['tax_minor']);
        $this->assertSame(5000, $quote['total_minor']);
    }

    public function test_validation_unknown_restaurant_and_a_foreign_or_missing_session(): void
    {
        $items = $this->dinerItems([['name' => 'Kofta', 'qty' => 1, 'line_total' => 10]], $this->restaurant);

        $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders/quote", ['items' => $items])
            ->assertStatus(422)->assertJsonValidationErrors('session_token');
        $this->quote([])->assertStatus(422)->assertJsonValidationErrors('items');
        $this->quote($items, slug: 'no-such-place')->assertNotFound();
        $this->quote($items, token: Str::random(40))->assertStatus(422);

        // Another restaurant's table session is not a session here.
        $other = Restaurant::factory()->withOrdering()->create();
        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'X', 'is_active' => true]);
        $area->restaurant_id = $other->id;
        $area->save();
        $theirs = new DiningTable(['dining_area_id' => $area->id, 'label' => '9', 'seats_count' => 2, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now()]);
        $theirs->restaurant_id = $other->id;
        $theirs->branch_id = $this->branch->id;
        $theirs->save();
        $this->quote($items, token: $this->sessionFor($other, $theirs)->session_token)->assertStatus(422);

        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    /** H-20: the dashboard says when a table order's total has no tax and service yet. */
    private function dashboardOrder(): array
    {
        $admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();

        return $this->actingAs($admin)->getJson('/api/dashboard/orders')->assertOk()->json('data.0');
    }

    public function test_the_dashboard_marks_a_table_total_without_tax_and_service(): void
    {
        $this->rules();
        $this->order($this->dinerItems([['name' => 'Kofta', 'qty' => 1, 'line_total' => 100]], $this->restaurant));

        $row = $this->dashboardOrder();
        $this->assertSame('100.00', $row['total']);
        $this->assertTrue($row['total_excludes_charges']);

        // Completed: the total is the one that was billed.
        Order::query()->update(['status' => 'COMPLETED']);
        $this->assertFalse($this->dashboardOrder()['total_excludes_charges']);
    }

    public function test_a_priced_table_is_marked_again_only_after_a_new_diner_round(): void
    {
        $this->rules();
        $items = $this->dinerItems([['name' => 'Kofta', 'qty' => 1, 'line_total' => 100]], $this->restaurant);
        $this->order($items);
        Order::query()->update(['total' => 133, 'total_minor' => 13300]);
        $this->assertFalse($this->dashboardOrder()['total_excludes_charges']);

        $this->order($items);
        $this->assertTrue($this->dashboardOrder()['total_excludes_charges']);
    }

    public function test_a_branch_that_adds_nothing_is_not_marked(): void
    {
        $vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'inclusive']);
        $vat->restaurant_id = $this->restaurant->id;
        $vat->save();
        $delivery = new Charge(['name' => 'Delivery', 'kind' => 'fixed', 'amount_minor' => 500, 'taxable' => false, 'applies_to' => ['order_types' => ['delivery']]]);
        $delivery->restaurant_id = $this->restaurant->id;
        $delivery->save();
        $this->order($this->dinerItems([['name' => 'Kofta', 'qty' => 1, 'line_total' => 100]], $this->restaurant));

        $this->assertFalse($this->dashboardOrder()['total_excludes_charges']);
    }
}
