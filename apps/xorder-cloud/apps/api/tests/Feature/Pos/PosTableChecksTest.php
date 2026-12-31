<?php

namespace Tests\Feature\Pos;

use App\Enums\OrderingMode;
use App\Enums\RestaurantStatus;
use App\Enums\TableVisitStatus;
use App\Enums\UserStatus;
use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderPayment;
use App\Models\Restaurant;
use App\Models\Role;
use App\Models\TableVisit;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Database\Events\QueryExecuted;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\Concerns\BuildsDinerOrders;

/** POS-BE-034 — the till works the same table checks the waiter works. */
class PosTableChecksTest extends PosTestCase
{
    use BuildsDinerOrders;

    private array $h;

    private DiningTable $table;

    private MenuItem $coffee;

    private TenderType $cash;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant->features()->create(['feature_key' => 'table_management', 'is_enabled' => true]);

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
    }

    private function makeTable(Restaurant $r, $branch, string $label = '1'): DiningTable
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
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id, 'opened_at' => now()->toIso8601String(), 'opening_float_minor' => 0,
        ], $this->h)->assertSuccessful();
    }

    private function ops(array $ops, int $base = 0, ?int $table = null)
    {
        return $this->postJson('/api/pos/tables/'.($table ?? $this->table->id).'/ops', [
            'base_version' => $base, 'acting_user_id' => $this->owner->id,
            'ops' => array_map(fn ($o) => ['client_op_id' => (string) Str::uuid()] + $o, $ops),
        ], $this->h);
    }

    private function sendCoffee(int $qty = 2): array
    {
        $this->openShift();

        return $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => $qty], ['op' => 'send']])
            ->assertOk()->json();
    }

    public function test_floor_lists_the_branch_tables_and_answers_304_when_unchanged(): void
    {
        $res = $this->getJson('/api/pos/floor', $this->h)->assertOk()->assertJsonPath('tables.0.state', 'free');
        $etag = $res->headers->get('ETag');
        $this->assertNotEmpty($etag);

        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])->assertStatus(304);

        $this->sendCoffee();
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])
            ->assertOk()->assertJsonPath('tables.0.state', 'open');
    }

    /** XORD-200: a plan without tables has an empty floor, not an error a till would read as "floor down". */
    public function test_without_the_tables_feature_the_floor_is_empty_and_still_a_200(): void
    {
        $this->sendCoffee(); // opens a shift and leaves an open bill: there is something to hide
        $this->restaurant->features()->where('feature_key', 'table_management')->update(['is_enabled' => false]);

        $res = $this->getJson('/api/pos/floor', $this->h)->assertOk();
        $this->assertSame([], $res->json('tables'));
        $this->assertSame(['code' => 'EGP', 'exponent' => 2], $res->json('currency'));
        $etag = $res->headers->get('ETag');
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => $etag])->assertStatus(304);

        // The other table calls still say why.
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)
            ->assertStatus(403)->assertJsonPath('code', 'FEATURE_NOT_ENABLED');
    }

    /** XORD-200: the till's floor reads and prices its own branch only. */
    public function test_the_floor_does_no_work_for_the_tables_of_another_branch(): void
    {
        $count = function (): int {
            $n = 0;
            DB::listen(function () use (&$n) {
                $n++;
            });
            $tables = $this->getJson('/api/pos/floor', $this->h)->assertOk()->json('tables');
            DB::getEventDispatcher()->forget(QueryExecuted::class);
            $this->assertSame([$this->table->id], array_column($tables, 'id'));

            return $n;
        };

        $before = $count();
        $this->assertGreaterThan(0, $before);

        $other = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM']);
        $other->restaurant_id = $this->restaurant->id;
        $other->save();
        foreach (['7', '8', '9'] as $label) {
            $this->makeTable($this->restaurant, $other, $label);
        }

        $this->assertSame($before, $count(), 'three more tables in another branch cost this till nothing');
    }

    public function test_a_weak_etag_from_a_compressing_proxy_still_matches(): void
    {
        $etag = $this->getJson('/api/pos/floor', $this->h)->headers->get('ETag');

        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => 'W/'.$etag])->assertStatus(304);
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => '"other", W/'.$etag])->assertStatus(304);
        $this->getJson('/api/pos/floor', $this->h + ['If-None-Match' => '"other"'])->assertOk();
    }

    public function test_ops_require_an_open_shift(): void
    {
        $this->ops([['op' => 'guests', 'guests' => 2]])->assertForbidden()->assertJsonPath('code', 'SHIFT_REQUIRED');
    }

    public function test_ops_are_priced_by_the_server_and_replay_is_a_duplicate(): void
    {
        $this->openShift();
        $id = (string) Str::uuid();
        $body = ['base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => $id, 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2]]];

        $first = $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)->assertOk();
        $first->assertJsonPath('results.0.result', 'applied')->assertJsonPath('lines.0.qty', 2);

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)
            ->assertOk()->assertJsonPath('results.0.result', 'duplicate')->assertJsonPath('lines.0.qty', 2);
    }

    public function test_stale_version_is_a_409_with_the_current_check(): void
    {
        $this->sendCoffee();
        $this->ops([['op' => 'guests', 'guests' => 3]], base: 0)
            ->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED')->assertJsonStructure(['check' => ['version']]);
    }

    public function test_settle_pays_in_full_closes_the_visit_and_is_idempotent(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $body = ['check_version' => $check['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $body, $this->h)->assertCreated();
        $replay = $this->postJson("/api/pos/tables/{$this->table->id}/settle", $body, $this->h)->assertOk();

        $order = Order::where('client_transaction_id', $key)->sole();
        $this->assertSame('COMPLETED', strtoupper($order->status->value));
        $this->assertNotEmpty($order->invoice_number);
        $this->assertSame(1, $order->payments()->count());
        $this->assertSame(TableVisitStatus::CLOSED->value, TableVisit::where('table_id', $this->table->id)->sole()->status->value ?? TableVisit::where('table_id', $this->table->id)->sole()->status);
        $this->assertSame($order->id, $replay->json('data.id'));

        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.state', 'free');
    }

    public function test_the_tills_later_order_report_of_a_settled_table_is_a_replay(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertCreated();
        $id = Order::where('client_transaction_id', $key)->value('id');

        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertOk()->assertJsonPath('data.id', $id);
        $this->assertSame(1, Order::count());
    }

    // ------------------------------------------- XORD-152: refundable lines

    /** Settle whatever is sent on the table and return the sale's key. */
    private function settleSent(array $check): string
    {
        $key = (string) Str::uuid();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $check['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertCreated();

        return $key;
    }

    /** The till's later §006 report of a settled table, as the outbox sends it. */
    private function report(string $key, array $lines, int $paid)
    {
        return $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => $lines,
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $paid]],
        ], $this->h);
    }

    private function line(string $key, MenuItem $item, int $qty, ?int $unit = null): array
    {
        return ['client_line_id' => $key, 'menu_item_id' => $item->id, 'quantity' => $qty, 'option_ids' => [],
            'name_snapshot' => $item->name_en, 'unit_price_minor' => $unit ?? 1000];
    }

    private function keys(string $key): array
    {
        // Pinned to this restaurant: another tenant may hold an order under the same key.
        $order = Order::withoutGlobalScopes()->where('restaurant_id', $this->restaurant->id)->where('client_transaction_id', $key)->sole();

        return OrderItem::withoutGlobalScopes()->where('order_id', $order->id)->orderBy('id')->pluck('client_line_id')->all();
    }

    public function test_the_tills_report_gives_a_settled_tables_lines_its_keys_and_a_refund_finds_them(): void
    {
        $check = $this->sendCoffee();
        $key = $this->settleSent($check);
        $this->assertSame([null], $this->keys($key));

        $this->report($key, [$this->line('15', $this->coffee, 2)], $check['total_minor'])
            ->assertOk()->assertJsonPath('data.lines.0.client_line_id', '15');
        $this->assertSame(['15'], $this->keys($key));

        // The refund the cloud till builds: the line named by its own key, money
        // back equal to the tender. Before XORD-152 this was "not on that order".
        $this->postJson('/api/pos/refunds', [
            'client_transaction_id' => (string) Str::uuid(), 'order_id' => $key, 'kind' => 'refund', 'reason' => 'cold',
            'occurred_at' => now()->toIso8601String(),
            'lines' => [['client_line_id' => '15', 'quantity' => 1, 'amount_minor' => 1000]],
            'tenders' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 1000]],
        ], $this->h)->assertCreated()->assertJsonPath('data.kind', 'refund');
    }

    public function test_lines_of_several_rounds_are_keyed_in_the_order_they_were_sent(): void
    {
        $tea = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $this->coffee->category_id, 'name_en' => 'Tea', 'price' => '5.00',
        ]);
        $first = $this->sendCoffee(1);
        $second = $this->ops([
            ['op' => 'add', 'product_id' => $tea->id, 'modifier_ids' => [], 'qty' => 3],
            ['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
            ['op' => 'send'],
        ], $first['version'])->assertOk()->json();
        $key = $this->settleSent($second);

        $this->report($key, [
            $this->line('5', $this->coffee, 1), $this->line('6', $tea, 3, 500), $this->line('7', $this->coffee, 1),
        ], $second['total_minor'])->assertOk();

        $this->assertSame(['5', '6', '7'], $this->keys($key));
    }

    public function test_a_report_that_does_not_match_line_for_line_keys_nothing(): void
    {
        $check = $this->sendCoffee();
        $key = $this->settleSent($check);

        // Wrong quantity, wrong price, an extra line: each leaves every line unkeyed.
        foreach ([
            [$this->line('1', $this->coffee, 3)],
            [$this->line('1', $this->coffee, 2, 999)],
            [$this->line('1', $this->coffee, 2), $this->line('2', $this->coffee, 1)],
        ] as $lines) {
            $this->report($key, $lines, $check['total_minor'])->assertOk();
            $this->assertSame([null], $this->keys($key));
        }

        // A report without keys (an older till) changes nothing either.
        $this->report($key, [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee']], $check['total_minor'])->assertOk();
        $this->assertSame([null], $this->keys($key));
    }

    public function test_a_sale_reported_before_keys_were_taken_is_keyed_by_the_tills_slim_relink(): void
    {
        // The history case: the till's first report was answered before this
        // platform stamped keys. Before a line refund the till reports the sale
        // again with only what identifies it and its lines (OutboxDrain.tableSaleRelinkRequest).
        $check = $this->sendCoffee();
        $key = $this->settleSent($check);

        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => [$this->line('15', $this->coffee, 2)],
        ], $this->h)->assertOk()->assertJsonPath('data.lines.0.client_line_id', '15');

        $order = Order::where('client_transaction_id', $key)->sole();
        $this->assertSame($check['total_minor'], (int) $order->total_minor, 'nothing but the keys changes');
        $this->assertSame(1, $order->payments()->count());
    }

    public function test_keys_once_given_are_never_replaced_by_a_later_report(): void
    {
        $check = $this->sendCoffee();
        $key = $this->settleSent($check);

        $this->report($key, [$this->line('15', $this->coffee, 2)], $check['total_minor'])->assertOk();
        $this->report($key, [$this->line('99', $this->coffee, 2)], $check['total_minor'])->assertOk()
            ->assertJsonPath('data.lines.0.client_line_id', '15');

        $this->assertSame(['15'], $this->keys($key));
    }

    public function test_another_tenants_till_reporting_the_same_key_never_touches_this_order(): void
    {
        $check = $this->sendCoffee();
        $key = $this->settleSent($check);

        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $other->features()->create(['feature_key' => 'pos', 'is_enabled' => true]);
        $otherBranch = new Branch(['name_en' => 'Other', 'code' => 'OTHR', 'supported_order_types' => ['dine_in', 'takeaway']]);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $otherOwner = User::factory()->restaurantAdmin($other->id)->create();
        $terminal = $this->actingAs($otherOwner)->postJson('/api/dashboard/pos/terminals', ['name' => 'Till', 'branch_id' => $otherBranch->id])
            ->assertCreated()->json('data');
        $code = $this->actingAs($otherOwner)->postJson("/api/dashboard/pos/terminals/{$terminal['id']}/pairing-code")->json('pairing_code');
        $foreign = $this->postJson('/api/pos/terminals/claim', [
            'tenant_slug' => $other->slug, 'pairing_code' => $code, 'platform' => 'windows', 'app_version' => '1.4.2', 'fingerprint' => 'sha256:other',
        ])->assertOk()->json('device_token');

        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $otherBranch->id, 'order_type' => 'takeaway', 'created_at' => now()->toIso8601String(),
            'lines' => [$this->line('15', $this->coffee, 2)],
        ], $this->deviceHeaders($foreign));

        $this->assertSame([null], $this->keys($key));
        $this->assertSame(2, Order::withoutGlobalScopes()->where('client_transaction_id', $key)->count());
    }

    public function test_a_second_till_settling_a_closed_table_gets_already_settled(): void
    {
        $check = $this->sendCoffee();
        $pay = fn () => ['check_version' => $check['version'], 'client_transaction_id' => (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $pay(), $this->h)->assertCreated();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $pay(), $this->h)
            ->assertStatus(409)->assertJsonPath('code', 'ALREADY_SETTLED');
        $this->assertSame(1, Order::count());
    }

    /** XORD-157: the till reads how a bill was really paid from this answer. */
    public function test_a_settle_retried_with_another_tender_answers_the_payment_it_holds(): void
    {
        $check = $this->sendCoffee();
        $card = new TenderType(['name' => 'Card', 'kind' => 'card']);
        $card->restaurant_id = $this->restaurant->id;
        $card->save();
        $key = (string) Str::uuid();
        $pay = fn (TenderType $by, int $version) => $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $version, 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $by->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h);

        // The till's question, at a version no check can be at, takes nothing.
        $pay($card, 2147483647)->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');
        $this->assertSame(0, OrderPayment::count());

        $pay($card, $check['version'])->assertCreated();
        foreach ([$check['version'], 2147483647] as $version) {
            $pay($this->cash, $version)->assertOk()
                ->assertJsonCount(1, 'data.payments')
                ->assertJsonPath('data.payments.0.tender_type_id', $card->id)
                ->assertJsonPath('data.payments.0.amount_minor', $check['total_minor']);
        }
        $this->assertSame(1, OrderPayment::count());
    }

    public function test_settle_refuses_a_wrong_total_a_stale_version_and_unsent_lines(): void
    {
        $check = $this->sendCoffee();
        $base = ['client_transaction_id' => (string) Str::uuid(), 'acting_user_id' => $this->owner->id];

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => $check['version'],
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => 1]]], $this->h)
            ->assertStatus(422)->assertJsonPath('reason', 'payment_total');

        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => 0,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]], $this->h)
            ->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');

        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]], $check['version'])->json();
        $this->postJson("/api/pos/tables/{$this->table->id}/settle", $base + ['check_version' => $draft['version'],
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]]], $this->h)
            ->assertStatus(422)->assertJsonPath('reason', 'unsent_lines');
    }

    public function test_another_tenants_or_branchs_table_is_404(): void
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $foreign = $this->makeTable($other, $otherBranch);

        $sameTenantBranch = new Branch(['name_en' => 'Second', 'code' => 'SEC']);
        $sameTenantBranch->restaurant_id = $this->restaurant->id;
        $sameTenantBranch->save();
        $elsewhere = $this->makeTable($this->restaurant, $sameTenantBranch, '9');

        $this->openShift();
        foreach ([$foreign, $elsewhere] as $t) {
            $this->getJson("/api/pos/tables/{$t->id}/check", $this->h)->assertNotFound();
            $this->ops([['op' => 'guests', 'guests' => 2]], 0, $t->id)->assertNotFound();
        }
        $this->getJson('/api/pos/floor', $this->h)->assertJsonCount(1, 'tables');
    }

    public function test_check_lines_carry_unit_price_and_draft_option_ids(): void
    {
        $this->openShift();
        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 2]])
            ->assertOk()->json();
        $this->assertSame(1000, $draft['lines'][0]['unit_price_minor']);
        $this->assertSame([], $draft['lines'][0]['modifier_ids']);

        $sent = $this->ops([['op' => 'send']], $draft['version'])->assertOk()->json();
        $this->assertSame(1000, $sent['lines'][0]['unit_price_minor']);
        $this->assertSame(2000, $sent['lines'][0]['total_minor']);
    }

    public function test_the_waiter_wire_and_the_till_see_one_check(): void
    {
        $check = $this->sendCoffee();
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)
            ->assertOk()->assertJsonPath('total_minor', $check['total_minor'])->assertJsonPath('lines.0.stage', 'sent');
    }

    public function test_the_acting_user_must_be_a_tenant_user_with_pos_operate(): void
    {
        $this->openShift();
        $stranger = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => 0, 'acting_user_id' => $stranger->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'guests', 'guests' => 2]],
        ], $this->h)->assertStatus(422);
    }

    // ------------------------------------------- QR rounds and long-open tables (XORD-073, XORD-074)

    /** A diner at this table orders [$amount] through the QR menu. */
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

    private function settle(int $version, int $amount, ?string $key = null)
    {
        return $this->postJson("/api/pos/tables/{$this->table->id}/settle", [
            'check_version' => $version, 'client_transaction_id' => $key ?? (string) Str::uuid(),
            'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $amount]],
        ], $this->h);
    }

    private function check(): array
    {
        return $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()->json();
    }

    public function test_a_qr_round_after_a_waiter_round_is_part_of_what_the_till_settles(): void
    {
        $before = $this->sendCoffee(1);
        $this->dinerOrders(5);
        $after = $this->check();

        $this->assertGreaterThan($before['total_minor'], $after['total_minor']);
        $this->assertNotSame($before['version'], $after['version'], 'a QR round changes the check');

        // The till that still holds the older check is told, before it takes money.
        $this->settle($before['version'], $before['total_minor'])->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');
        // The older, lower amount is not enough.
        $this->settle($after['version'], $before['total_minor'])->assertStatus(422)->assertJsonPath('reason', 'payment_total');

        $key = (string) Str::uuid();
        $this->settle($after['version'], $after['total_minor'], $key)->assertCreated();
        $this->settle($after['version'], $after['total_minor'], $key)->assertOk();

        $order = Order::where('client_transaction_id', $key)->sole();
        $this->assertSame($after['total_minor'], (int) $order->total_minor);
        $this->assertSame(1, $order->payments()->count());
        $this->assertSame($after['total_minor'], (int) $order->payments()->sum('amount_minor'));
    }

    public function test_a_table_with_only_qr_rounds_can_be_settled(): void
    {
        $this->openShift();
        $this->dinerOrders(5);
        $check = $this->check();

        $this->assertGreaterThan(0, $check['total_minor']);
        $this->settle($check['version'], $check['total_minor'])->assertCreated();
        $this->assertSame('COMPLETED', strtoupper(Order::sole()->status->value));
    }

    public function test_a_table_with_a_bill_is_never_closed_by_the_clock(): void
    {
        $check = $this->sendCoffee(1);
        TableVisit::where('table_id', $this->table->id)->sole()->forceFill(['opened_at' => now()->subHours(5)])->save();

        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.state', 'open')
            ->assertJsonPath('tables.0.total_minor', $check['total_minor']);

        // The next edit lands on the same visit, and nothing was completed unpaid.
        $next = $this->ops([['op' => 'guests', 'guests' => 3]], $check['version'])->assertOk()->json();
        $this->assertSame($check['visit_id'], $next['visit_id']);
        $this->assertSame('NEW', Order::sole()->status->value);
        $this->assertSame(1, TableVisit::where('table_id', $this->table->id)->count());

        $this->settle($next['version'], $next['total_minor'])->assertCreated();
    }

    public function test_a_table_with_only_a_staff_draft_is_never_closed_by_the_clock(): void
    {
        $this->openShift();
        $draft = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]])->assertOk()->json();
        TableVisit::where('table_id', $this->table->id)->sole()->forceFill(['opened_at' => now()->subHours(5)])->save();

        $again = $this->check();
        $this->assertSame($draft['visit_id'], $again['visit_id']);
        $this->assertCount(1, $again['lines']);
    }

    public function test_where_there_is_a_till_a_qr_only_bill_is_not_closed_by_the_clock_either(): void
    {
        $this->openShift();
        $this->dinerOrders(5);
        $check = $this->check();
        TableVisit::where('table_id', $this->table->id)->sole()->forceFill(['opened_at' => now()->subHours(5)])->save();

        // A second diner order five hours in joins the same bill; nothing was completed unpaid.
        $this->dinerOrders(5);
        $this->assertSame(1, Order::count());
        $this->assertSame('NEW', Order::sole()->status->value);

        $later = $this->check();
        $this->assertSame($check['visit_id'], $later['visit_id']);
        $this->settle($later['version'], $later['total_minor'])->assertCreated();
    }

    public function test_an_old_visit_with_nothing_ordered_is_still_closed_by_the_clock(): void
    {
        $this->openShift();
        $first = $this->ops([['op' => 'guests', 'guests' => 2]])->assertOk()->json();
        TableVisit::where('table_id', $this->table->id)->sole()->forceFill(['opened_at' => now()->subHours(5)])->save();

        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.state', 'free');
        $next = $this->ops([['op' => 'guests', 'guests' => 4]])->assertOk()->json();
        $this->assertNotSame($first['visit_id'], $next['visit_id']);
    }

    // ------------------------------------------------------------ void (2026-11-29)

    // ------------------------------------------- keys belong to one table (XORD-081)

    public function test_a_settle_key_already_used_on_another_table_is_refused_not_a_replay(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $this->settle($check['version'], $check['total_minor'], $key)->assertCreated();

        $other = $this->makeTable($this->restaurant, $this->branch, '2');
        $there = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send']], 0, $other->id)
            ->assertOk()->json();

        $this->postJson("/api/pos/tables/{$other->id}/settle", [
            'check_version' => $there['version'], 'client_transaction_id' => $key, 'acting_user_id' => $this->owner->id,
            'payments' => [['tender_type_id' => $this->cash->id, 'amount_minor' => $there['total_minor']]],
        ], $this->h)->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');

        $this->assertSame('OPEN', TableVisit::where('table_id', $other->id)->sole()->status->value);
        $this->assertSame(1, OrderPayment::count());
    }

    public function test_a_settle_key_of_a_plain_till_sale_does_not_pass_for_a_settled_table(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => $key, 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => 2, 'name_snapshot' => 'Coffee']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $check['total_minor']]],
        ], $this->h)->assertCreated();

        $this->settle($check['version'], $check['total_minor'], $key)
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        $this->assertSame('OPEN', TableVisit::where('table_id', $this->table->id)->sole()->status->value);
    }

    public function test_an_op_key_already_used_on_another_table_is_refused_not_a_duplicate(): void
    {
        $this->openShift();
        $key = (string) Str::uuid();
        $body = ['base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => $key, 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]]];
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", $body, $this->h)->assertOk();

        $other = $this->makeTable($this->restaurant, $this->branch, '2');
        $this->postJson("/api/pos/tables/{$other->id}/ops", $body, $this->h)
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        $this->assertSame(0, TableVisit::where('table_id', $other->id)->count());
    }

    public function test_two_ops_with_one_id_in_a_batch_are_refused_not_answered_duplicate(): void
    {
        $this->openShift();
        $key = (string) Str::uuid();
        $this->postJson("/api/pos/tables/{$this->table->id}/ops", ['base_version' => 0, 'acting_user_id' => $this->owner->id,
            'ops' => [
                ['client_op_id' => $key, 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1],
                ['client_op_id' => $key, 'op' => 'send'],
            ]], $this->h)->assertStatus(422);

        $this->assertSame(0, DB::table('pos_table_ops')->count());
        $this->assertSame(0, Order::count());
    }

    public function test_settle_refuses_a_visit_with_more_than_one_open_order(): void
    {
        // No path of the table check makes a second open order; one is put
        // there directly, as a race or a till sale left unpaid on the visit would.
        $check = $this->sendCoffee();
        $first = Order::sole();
        $second = $first->replicate(['order_number']);
        $second->restaurant_id = $first->restaurant_id;
        $second->table_visit_id = $first->table_visit_id;
        $second->status = 'NEW';
        $second->save();

        $this->settle($check['version'], $check['total_minor'])
            ->assertStatus(422)->assertJsonPath('reason', 'multiple_open_orders');

        $this->assertSame(2, Order::where('status', 'NEW')->count());
        $this->assertSame(0, OrderPayment::count());
        $this->assertSame('OPEN', TableVisit::where('table_id', $this->table->id)->sole()->status->value);
    }

    /** A plain till sale (§006) rung up against the table, paid with $paid (null: no payment). */
    private function tillSale(?int $paid, int $qty = 1): Order
    {
        $id = $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id, 'order_type' => 'dine_in',
            'table_id' => $this->table->id, 'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->coffee->id, 'quantity' => $qty, 'name_snapshot' => 'Coffee']],
            'payments' => $paid === null ? [] : [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $paid]],
        ], $this->h)->assertCreated()->json('data.id');

        return Order::findOrFail($id);
    }

    public function test_an_underpaid_till_sale_at_a_seated_table_is_not_the_tables_bill(): void
    {
        // XORD-084: the server re-prices a till sale; one paid at an older,
        // lower price stays open. It must not join the waiter's running bill.
        $check = $this->sendCoffee();
        $sale = $this->tillSale(1);

        $this->assertNull($sale->table_visit_id);
        $this->assertSame($this->table->id, $sale->table_id);
        $this->assertSame('NEW', $sale->status->value);
        $this->assertSame($check['total_minor'], $this->check()['total_minor']);

        $this->settle($check['version'], $check['total_minor'])->assertCreated();

        $sale->refresh();
        $this->assertSame('NEW', $sale->status->value);
        $this->assertSame(1, $sale->payments()->count());
        $this->assertSame('CLOSED', TableVisit::where('table_id', $this->table->id)->sole()->status->value);
    }

    public function test_voiding_a_table_leaves_an_unpaid_till_sale_open(): void
    {
        $check = $this->sendCoffee();
        $sale = $this->tillSale(null);

        $this->void($check['version'])->assertOk()->assertJsonPath('result', 'applied');

        $this->assertSame('NEW', $sale->refresh()->status->value);
        $this->assertNull($sale->cancelled_at);
    }

    public function test_a_fully_paid_till_sale_at_a_seated_table_is_still_linked_and_completed(): void
    {
        // Regression guard: passes before and after XORD-084.
        $this->sendCoffee();
        $total = $this->tillSale(null)->total_minor;
        $sale = $this->tillSale($total);

        $this->assertSame(TableVisit::where('table_id', $this->table->id)->sole()->id, $sale->table_visit_id);
        $this->assertSame('COMPLETED', $sale->status->value);
    }

    public function test_settle_refuses_a_visit_whose_only_open_order_is_a_till_sale(): void
    {
        // A row linked before XORD-084: the visit's only NEW order carries a
        // till key. It is not the table's bill; settling it would overwrite
        // its key and invoice number.
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        Order::sole()->forceFill(['client_transaction_id' => $key, 'invoice_number' => 'T-1'])->save();

        $this->settle($check['version'], $check['total_minor'])
            ->assertStatus(422)->assertJsonPath('reason', 'nothing_to_settle');

        $order = Order::sole();
        $this->assertSame($key, $order->client_transaction_id);
        $this->assertSame('T-1', $order->invoice_number);
        $this->assertSame('NEW', $order->status->value);
        $this->assertSame(0, $order->payments()->count());
        $this->assertSame('OPEN', TableVisit::where('table_id', $this->table->id)->sole()->status->value);
    }

    public function test_a_diners_qr_round_after_an_unpaid_till_sale_lands_on_the_visits_own_order(): void
    {
        // The visit is open with a waiter draft only; no order yet.
        $this->openShift();
        $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1]])->assertOk();
        $sale = $this->tillSale(null);

        $this->dinerOrders(5.00);

        $this->assertSame(1, $sale->refresh()->rounds()->count());
        $qr = Order::where('id', '!=', $sale->id)->sole();
        $this->assertSame(TableVisit::where('table_id', $this->table->id)->sole()->id, $qr->table_visit_id);
    }

    public function test_an_unpaid_till_sale_at_a_seated_table_can_be_completed_from_the_dashboard(): void
    {
        $this->sendCoffee();
        $sale = $this->tillSale(null);
        $other = $this->tillSale(null);

        $this->actingAs($this->owner)->patchJson("/api/dashboard/orders/{$sale->id}/status", ['status' => 'COMPLETED'])
            ->assertOk();
        $this->actingAs($this->owner)->patchJson("/api/dashboard/orders/{$other->id}/status", ['status' => 'CANCELLED'])
            ->assertOk();
        $this->assertSame('COMPLETED', $sale->refresh()->status->value);
        $this->assertSame('CANCELLED', $other->refresh()->status->value);
    }

    private function void(int $version, array $extra = [], ?int $table = null)
    {
        return $this->postJson('/api/pos/tables/'.($table ?? $this->table->id).'/void', $extra + [
            'client_op_id' => (string) Str::uuid(), 'base_version' => $version,
            'acting_user_id' => $this->owner->id, 'reason' => 'guest left',
        ], $this->h);
    }

    public function test_void_cancels_the_sent_round_closes_the_visit_and_frees_the_table(): void
    {
        $check = $this->sendCoffee();

        $this->void($check['version'])->assertOk()->assertJsonPath('result', 'applied');

        $order = Order::sole();
        $this->assertSame('CANCELLED', $order->status->value);
        $this->assertSame('guest left', $order->cancellation_reason);
        $this->assertNotNull($order->cancelled_at);
        $this->assertSame(TableVisitStatus::CANCELLED->value, TableVisit::where('table_id', $this->table->id)->sole()->status->value);
        $this->assertSame(0, $order->payments()->count());
        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.state', 'free');
    }

    public function test_a_retried_void_is_a_duplicate_and_never_touches_the_next_visit(): void
    {
        $check = $this->sendCoffee();
        $key = (string) Str::uuid();
        $this->void($check['version'], ['client_op_id' => $key])->assertOk();

        // The table is seated again before the retry arrives.
        $next = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send']])
            ->assertOk()->json();

        $this->void($check['version'], ['client_op_id' => $key])
            ->assertOk()->assertJsonPath('result', 'duplicate')->assertJsonPath('version', $next['version']);
        $this->assertSame(1, Order::where('status', 'NEW')->count());
    }

    public function test_void_refuses_a_stale_version_and_an_already_closed_table(): void
    {
        $check = $this->sendCoffee();
        $this->void(0)->assertStatus(409)->assertJsonPath('code', 'CHECK_CHANGED');
        $this->assertSame('NEW', Order::sole()->status->value);

        $this->void($check['version'])->assertOk();
        $this->void($check['version'])->assertStatus(409)->assertJsonPath('code', 'ALREADY_CLOSED');
    }

    public function test_void_needs_pos_void_and_an_open_shift(): void
    {
        $check = $this->sendCoffee();
        $role = new Role(['name' => 'Cashier']);
        $role->restaurant_id = $this->restaurant->id;
        $role->forceFill(['capabilities' => ['pos.operate']])->save(); // no pos.void
        $cashier = User::factory()->staff($this->restaurant->id, $role->id)->create();

        $this->void($check['version'], ['acting_user_id' => $cashier->id])
            ->assertForbidden()->assertJsonPath('code', 'POS_CAPABILITY_MISSING');
        $this->assertSame('NEW', Order::sole()->status->value);
    }

    public function test_a_suspended_users_id_authorises_nothing_at_a_table(): void
    {
        // XORD-080: the till names the acting user; a dismissed manager's id
        // must not still carry pos.void, as it does not on an order.
        $check = $this->sendCoffee();
        $role = new Role(['name' => 'Manager']);
        $role->restaurant_id = $this->restaurant->id;
        $role->forceFill(['capabilities' => ['pos.operate', 'pos.void']])->save();
        $gone = User::factory()->staff($this->restaurant->id, $role->id)->create();
        $gone->forceFill(['status' => UserStatus::SUSPENDED])->save();

        $this->void($check['version'], ['acting_user_id' => $gone->id])->assertStatus(422);
        $this->assertSame('NEW', Order::sole()->status->value);

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $check['version'], 'acting_user_id' => $gone->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'guests', 'guests' => 3]],
        ], $this->h)->assertStatus(422);
    }

    public function test_void_validates_its_body(): void
    {
        $this->openShift();
        $this->postJson("/api/pos/tables/{$this->table->id}/void", ['base_version' => 0], $this->h)->assertStatus(422);
        $this->void(0, ['reason' => ''])->assertStatus(422);
        $this->void(0, ['client_op_id' => 'not-a-uuid'])->assertStatus(422);
    }

    public function test_void_of_another_tenants_or_branchs_table_is_404(): void
    {
        $other = Restaurant::factory()->create(['currency' => 'EGP']);
        $otherBranch = new Branch(['name_en' => 'X', 'code' => 'X']);
        $otherBranch->restaurant_id = $other->id;
        $otherBranch->save();
        $foreign = $this->makeTable($other, $otherBranch);

        $this->openShift();
        $this->void(0, [], $foreign->id)->assertNotFound();
    }

    public function test_a_void_key_already_used_on_another_table_is_refused_not_a_duplicate(): void
    {
        $check = $this->sendCoffee();
        $other = $this->makeTable($this->restaurant, $this->branch, '2');
        $key = (string) Str::uuid();
        $this->void($check['version'], ['client_op_id' => $key])->assertOk();

        $this->void(0, ['client_op_id' => $key], $other->id)->assertStatus(422);
    }

    // ------------------------------------------------- visit fence (2026-11-29)

    public function test_the_check_names_its_visit(): void
    {
        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->assertOk()->assertJsonPath('visit_id', null);

        $check = $this->sendCoffee();

        $this->assertSame(TableVisit::where('table_id', $this->table->id)->sole()->id, $check['visit_id']);
        $this->getJson('/api/pos/floor', $this->h)->assertJsonPath('tables.0.visit_id', $check['visit_id']);
    }

    public function test_edits_queued_for_a_closed_visit_never_land_on_the_next_one(): void
    {
        $first = $this->sendCoffee();
        $this->void($first['version'])->assertOk();

        // New guests, and their check reaches the same version number.
        $next = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send']])
            ->assertOk()->json();
        $this->assertSame($first['version'], $next['version']);
        $this->assertNotSame($first['visit_id'], $next['visit_id']);

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $first['version'], 'visit_id' => $first['visit_id'], 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 5]],
        ], $this->h)->assertStatus(409)->assertJsonPath('code', 'VISIT_CLOSED')->assertJsonPath('check.visit_id', $next['visit_id']);

        $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)
            ->assertJsonPath('version', $next['version'])->assertJsonCount(1, 'lines');
    }

    public function test_the_visit_fence_refuses_a_table_with_no_open_visit_and_lets_the_right_one_through(): void
    {
        $first = $this->sendCoffee();

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $first['version'], 'visit_id' => $first['visit_id'], 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'guests', 'guests' => 3]],
        ], $this->h)->assertOk()->assertJsonPath('guests', 3);

        $now = $this->getJson("/api/pos/tables/{$this->table->id}/check", $this->h)->json();
        $this->void($now['version'])->assertOk();

        $this->postJson("/api/pos/tables/{$this->table->id}/ops", [
            'base_version' => $now['version'], 'visit_id' => $first['visit_id'], 'acting_user_id' => $this->owner->id,
            'ops' => [['client_op_id' => (string) Str::uuid(), 'op' => 'guests', 'guests' => 2]],
        ], $this->h)->assertStatus(409)->assertJsonPath('code', 'VISIT_CLOSED');
        $this->assertSame(1, TableVisit::where('table_id', $this->table->id)->count());
    }

    public function test_a_void_for_a_closed_visit_never_voids_the_next_guests(): void
    {
        $first = $this->sendCoffee();
        $this->void($first['version'])->assertOk();
        $next = $this->ops([['op' => 'add', 'product_id' => $this->coffee->id, 'modifier_ids' => [], 'qty' => 1], ['op' => 'send']])
            ->assertOk()->json();

        $this->void($next['version'], ['visit_id' => $first['visit_id']])
            ->assertStatus(409)->assertJsonPath('code', 'VISIT_CLOSED');
        $this->assertSame(1, Order::where('status', 'NEW')->count());

        $this->void($next['version'], ['visit_id' => $next['visit_id']])->assertOk()->assertJsonPath('result', 'applied');
    }
}
