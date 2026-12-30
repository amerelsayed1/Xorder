<?php

namespace Tests\Feature\Pos;

use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\OrderPayment;
use App\Models\Restaurant;
use App\Models\TenderType;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;

/**
 * XORD-102 (platform half; owner decision 2026-12-14 "cap at amount due"):
 * a card or wallet tender may never be recorded above what is still due.
 *
 * These tests PIN what the platform already enforces on every till payment
 * path. A payment row records what was APPLIED to the bill, never what was
 * handed over, so the platform refuses any amount above what is due whatever
 * the tender kind. The live symptom (card 1000 on a 778.85 bill, change
 * 221.15 printed) happens on the till, which trims each tender to the applied
 * amount before sending it (`platform_settling_orders.dart:104-108`): the
 * platform never sees the 1000. Refusing on the TENDERED amount needs a
 * contract field the platform does not have; that is an owner decision.
 */
class PosNonCashTenderCapTest extends PosTestCase
{
    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    private TenderType $card;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

        $this->table = $this->makeTable($this->restaurant, $this->branch);
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee',
            'price' => '10.00', 'discounted_price' => null,
        ]);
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

    /** Open a shift, send two coffees to the table, return the check. */
    private function sendCoffee(): array
    {
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();

        return $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2],
                ['client_op_id' => (string) Str::uuid(), 'op' => 'send'],
            ],
        ], $this->h)->assertOk()->json();
    }

    private function settle(array $check, TenderType $tender, int $amount, ?string $key = null)
    {
        return $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => $key ?? (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $tender->id, 'amount_minor' => $amount]],
        ], $this->h);
    }

    /** An open takeaway sale (no payment yet) through POST /api/pos/orders. */
    private function openSale(array $payments = []): TestResponse
    {
        return $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee']],
            'payments' => $payments,
        ], $this->h);
    }

    // ------------------------------------------------------------ table settle

    public function test_settle_refuses_a_card_above_the_amount_due_and_stores_nothing(): void
    {
        $check = $this->sendCoffee();
        $due = $check['total_minor'];

        $this->settle($check, $this->card, $due + 22115)
            ->assertStatus(422)->assertJsonPath('reason', 'payment_total')->assertJsonPath('total_minor', $due);

        $this->assertSame(0, OrderPayment::withoutGlobalScopes()->count());
        $this->assertSame('NEW', Order::withoutGlobalScopes()->sole()->status->value, 'the table is still open');
    }

    public function test_settle_by_card_for_exactly_the_amount_due_is_recorded_and_a_retry_is_idempotent(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();

        $first = $this->settle($check, $this->card, $check['total_minor'], $key)->assertCreated()->json();
        $replay = $this->settle($check, $this->card, $check['total_minor'], $key)->assertOk()->json();

        $this->assertSame($first, $replay, 'a replay answers with the same body');
        $payment = OrderPayment::withoutGlobalScopes()->sole();
        $this->assertSame($check['total_minor'], (int) $payment->amount_minor);
        $this->assertSame($this->card->id, (int) $payment->tender_type_id);
    }

    public function test_settle_of_another_tenants_table_is_404(): void
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $foreign = $this->makeTable($other, $otherBranch);

        $this->postJson("/api/pos/tables/{$foreign->id}/settle", [
            'check_version' => 1, 'client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->card->id, 'amount_minor' => 100]],
        ], $this->h)->assertNotFound();
    }

    // ------------------------------------------------------ POST /api/pos/orders

    public function test_a_sale_paid_by_card_above_its_total_is_refused(): void
    {
        $this->openSale([['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->card->id, 'amount_minor' => 100000]])
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    // ------------------------------------------- POST /api/pos/orders/{id}/payments

    public function test_a_later_card_payment_above_the_outstanding_balance_is_refused(): void
    {
        $order = $this->openSale()->assertCreated()->json('data');
        $due = (int) $order['totals']['total_minor'];

        $this->postJson("/api/pos/orders/{$order['id']}/payments", [
            'client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->card->id, 'amount_minor' => $due + 1,
        ], $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame(0, OrderPayment::withoutGlobalScopes()->count());
    }

    public function test_a_later_card_payment_of_the_balance_is_recorded_and_a_retry_is_idempotent(): void
    {
        $order = $this->openSale()->assertCreated()->json('data');
        $payment = [
            'client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->card->id,
            'amount_minor' => (int) $order['totals']['total_minor'],
        ];

        $first = $this->postJson("/api/pos/orders/{$order['id']}/payments", $payment, $this->h)->assertCreated()->json('data');
        $this->assertSame('PAID', $first['settlement_status']);
        $replay = $this->postJson("/api/pos/orders/{$order['id']}/payments", $payment, $this->h)->assertOk()->json('data');
        $this->assertSame($first, $replay);
        $this->assertSame(1, OrderPayment::withoutGlobalScopes()->count());
    }

    /**
     * The ledger rule is not kind-specific: CASH above the balance is refused
     * as an applied amount too. Cash change is the till's business (the row
     * records the applied amount); recording a tendered amount with change is
     * XORD-126, not built.
     */
    public function test_cash_is_also_recorded_only_as_the_applied_amount(): void
    {
        $order = $this->openSale()->assertCreated()->json('data');

        $this->postJson("/api/pos/orders/{$order['id']}/payments", [
            'client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id,
            'amount_minor' => (int) $order['totals']['total_minor'] + 5000,
        ], $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
    }

    /**
     * Another tenant's order is answered exactly like an order that does not
     * exist. NOTE: that answer is today's 422 `VALIDATION_FAILED` "Unknown POS
     * order" (`PosOrderService::resolveOrder`), not the 404 the workspace rule
     * asks for; changing a code a deployed till may branch on is out of scope
     * here and is reported instead. Pinned: no leak, nothing stored.
     */
    public function test_a_payment_against_another_tenants_order_is_answered_as_unknown(): void
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $foreign = new Order(['status' => 'NEW', 'items' => [], 'total' => 10, 'currency' => 'EGP']);
        $foreign->restaurant_id = $other->id;
        $foreign->forceFill(['channel' => 'pos', 'client_transaction_id' => (string) Str::uuid()])->save();

        $pay = fn (string $ref) => $this->postJson("/api/pos/orders/{$ref}/payments", [
            'client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->card->id, 'amount_minor' => 100,
        ], $this->h);

        $foreignBody = $pay((string) $foreign->id)->assertStatus(422)->json();
        $unknownBody = $pay('999999')->assertStatus(422)->json();
        $this->assertSame($unknownBody, $foreignBody, 'a foreign order reads exactly like an unknown one');
        $this->assertSame(0, OrderPayment::withoutGlobalScopes()->count());
    }
}
