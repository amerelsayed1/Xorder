<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderStatus;
use App\Enums\TenantCapability;
use App\Models\Branch;
use App\Models\Order;
use App\Models\OrderPayment;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\PosWaiterShift;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Str;

/**
 * dashboard-pos-orders: the read-only POS orders page — till sales and waiter
 * orders only, filtered by day/month, waiter, waiter shift, till shift (or
 * "not paid yet"), till, branch and payment method; plus its export.
 */
class DashboardPosOrdersTest extends PosTestCase
{
    private PosTerminal $till;

    private PosShift $shift;

    private User $waiter;

    private PosWaiterShift $waiterShift;

    private TenderType $cash;

    private TenderType $card;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->forceFill(['timezone' => 'Africa/Cairo'])->save();

        $this->till = $this->claimTerminal()['terminal'];
        $this->cash = $this->tender('Cash', 'cash');
        $this->card = $this->tender('Card', 'card');
        $this->waiter = User::factory()->restaurantAdmin($this->restaurant->id)->create(['name' => 'Mona']);
        $this->shift = $this->tillShift($this->till, '2026-12-27 06:00:00');

        $this->waiterShift = new PosWaiterShift;
        $this->waiterShift->forceFill([
            'restaurant_id' => $this->restaurant->id, 'user_id' => $this->waiter->id, 'started_at' => '2026-12-27 06:00:00',
        ])->save();
    }

    private function tender(string $name, string $kind, ?Restaurant $r = null): TenderType
    {
        $t = new TenderType(['name' => $name, 'kind' => $kind]);
        $t->restaurant_id = ($r ?? $this->restaurant)->id;
        $t->save();

        return $t;
    }

    private function tillShift(PosTerminal $till, string $openedAt, ?Restaurant $r = null): PosShift
    {
        $s = new PosShift;
        $s->forceFill([
            'restaurant_id' => ($r ?? $this->restaurant)->id, 'branch_id' => $till->branch_id, 'pos_terminal_id' => $till->id,
            'client_transaction_id' => (string) Str::uuid(), 'opened_by_id' => $this->owner->id, 'opened_at' => $openedAt,
        ])->save();

        return $s;
    }

    /** @param  array<int,array{0:TenderType,1:int}>  $payments */
    private function order(array $attrs, array $payments = [], ?Restaurant $r = null): Order
    {
        $r ??= $this->restaurant;
        $o = new Order;
        $o->forceFill(array_merge([
            'restaurant_id' => $r->id, 'status' => OrderStatus::COMPLETED->value, 'items' => [], 'total' => 10,
            'total_minor' => 1000, 'currency' => 'EGP', 'order_type' => 'takeaway', 'source' => 'pos',
            'branch_id' => $this->branch->id, 'created_at' => '2026-12-27 08:00:00',
        ], $attrs))->save();

        foreach ($payments as [$tender, $amount]) {
            $p = new OrderPayment;
            $p->forceFill([
                'restaurant_id' => $r->id, 'order_id' => $o->id, 'tender_type_id' => $tender->id, 'amount_minor' => $amount,
                'currency' => 'EGP', 'client_transaction_id' => (string) Str::uuid(), 'pos_shift_id' => $o->pos_shift_id,
            ])->save();
        }

        return $o;
    }

    private function tillSale(array $attrs = [], array $payments = []): Order
    {
        return $this->order(array_merge([
            'pos_terminal_id' => $this->till->id, 'pos_shift_id' => $this->shift->id, 'acting_user_id' => $this->owner->id,
        ], $attrs), $payments ?: [[$this->cash, 1000]]);
    }

    private function waiterOrder(array $attrs = []): Order
    {
        return $this->order(array_merge([
            'source' => 'waiter', 'order_type' => 'dine_in', 'status' => OrderStatus::NEW->value,
            'acting_user_id' => $this->waiter->id, 'waiter_user_id' => $this->waiter->id,
            'pos_waiter_shift_id' => $this->waiterShift->id,
        ], $attrs));
    }

    /** @return list<int> */
    private function ids(string $query = ''): array
    {
        return array_column($this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders'.$query)->assertOk()->json('data'), 'id');
    }

    private function staffWith(array $capabilities): User
    {
        $role = new Role(['name' => 'Role '.uniqid()]);
        $role->forceFill([
            'restaurant_id' => $this->restaurant->id,
            'capabilities' => TenantCapability::expand($capabilities),
            'is_system' => false,
        ])->save();

        return User::factory()->staff($this->restaurant->id, $role->id)->create();
    }

    // ------------------------------------------------------------- access

    public function test_a_plan_without_pos_is_refused(): void
    {
        $bare = Restaurant::factory()->create();
        $bare->features()->create(['feature_key' => 'system_ordering', 'is_enabled' => true]);
        $owner = User::factory()->restaurantAdmin($bare->id)->create();

        $this->actingAs($owner)->getJson('/api/dashboard/pos/orders')->assertForbidden();
        $this->actingAs($owner)->getJson('/api/dashboard/pos/orders/filters')->assertForbidden();
        $this->actingAs($owner)->get('/api/dashboard/pos/orders/export')->assertForbidden();
    }

    public function test_it_needs_orders_view(): void
    {
        $without = $this->staffWith(['menu.view']);
        $with = $this->staffWith(['orders.view']);

        $this->actingAs($without)->getJson('/api/dashboard/pos/orders')->assertForbidden();
        $this->actingAs($without)->getJson('/api/dashboard/pos/orders/filters')->assertForbidden();
        $this->actingAs($with)->getJson('/api/dashboard/pos/orders')->assertOk();
        $this->actingAs($with)->getJson('/api/dashboard/pos/orders/filters')->assertOk();
    }

    // ------------------------------------------------------------- which orders

    public function test_it_lists_till_sales_and_waiter_orders_only(): void
    {
        $sale = $this->tillSale();
        $waiter = $this->waiterOrder();
        $this->order(['source' => 'system']);
        $this->order(['source' => 'whatsapp']);
        // A diner's QR order settled at the till: channel pos, source still the diner's.
        $this->order(['source' => 'system', 'channel' => 'pos', 'pos_shift_id' => $this->shift->id, 'pos_terminal_id' => $this->till->id]);

        $this->assertEqualsCanonicalizing([$sale->id, $waiter->id], $this->ids());
    }

    public function test_rows_carry_till_cashier_waiter_shift_and_payment_methods(): void
    {
        $sale = $this->tillSale([], [[$this->cash, 400], [$this->card, 600]]);
        $this->waiterOrder();

        $rows = collect($this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders')->assertOk()->json('data'))->keyBy('id');
        $saleRow = $rows[$sale->id];
        $this->assertSame('Till 1', $saleRow['terminal']['name']);
        $this->assertSame($this->owner->name, $saleRow['cashier_name']);
        $this->assertNull($saleRow['waiter_name']);
        $this->assertSame($this->shift->id, $saleRow['shift']['id']);
        $this->assertSame('PAID', $saleRow['payment_status']);
        $this->assertEqualsCanonicalizing(['Cash', 'Card'], $saleRow['payment_methods']);

        $waiterRow = $rows->firstWhere('source', 'waiter');
        $this->assertSame('Mona', $waiterRow['waiter_name']);
        $this->assertNull($waiterRow['cashier_name'], 'not settled yet');
        $this->assertSame('UNPAID', $waiterRow['payment_status']);
        $this->assertSame($this->waiterShift->id, $waiterRow['waiter_shift_id']);
    }

    public function test_newest_first_and_twenty_per_page(): void
    {
        for ($i = 0; $i < 23; $i++) {
            $this->tillSale(['created_at' => Carbon::parse('2026-12-27 08:00:00')->addMinutes($i)]);
        }

        $page = $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders')->assertOk();
        $this->assertCount(20, $page->json('data'));
        $this->assertSame(23, $page->json('meta.total'));
        $times = array_column($page->json('data'), 'created_at');
        $this->assertSame($times, collect($times)->sortDesc()->values()->all());
    }

    // ------------------------------------------------------------- filters

    public function test_day_and_month_are_the_restaurants_local_calendar(): void
    {
        // 22:30 UTC on the 26th is 00:30 on the 27th in Cairo (UTC+2).
        $justAfterMidnight = $this->tillSale(['created_at' => '2026-12-26 22:30:00']);
        $lateOnThe26th = $this->tillSale(['created_at' => '2026-12-26 21:30:00']);
        $november = $this->tillSale(['created_at' => '2026-11-30 21:59:00']); // 23:59 Cairo, 30 Nov

        $this->assertSame([$justAfterMidnight->id], $this->ids('?day=2026-12-27'));
        $this->assertSame([$lateOnThe26th->id], $this->ids('?day=2026-12-26'));
        $this->assertEqualsCanonicalizing([$justAfterMidnight->id, $lateOnThe26th->id], $this->ids('?month=2026-12'));
        $this->assertSame([$november->id], $this->ids('?month=2026-11'));
    }

    public function test_waiter_and_waiter_shift_filters(): void
    {
        $mine = $this->waiterOrder();
        $other = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        $theirs = $this->waiterOrder(['waiter_user_id' => $other->id, 'pos_waiter_shift_id' => null]);
        $this->tillSale();

        $this->assertSame([$mine->id], $this->ids('?waiter_id='.$this->waiter->id));
        $this->assertSame([$theirs->id], $this->ids('?waiter_id='.$other->id));
        $this->assertSame([$mine->id], $this->ids('?waiter_shift_id='.$this->waiterShift->id));
    }

    public function test_till_shift_filter_and_not_paid_yet(): void
    {
        $paid = $this->tillSale();
        $settledWaiter = $this->waiterOrder(['pos_shift_id' => $this->shift->id, 'status' => OrderStatus::COMPLETED->value]);
        $open = $this->waiterOrder();
        $laterShift = $this->tillShift($this->till, '2026-12-27 18:00:00');
        $evening = $this->tillSale(['pos_shift_id' => $laterShift->id]);

        $this->assertEqualsCanonicalizing([$paid->id, $settledWaiter->id], $this->ids('?shift_id='.$this->shift->id));
        $this->assertSame([$evening->id], $this->ids('?shift_id='.$laterShift->id));
        $this->assertSame([$open->id], $this->ids('?shift_id=unpaid'));
    }

    public function test_till_and_branch_filters(): void
    {
        $here = $this->tillSale();
        $branch2 = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM']);
        $branch2->restaurant_id = $this->restaurant->id;
        $branch2->save();
        $till2 = new PosTerminal;
        $till2->forceFill(['restaurant_id' => $this->restaurant->id, 'branch_id' => $branch2->id, 'name' => 'Till 2', 'terminal_id' => (string) Str::uuid()])->save();
        $there = $this->tillSale(['pos_terminal_id' => $till2->id, 'branch_id' => $branch2->id]);

        $this->assertSame([$here->id], $this->ids('?terminal_id='.$this->till->id));
        $this->assertSame([$there->id], $this->ids('?terminal_id='.$till2->id));
        $this->assertSame([$there->id], $this->ids('?branch_id='.$branch2->id));
    }

    public function test_payment_method_matches_any_part_of_a_split_bill(): void
    {
        $split = $this->tillSale([], [[$this->cash, 400], [$this->card, 600]]);
        $cashOnly = $this->tillSale();

        $this->assertSame([$split->id], $this->ids('?tender_type_id='.$this->card->id));
        $this->assertEqualsCanonicalizing([$split->id, $cashOnly->id], $this->ids('?tender_type_id='.$this->cash->id));
    }

    public function test_filters_combine(): void
    {
        $match = $this->tillSale(['created_at' => '2026-12-27 08:00:00'], [[$this->card, 1000]]);
        $this->tillSale(['created_at' => '2026-12-27 09:00:00']);
        $this->tillSale(['created_at' => '2026-12-20 09:00:00'], [[$this->card, 1000]]);

        $this->assertSame([$match->id], $this->ids('?day=2026-12-27&tender_type_id='.$this->card->id.'&shift_id='.$this->shift->id));
    }

    public function test_bad_filters_are_validation_errors(): void
    {
        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders?day=2026-12-27&month=2026-12')->assertStatus(422);
        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders?shift_id=abc')->assertStatus(422);
        $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders?day=27-12-2026')->assertStatus(422);
    }

    // ------------------------------------------------------------- tenant boundary

    public function test_another_restaurants_orders_and_ids_never_show(): void
    {
        $mine = $this->tillSale();
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $other->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);
        $otherBranch = new Branch(['name_en' => 'Other']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $theirTill = new PosTerminal;
        $theirTill->forceFill(['restaurant_id' => $other->id, 'branch_id' => $otherBranch->id, 'name' => 'Their till', 'terminal_id' => (string) Str::uuid()])->save();
        $theirTender = $this->tender('Their cash', 'cash', $other);
        $theirShift = $this->tillShift($theirTill, '2026-12-27 06:00:00', $other);
        $this->order(['branch_id' => $otherBranch->id, 'pos_terminal_id' => $theirTill->id, 'pos_shift_id' => $theirShift->id], [[$theirTender, 1000]], $other);

        $this->assertSame([$mine->id], $this->ids());
        $this->assertSame([], $this->ids('?terminal_id='.$theirTill->id));
        $this->assertSame([], $this->ids('?shift_id='.$theirShift->id));
        $this->assertSame([], $this->ids('?branch_id='.$otherBranch->id));
        $this->assertSame([], $this->ids('?tender_type_id='.$theirTender->id));

        $options = $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders/filters')->assertOk()->json('data');
        $this->assertNotContains($theirTill->id, array_column($options['terminals'], 'id'));
        $this->assertNotContains($theirShift->id, array_column($options['shifts'], 'id'));
        $this->assertNotContains($theirTender->id, array_column($options['tender_types'], 'id'));
        $this->assertNotContains($otherBranch->id, array_column($options['branches'], 'id'));
    }

    // ------------------------------------------------------------- filter options

    public function test_filter_options_name_the_tenants_tills_waiters_tenders_and_the_periods_shifts(): void
    {
        $this->waiterOrder();
        $old = $this->tillShift($this->till, '2026-11-02 06:00:00');
        $old->forceFill(['closed_at' => '2026-11-02 20:00:00'])->save();

        $data = $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders/filters?day=2026-12-27')->assertOk()->json('data');

        $this->assertSame(['Till 1'], array_column($data['terminals'], 'name'));
        $this->assertSame(['Mona'], array_column($data['waiters'], 'name'));
        // The restaurant also has the default tenders seeded at claim time.
        $this->assertContains('Cash', array_column($data['tender_types'], 'name'));
        $this->assertContains('Card', array_column($data['tender_types'], 'name'));
        $this->assertSame([$this->shift->id], array_column($data['shifts'], 'id'), 'only shifts that overlap the day');
        $this->assertSame([$this->waiterShift->id], array_column($data['waiter_shifts'], 'id'));
        $this->assertSame('Mona', $data['waiter_shifts'][0]['waiter_name']);

        $november = $this->actingAs($this->owner)->getJson('/api/dashboard/pos/orders/filters?month=2026-11')->assertOk()->json('data');
        $this->assertSame([$old->id], array_column($november['shifts'], 'id'));
    }

    // ------------------------------------------------------------- export

    /** @return list<list<string>> rows after the header */
    private function exportRows(string $query, ?string &$raw = null): array
    {
        $res = $this->actingAs($this->owner)->get('/api/dashboard/pos/orders/export'.$query)->assertOk();
        $this->assertStringContainsString('text/csv', $res->headers->get('Content-Type'));
        $raw = $res->streamedContent();
        $lines = array_values(array_filter(explode("\n", $raw), fn ($l) => $l !== ''));

        return array_map('str_getcsv', array_slice($lines, 1));
    }

    public function test_export_holds_exactly_the_filtered_rows(): void
    {
        $card = $this->tillSale(['created_at' => '2026-12-27 08:00:00', 'invoice_number' => 'MAADI-1'], [[$this->cash, 400], [$this->card, 600]]);
        $this->tillSale(['created_at' => '2026-12-27 09:00:00', 'invoice_number' => 'MAADI-2']);
        $this->tillSale(['created_at' => '2026-12-20 09:00:00', 'invoice_number' => 'MAADI-3'], [[$this->card, 1000]]);
        $this->waiterOrder(['created_at' => '2026-12-27 10:00:00']);
        $this->order(['source' => 'system', 'created_at' => '2026-12-27 10:30:00']);

        $query = '?day=2026-12-27&tender_type_id='.$this->card->id;
        $rows = $this->exportRows($query, $raw);

        $this->assertStringStartsWith("\xEF\xBB\xBF", $raw, 'BOM so Excel reads Arabic');
        $this->assertSame($this->ids($query), array_map(fn ($r) => (int) substr($r[0], 4), $rows), 'same rows, same order as the list');
        $this->assertSame('MAADI-1', $rows[0][1]);
        $this->assertSame('2026-12-27 10:00', $rows[0][2], 'restaurant-local time');
        $this->assertSame('Till 1', $rows[0][5]);
        $this->assertSame('Cash + Card', $rows[0][12]);

        $all = $this->exportRows('?day=2026-12-27');
        $this->assertCount(3, $all, 'two till sales and the waiter order; never the online order');
    }

    public function test_export_speaks_the_restaurants_language(): void
    {
        $this->restaurant->forceFill(['default_language' => 'ar'])->save();
        $this->waiterOrder();

        $res = $this->actingAs($this->owner)->get('/api/dashboard/pos/orders/export')->assertOk();
        $raw = $res->streamedContent();
        $this->assertStringContainsString('النادل', $raw);
        $this->assertStringContainsString('Mona', $raw);
    }
}
