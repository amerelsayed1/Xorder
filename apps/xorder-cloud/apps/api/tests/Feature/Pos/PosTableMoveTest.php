<?php

namespace Tests\Feature\Pos;

use App\Enums\BillRequestStatus;
use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Enums\TableVisitStatus;
use App\Models\BillRequest;
use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;

/** POS-BE-040 (XORD-160): the till seats an open check at another table. */
class PosTableMoveTest extends PosTestCase
{
    use BuildsDinerOrders;

    private array $h;

    private DiningTable $from;

    private DiningTable $to;

    private MenuItem $coffee;

    private TenderType $cash;

    private string $auditDir;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::SYSTEM, 'status' => RestaurantStatus::ACTIVE])->save();
        foreach (['table_management', 'system_ordering', 'whatsapp_ordering', 'qr_menu', 'dine_in', 'bill_requests'] as $key) {
            $this->restaurant->features()->updateOrCreate(['feature_key' => $key], ['is_enabled' => true]);
        }

        $this->from = $this->makeTable($this->restaurant, $this->branch, '1');
        $this->to = $this->makeTable($this->restaurant, $this->branch, '2');
        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id, 'is_active' => true]);
        $this->coffee = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'name_en' => 'Coffee', 'price' => '10.00',
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->h = $this->deviceHeaders($this->claimTerminal()['token']);

        $this->auditDir = storage_path('framework/testing/table-move-audit-'.uniqid());
        config(['platform.activity_log_file' => true, 'logging.channels.activity.path' => $this->auditDir.'/activity.log']);
        Log::forgetChannel('activity');
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->auditDir);

        parent::tearDown();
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

    /** Each table in an area of its own, so a move changes the area too. */
    private function makeTable(Restaurant $r, Branch $branch, string $label): DiningTable
    {
        $area = new DiningArea(['branch_id' => $branch->id, 'name_en' => 'Area '.$label, 'is_active' => true]);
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
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function ops(DiningTable $table, array $ops, int $base = 0)
    {
        return $this->postJson("/api/pos/tables/{$table->id}/ops", [
            'base_version' => $base, 'acting_user_id' => $this->owner->id,
            'ops' => array_map(fn ($o) => ['client_op_id' => (string) Str::uuid()] + $o, $ops),
        ], $this->h);
    }

    private function add(int $qty = 1): array
    {
        return ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => $qty];
    }

    /** A sent round of two coffees at [$table]; the shift must be open. */
    private function seat(DiningTable $table): array
    {
        return $this->ops($table, [$this->add(2), ['op' => 'send']])->assertOk()->json();
    }

    private function move(array $check, array $extra = [], ?DiningTable $from = null)
    {
        return $this->postJson('/api/pos/tables/'.($from ?? $this->from)->id.'/move', $extra + [
            'client_op_id' => (string) Str::uuid(), 'to_table_id' => $this->to->id,
            'base_version' => $check['version'], 'visit_id' => $check['visit_id'] ?? 1,
            'acting_user_id' => $this->owner->id,
        ], $this->h);
    }

    private function check(DiningTable $table): array
    {
        return $this->getJson("/api/pos/tables/{$table->id}/check", $this->h)->assertOk()->json();
    }

    /** A phone that scanned [$table]'s code. */
    private function scan(DiningTable $table): string
    {
        return $this->postJson("/api/public/tables/{$table->public_token}/sessions")->assertCreated()->json('data.session_token');
    }

    private function dinerOrders(string $session, float $amount = 5.0)
    {
        return $this->postJson("/api/public/restaurants/{$this->restaurant->slug}/orders", [
            'items' => $this->dinerItems([['name' => 'Cake', 'qty' => 1, 'line_total' => $amount]], $this->restaurant),
            'total' => $amount, 'session_token' => $session,
            'customer_name' => 'Guest', 'customer_phone' => '+201234567890',
        ]);
    }

    public function test_the_whole_check_moves_and_is_paid_at_the_new_table(): void
    {
        $this->openShift();
        $sent = $this->seat($this->from);
        $before = $this->ops($this->from, [
            $this->add(1), ['op' => 'guests', 'guests' => 3],
            ['op' => 'order_discount', 'discount' => ['percent_bp' => 1000, 'reason' => 'regular']],
        ], $sent['version'])->assertOk()->json();

        $moved = $this->move($before)->assertOk()->assertJsonPath('result', 'applied')->json();

        $this->assertSame($this->to->id, $moved['table_id']);
        $this->assertSame($before['visit_id'], $moved['visit_id']);
        $this->assertSame($before['version'] + 1, $moved['version']);
        foreach (['lines', 'total_minor', 'discount_minor', 'rounds_sent', 'guests', 'order_discount'] as $key) {
            $this->assertSame($before[$key], $moved[$key], $key);
        }

        $this->assertSame([], $this->check($this->from)['lines']);
        $order = Order::sole();
        $this->assertSame([$this->to->id, $this->to->dining_area_id], [(int) $order->table_id, (int) $order->dining_area_id]);
        $states = collect($this->getJson('/api/pos/floor', $this->h)->json('tables'))->pluck('state', 'id');
        $this->assertSame('free', $states[$this->from->id]);
        $this->assertNotSame('free', $states[$this->to->id]);

        $events = $this->auditEvents('pos_table.moved');
        $this->assertCount(1, $events);
        $this->assertSame($this->owner->id, $events[0]['actor_id']);
        $this->assertSame([$this->from->id, $this->to->id], [$events[0]['properties']['from_table_id'], $events[0]['properties']['to_table_id']]);

        $ready = $this->ops($this->to, [['op' => 'send']], $moved['version'])->assertOk()->json();
        $this->postJson("/api/pos/tables/{$this->to->id}/settle", [
            'check_version' => $ready['version'], 'client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $ready['total_minor']]],
        ], $this->h)->assertCreated();
        $this->assertSame('COMPLETED', $order->refresh()->status->value);
        $this->assertSame(TableVisitStatus::CLOSED, TableVisit::sole()->status);
    }

    public function test_a_repeated_move_is_a_duplicate_and_moves_nothing_again(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $key = (string) Str::uuid();
        $moved = $this->move($check, ['client_op_id' => $key])->assertOk()->json();
        // New guests at the old table before the retry arrives.
        $next = $this->seat($this->from);

        $this->move($check, ['client_op_id' => $key])->assertOk()
            ->assertJsonPath('result', 'duplicate')
            ->assertJsonPath('table_id', $this->to->id)
            ->assertJsonPath('version', $moved['version']);
        $this->assertSame($next['visit_id'], $this->check($this->from)['visit_id']);
        $this->assertCount(1, $this->auditEvents('pos_table.moved'));
    }

    /** XORD-202: a key that moved the party to one table is not a repeat when it names another. */
    public function test_a_repeated_move_naming_another_table_is_refused_and_changes_nothing(): void
    {
        $this->openShift();
        $third = $this->makeTable($this->restaurant, $this->branch, '3');
        $check = $this->seat($this->from);
        $key = (string) Str::uuid();
        $moved = $this->move($check, ['client_op_id' => $key])->assertOk()->json();

        $this->move($check, ['client_op_id' => $key, 'to_table_id' => $third->id])
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertNull($this->check($third)['visit_id'] ?? null);
        $this->assertSame($moved['visit_id'], $this->check($this->to)['visit_id']);
        $this->assertSame($moved['version'], $this->check($this->to)['version']);
        $this->assertCount(1, $this->auditEvents('pos_table.moved'));

        // The honest repeat is still a repeat.
        $this->move($check, ['client_op_id' => $key])->assertOk()->assertJsonPath('result', 'duplicate');
    }

    public function test_a_table_with_an_order_or_a_draft_is_taken_and_nothing_moves(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $draft = $this->ops($this->to, [$this->add()])->assertOk()->json();

        $this->move($check)->assertStatus(409)->assertJsonPath('code', 'TABLE_TAKEN')
            ->assertJsonPath('check.table_id', $this->from->id);

        $this->ops($this->to, [['op' => 'send']], $draft['version'])->assertOk();
        $this->move($check)->assertStatus(409)->assertJsonPath('code', 'TABLE_TAKEN');
        $this->assertSame($check['version'], $this->check($this->from)['version']);
        $this->assertCount(1, $this->check($this->to)['lines']);
    }

    public function test_a_table_with_a_waiting_whatsapp_order_is_taken(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::WHATSAPP])->save();
        $this->dinerOrders($this->scan($this->to))->assertCreated();

        $this->move($check)->assertStatus(409)->assertJsonPath('code', 'TABLE_TAKEN');
    }

    public function test_a_waiting_whatsapp_order_moves_and_is_accepted_onto_the_moved_bill(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $this->restaurant->forceFill(['ordering_mode' => OrderingMode::WHATSAPP])->save();
        $id = $this->dinerOrders($this->scan($this->from))->assertCreated()->json('data.id');

        $this->move($check)->assertOk();
        $this->assertSame($this->to->id, (int) Order::findOrFail($id)->table_id);

        $this->actingAs($this->owner)->postJson("/api/dashboard/orders/{$id}/accept")->assertOk();
        $this->assertCount(2, $this->check($this->to)['lines']);
    }

    public function test_the_guests_phones_and_their_bill_request_follow(): void
    {
        $this->openShift();
        $phone = $this->scan($this->from);
        $check = $this->seat($this->from);
        $this->postJson("/api/public/sessions/{$phone}/bill-requests", [])->assertSuccessful();

        $this->move($check)->assertOk();

        $this->assertSame($this->to->id, (int) BillRequest::sole()->table_id);
        $this->dinerOrders($phone)->assertCreated();
        $this->assertCount(2, $this->check($this->to)['lines']);
        $this->assertSame([], $this->check($this->from)['lines']);

        // The old table's code now starts a table of its own.
        $this->dinerOrders($this->scan($this->from))->assertCreated();
        $this->assertCount(1, $this->check($this->from)['lines']);
        $this->assertCount(2, $this->check($this->to)['lines']);
    }

    public function test_a_phone_that_only_scanned_the_new_table_joins_the_moved_bill(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $phone = $this->scan($this->to);

        $this->move($check)->assertOk();

        $this->assertSame(1, TableVisit::where('status', TableVisitStatus::OPEN->value)->count());
        $this->assertSame($check['visit_id'], (int) MenuSession::where('session_token', $phone)->sole()->table_visit_id);
        $this->dinerOrders($phone)->assertCreated();
        $this->assertCount(2, $this->check($this->to)['lines']);
    }

    public function test_a_closed_order_and_a_finished_request_keep_the_table_they_were_at(): void
    {
        $this->openShift();
        $phone = $this->scan($this->from);
        $check = $this->seat($this->from);
        $this->postJson("/api/public/sessions/{$phone}/bill-requests", [])->assertSuccessful();
        BillRequest::sole()->forceFill(['status' => BillRequestStatus::COMPLETED])->save();
        $done = Order::sole()->replicate();
        $done->forceFill(['status' => 'CANCELLED'])->save();

        $this->move($check)->assertOk();

        $this->assertSame($this->from->id, (int) BillRequest::sole()->table_id);
        $this->assertSame($this->from->id, (int) $done->refresh()->table_id);
    }

    public function test_a_stale_check_another_visit_and_a_closed_table_are_refused(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);

        $this->move($check, ['base_version' => 0])->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');
        $this->move($check, ['visit_id' => $check['visit_id'] + 1])->assertStatus(409)->assertJsonPath('code', 'VISIT_CLOSED');
        $this->move($check, ['to_table_id' => $this->from->id], $this->to)->assertStatus(409)->assertJsonPath('code', 'ALREADY_CLOSED');
        $this->assertSame($check['version'], $this->check($this->from)['version']);
    }

    public function test_edits_queued_for_the_old_table_are_refused_after_a_move(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $this->move($check)->assertOk();

        $this->postJson("/api/pos/tables/{$this->from->id}/ops", [
            'base_version' => $check['version'], 'visit_id' => $check['visit_id'], 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => (string) Str::uuid()] + $this->add()],
        ], $this->h)->assertStatus(409)->assertJsonPath('code', 'VISIT_CLOSED');
        $this->assertCount(1, $this->check($this->to)['lines']);
    }

    public function test_tables_of_another_branch_or_restaurant_are_404_both_ways(): void
    {
        $second = new Branch(['name_en' => 'Second', 'code' => 'SEC']);
        $second->restaurant_id = $this->restaurant->id;
        $second->save();
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();

        $this->openShift();
        $check = $this->seat($this->from);
        foreach ([$this->makeTable($this->restaurant, $second, '9'), $this->makeTable($other, $otherBranch, '8')] as $foreign) {
            $this->move($check, ['to_table_id' => $foreign->id])->assertNotFound();
            $this->move($check, [], $foreign)->assertNotFound();
        }
        $this->assertSame($check['version'], $this->check($this->from)['version']);
    }

    public function test_it_needs_pos_operate_an_open_shift_and_a_valid_body(): void
    {
        $this->move(['version' => 0])->assertForbidden()->assertJsonPath('code', 'SHIFT_REQUIRED');

        $this->openShift();
        $check = $this->seat($this->from);
        $role = new Role(['name' => 'Accountant']);
        $role->restaurant_id = $this->restaurant->id;
        $role->forceFill(['capabilities' => ['orders.view']])->save();
        $user = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $this->move($check, ['acting_user_id' => $user->id])->assertForbidden()->assertJsonPath('code', 'POS_CAPABILITY_MISSING');
        $this->move($check, ['to_table_id' => $this->from->id])->assertStatus(422);
        $this->move($check, ['client_op_id' => 'x'])->assertStatus(422);
        $this->to->forceFill(['is_active' => false])->save();
        $this->move($check)->assertNotFound();
    }

    /** What the dashboard's table list says about [$table] now. */
    private function onScreen(DiningTable $table): array
    {
        $row = collect($this->actingAs($this->owner)->getJson('/api/dashboard/tables')->assertOk()->json('data'))
            ->firstWhere('id', $table->id);

        return ['visit_id' => $row['occupancy']['visit_id'], 'check_version' => $row['occupancy']['check_version']];
    }

    private function closeFromDashboard(DiningTable $table, array $seen, string $status = 'CLOSED')
    {
        return $this->actingAs($this->owner)
            ->postJson("/api/dashboard/tables/{$table->id}/visit/finish", ['status' => $status] + $seen);
    }

    public function test_an_old_dashboard_screen_cannot_close_a_bill_that_moved_there(): void
    {
        $this->openShift();
        // The screen showed table 2 with a guest who had only scanned.
        $this->scan($this->to);
        $old = $this->onScreen($this->to);
        $check = $this->seat($this->from);
        $this->move($check)->assertOk();

        foreach (['CLOSED', 'CANCELLED'] as $status) {
            $this->closeFromDashboard($this->to, $old, $status)
                ->assertStatus(409)->assertJsonPath('code', 'TABLE_CHANGED');
        }
        $this->closeFromDashboard($this->to, [])->assertStatus(409)->assertJsonPath('code', 'TABLE_CHANGED');
        $this->closeFromDashboard($this->from, $old)->assertStatus(409);

        $order = Order::withoutGlobalScopes()->sole();
        $this->assertSame(['NEW', null], [$order->status->value, $order->completed_by]);
        $this->assertSame('OPEN', TableVisit::withoutGlobalScopes()->findOrFail($check['visit_id'])->status->value);

        // Reloaded, it names the bill that is there and may close it.
        $this->closeFromDashboard($this->to, $this->onScreen($this->to))->assertOk();
        $this->assertSame('COMPLETED', $order->fresh()->status->value);
    }

    public function test_the_dashboard_cannot_close_a_bill_that_grew_since_it_was_read(): void
    {
        $this->openShift();
        $check = $this->seat($this->from);
        $old = $this->onScreen($this->from);
        $this->ops($this->from, [$this->add(), ['op' => 'send']], $check['version'])->assertOk();

        $now = $this->onScreen($this->from);
        foreach ([$old, ['visit_id' => $now['visit_id']], ['check_version' => $now['check_version']], ['visit_id' => null, 'check_version' => null]] as $seen) {
            foreach (['CLOSED', 'CANCELLED'] as $status) {
                $this->closeFromDashboard($this->from, $seen, $status)->assertStatus(409)->assertJsonPath('code', 'TABLE_CHANGED');
            }
        }
        $this->assertSame('NEW', Order::withoutGlobalScopes()->sole()->status->value);
    }

    public function test_another_restaurant_cannot_close_the_table(): void
    {
        $this->openShift();
        $this->seat($this->from);
        $seen = $this->onScreen($this->from);
        $other = Restaurant::factory()->create(['status' => RestaurantStatus::ACTIVE]);
        $other->features()->updateOrCreate(['feature_key' => 'table_management'], ['is_enabled' => true]);

        $this->actingAs(User::factory()->restaurantAdmin($other->id)->create())
            ->postJson("/api/dashboard/tables/{$this->from->id}/visit/finish", ['status' => 'CLOSED'] + $seen)
            ->assertNotFound();
    }
}
