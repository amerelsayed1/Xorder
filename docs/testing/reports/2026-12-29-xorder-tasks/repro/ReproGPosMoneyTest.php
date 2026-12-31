<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\OrderPayment;
use App\Models\PosShift;
use App\Models\TaxRule;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Str;

/**
 * Agent G, 2026-12-29. Every test asserts TODAY'S behaviour, so it passes while
 * the finding exists. When a finding is fixed its test must be turned round.
 */
class ReproGPosMoneyTest extends PosTestCase
{
    private array $h;

    private MenuItem $item;

    private TenderType $cash;

    private TenderType $card;

    protected function setUp(): void
    {
        parent::setUp();
        foreach (['table_management', 'system_ordering', 'product_analytics'] as $f) {
            $this->restaurant->features()->updateOrCreate(['feature_key' => $f], ['is_enabled' => true]);
        }
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->item = MenuItem::factory()->create(['restaurant_id' => $this->restaurant->id,
            'category_id' => $category->id, 'name_en' => 'Burger', 'price' => 100, 'discounted_price' => null]);
        $this->cash = $this->tender('Cash', 'cash');
        $this->card = $this->tender('Card', 'card');
        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);
    }

    private function tender(string $name, string $kind): TenderType
    {
        $t = new TenderType(['name' => $name, 'kind' => $kind]);
        $t->restaurant_id = $this->restaurant->id;
        $t->save();

        return $t;
    }

    private function openShift(): string
    {
        $id = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', ['client_transaction_id' => $id, 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0], $this->h)->assertSuccessful();

        return $id;
    }

    private function closeShift(string $id, int $counted): void
    {
        $this->postJson("/api/pos/shifts/$id/close", ['client_transaction_id' => (string) Str::uuid(),
            'closed_at' => now()->toIso8601String(), 'counted_cash_minor' => $counted], $this->h)->assertOk();
    }

    private function sell(?string $shift, bool $paid = true, array $extra = []): array
    {
        return $this->postJson('/api/pos/orders', $extra + [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'order_type' => 'takeaway', 'created_at' => now()->toIso8601String(), 'shift_client_id' => $shift,
            'lines' => [['client_line_id' => 'L1', 'menu_item_id' => $this->item->id, 'quantity' => 1, 'name_snapshot' => 'Burger']],
            'payments' => $paid ? [['client_transaction_id' => (string) Str::uuid(),
                'tender_type_id' => $this->cash->id, 'amount_minor' => 10000]] : [],
        ], $this->h)->assertCreated()->json('data');
    }

    private function refund(array $order, ?string $shift, string $kind = 'refund', int $amount = 10000)
    {
        return $this->postJson('/api/pos/refunds', [
            'client_transaction_id' => (string) Str::uuid(), 'order_id' => $order['client_transaction_id'],
            'kind' => $kind, 'reason' => 'cold', 'occurred_at' => now()->toIso8601String(), 'shift_client_id' => $shift,
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => $amount]],
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $amount]],
        ], $this->h);
    }

    private function table(): DiningTable
    {
        $area = new DiningArea(['branch_id' => $this->branch->id, 'name_en' => 'Indoor', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $t = new DiningTable(['dining_area_id' => $area->id, 'label' => '1', 'seats_count' => 4, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now()]);
        $t->restaurant_id = $this->restaurant->id;
        $t->branch_id = $this->branch->id;
        $t->save();

        return $t;
    }

    private function sendRound(DiningTable $table): array
    {
        return $this->postJson("/api/pos/tables/{$table->id}/ops", ['base_version' => 0, 'acting_user_id' => $this->owner->id, 'ops' => [
            ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->item->id, 'modifier_ids' => [], 'qty' => 1],
            ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
        ]], $this->h)->assertOk()->json();
    }

    public function test_g06_a_used_payment_key_is_answered_as_success_on_another_order(): void
    {
        $a = $this->sell(null, false);
        $b = $this->sell(null, false);
        $pay = ['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => 10000];

        $this->postJson("/api/pos/orders/{$a['id']}/payments", $pay, $this->h)->assertCreated();
        $res = $this->postJson("/api/pos/orders/{$b['id']}/payments", $pay, $this->h)->assertOk();

        $this->assertSame($b['id'], $res->json('data.order_id'), 'answers as if B had been paid');
        $this->assertSame('UNPAID', $res->json('data.settlement_status'));
        $this->assertSame(0, OrderPayment::where('order_id', $b['id'])->count());
    }

    public function test_g07_a_table_settle_retried_with_another_tender_is_answered_as_success(): void
    {
        $this->openShift();
        $table = $this->table();
        $check = $this->sendRound($table);
        $body = fn (TenderType $t) => ['check_version' => $check['version'], 'client_transaction_id' => $this->key ??= (string) Str::uuid(),
            'acting_user_id' => $this->owner->id, 'payments' => [['tender_type_id' => $t->id, 'amount_minor' => $check['total_minor']]]];

        $this->postJson("/api/pos/tables/{$table->id}/settle", $body($this->card), $this->h)->assertCreated();
        // The reply was lost; the till restored the ticket; the cashier takes cash instead.
        $this->postJson("/api/pos/tables/{$table->id}/settle", $body($this->cash), $this->h)->assertOk();

        $this->assertSame($this->card->id, OrderPayment::sole()->tender_type_id, 'the platform still says card, the till says cash');
    }

    private ?string $key = null;

    public function test_g08_a_refund_after_close_changes_the_closed_shifts_report_but_not_its_expected_cash(): void
    {
        $s = $this->openShift();
        $o = $this->sell($s);
        $this->closeShift($s, 10000);
        $this->refund($o, $s)->assertCreated();

        $report = $this->getJson("/api/pos/shifts/$s/report", $this->h)->assertOk()->json('data');
        $this->assertSame(10000, $report['cash_refunds_minor']);
        $this->assertSame(10000, $report['expected_cash_minor'] ?? $report['shift']['expected_cash_minor']);
    }

    public function test_g08_a_sale_reaching_the_platform_after_close_is_in_no_shift(): void
    {
        $s = $this->openShift();
        $this->closeShift($s, 0);
        $o = $this->sell($s);

        $this->assertNull(Order::find($o['id'])->pos_shift_id);
        $this->assertNull(OrderPayment::where('order_id', $o['id'])->sole()->pos_shift_id);
        $this->assertSame(1, PosShift::count());
    }

    public function test_g09_a_fully_refunded_or_voided_sale_still_counts_as_sales_everywhere(): void
    {
        $s = $this->openShift();
        $this->refund($this->sell($s), $s)->assertCreated();
        $this->refund($this->sell($s), $s, 'void')->assertCreated();
        $today = now($this->restaurant->localTimezone())->toDateString();

        $this->assertSame('200.00', $this->actingAs($this->owner)->getJson('/api/dashboard/orders')->json('summary.metrics.sales_today'));
        $this->assertEquals(200, $this->actingAs($this->owner)->getJson('/api/dashboard/stats')->json('data.sales_today'));
        $this->assertEquals(200, $this->actingAs($this->owner)
            ->getJson("/api/dashboard/reports/products-by-time?date_from=$today&date_to=$today")->assertOk()->json('data.totals.sales'));
    }

    public function test_g10_a_paid_till_sale_can_be_cancelled_from_the_dashboard_api_and_keeps_its_money(): void
    {
        $o = $this->sell($this->openShift());
        $this->actingAs($this->owner)->patchJson("/api/dashboard/orders/{$o['id']}/status", ['status' => 'CANCELLED'])->assertOk();

        $this->assertSame('CANCELLED', Order::find($o['id'])->status->value);
        $this->assertSame(10000, (int) OrderPayment::where('order_id', $o['id'])->sum('amount_minor'));
        $this->assertSame(10000, (int) $this->getJson('/api/dashboard/stats')->json('data.current_shift.expected_cash_minor'));
        $this->assertEquals(0, $this->getJson('/api/dashboard/stats')->json('data.sales_today'));
    }

    public function test_g11_cash_can_be_refunded_on_a_sale_nobody_paid(): void
    {
        $s = $this->openShift();
        $o = $this->sell($s, false);

        $this->refund($o, $s)->assertCreated();
        $this->assertSame(-10000, $this->getJson("/api/pos/shifts/$s/report", $this->h)->json('data.expected_cash_minor'));
    }

    public function test_g12_a_tax_change_reprices_an_open_table_but_not_a_counter_sale(): void
    {
        $vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1000, 'mode' => 'exclusive']);
        $vat->restaurant_id = $this->restaurant->id;
        $vat->save();
        $s = $this->openShift();
        $table = $this->table();
        $this->assertSame(11000, $this->sendRound($table)['total_minor']);

        $old = app(\App\Services\PosMoneyRevisions::class)->current($this->restaurant->id)->revision;
        $vat->update(['rate_bp' => 2000]);

        $this->assertSame(12000, $this->getJson("/api/pos/tables/{$table->id}/check", $this->h)->json('total_minor'));
        $counter = $this->sell($s, false, ['money_revision' => $old]);
        $this->assertSame(11000, $counter['totals']['total_minor']);
    }

    public function test_g13_finishing_a_table_from_the_dashboard_completes_an_unpaid_bill_and_logs_nothing(): void
    {
        $dir = storage_path('framework/testing/g-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $dir.'/activity.log']);
        \Illuminate\Support\Facades\Log::forgetChannel('activity');
        $lines = fn () => collect(glob($dir.'/*.log') ?: [])->flatMap(fn ($f) => file($f))->count();

        try {
            $this->openShift();
            $table = $this->table();
            $this->sendRound($table);
            $before = $lines();
            $this->assertGreaterThan(0, $before, 'the activity log does write in this test');

            $this->actingAs($this->owner)->postJson("/api/dashboard/tables/{$table->id}/visit/finish", ['status' => 'CLOSED'])->assertOk();

            $this->assertSame($before, $lines(), 'no line says who closed the bill');
        } finally {
            \Illuminate\Support\Facades\Log::forgetChannel('activity');
            \Illuminate\Support\Facades\File::deleteDirectory($dir);
        }
        $order = Order::sole();
        $this->assertSame('COMPLETED', $order->status->value);
        $this->assertSame($this->owner->id, (int) $order->completed_by, 'the order row itself does say who');
        $this->assertSame(0, OrderPayment::count());
        $this->assertEquals(100, $this->getJson('/api/dashboard/stats')->json('data.sales_today'));
    }

    public function test_g14_the_same_waste_sent_twice_is_taken_twice(): void
    {
        $this->restaurant->features()->updateOrCreate(['feature_key' => 'purchasing'], ['is_enabled' => true]);
        $item = new \App\Models\StockItem(['name_en' => 'Milk', 'unit_code' => 'kg']);
        $item->restaurant_id = $this->restaurant->id;
        $item->save();
        $owner = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        $send = fn (array $x) => $this->actingAs($owner)->postJson('/api/dashboard/stock-adjustments',
            $x + ['branch_id' => $this->branch->id, 'stock_item_id' => $item->id])->assertSuccessful();
        $send(['kind' => 'opening', 'quantity_milli' => 10000, 'unit_cost_minor' => 100]);
        $waste = ['kind' => 'waste', 'quantity_milli' => 1000, 'reason' => \App\Enums\StockAdjustmentReason::EXPIRED->value];
        $send($waste);
        $send($waste);

        $this->assertSame(8000, (int) \App\Models\StockLevel::query()->where('stock_item_id', $item->id)->value('quantity_milli'));
    }
}
