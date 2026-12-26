<?php

namespace Tests\Feature\Pos;

use App\Models\Branch;
use App\Models\Category;
use App\Models\DiningArea;
use App\Models\DiningTable;
use App\Models\MenuItem;
use App\Models\Restaurant;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * XORD-077: a branch that ever traded keeps its money records. Deleting it
 * would cascade away its shifts, cash movements, refunds, invoice counter and
 * tills, so it is refused and the owner is told to deactivate it instead.
 *
 * One real trading flow runs through the till API on the main branch; each
 * test then moves exactly one kind of record to a second branch, so each rule
 * of the guard is proven on its own.
 */
class BranchDeleteGuardTest extends PosTestCase
{
    private Branch $zamalek;

    private string $token;

    private array $order;

    protected function setUp(): void
    {
        parent::setUp();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id, 'price' => 100.00, 'discounted_price' => null,
        ]);
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();

        $this->zamalek = new Branch(['name_en' => 'Zamalek', 'code' => 'ZAM', 'supported_order_types' => ['takeaway']]);
        $this->zamalek->restaurant_id = $this->restaurant->id;
        $this->zamalek->save();

        $this->token = $this->claimTerminal()['token'];
        $h = $this->deviceHeaders($this->token);
        $shift = (string) Str::uuid();
        $this->postJson('/api/pos/shifts', [
            'client_transaction_id' => $shift, 'branch_id' => $this->branch->id,
            'opened_at' => '2026-09-22T07:00:00+02:00', 'opening_float_minor' => 0,
        ], $h)->assertSuccessful();
        $this->postJson('/api/pos/cash-movements', [
            'client_transaction_id' => (string) Str::uuid(), 'shift_client_id' => $shift,
            'direction' => 'in', 'amount_minor' => 1000, 'reason' => 'float', 'occurred_at' => '2026-09-22T07:30:00+02:00',
        ], $h)->assertCreated();
        $this->order = $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id, 'order_type' => 'takeaway',
            'created_at' => '2026-09-22T08:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'menu_item_id' => $burger->id, 'quantity' => 2, 'name_snapshot' => 'Burger']],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $cash->id, 'amount_minor' => 20000]],
        ], $h)->assertCreated()->json('data');
        $this->postJson('/api/pos/refunds', [
            'client_transaction_id' => (string) Str::uuid(), 'order_id' => $this->order['client_transaction_id'],
            'kind' => 'refund', 'reason' => 'cold', 'occurred_at' => '2026-09-22T09:00:00+02:00',
            'lines' => [['client_line_id' => 'L1', 'quantity' => 1, 'amount_minor' => 10000]],
            'tenders' => [['tender_type_id' => $cash->id, 'amount_minor' => 10000]],
        ], $h)->assertCreated();
        $this->app['auth']->forgetGuards();
    }

    /** Move this table's rows of the main branch to Zamalek, then try to delete Zamalek. */
    private function moveAndDelete(string $table)
    {
        $moved = DB::table($table)->where('branch_id', $this->branch->id)->update(['branch_id' => $this->zamalek->id]);
        $this->assertGreaterThan(0, $moved, "no {$table} row to move");

        return $this->actingAs($this->owner)->deleteJson("/api/dashboard/branches/{$this->zamalek->id}");
    }

    private function assertRefusedAndKept(string $table, $response): void
    {
        $response->assertStatus(409)->assertJsonPath('message', __('xorder.messages.branch_has_sales'));
        $this->assertNotNull(Branch::find($this->zamalek->id));
        $this->assertGreaterThan(0, DB::table($table)->where('branch_id', $this->zamalek->id)->count());
    }

    public function test_a_branch_with_an_order_cannot_be_deleted(): void
    {
        $this->assertRefusedAndKept('orders', $this->moveAndDelete('orders'));
    }

    public function test_a_branch_with_a_shift_cannot_be_deleted_and_keeps_its_cash_movements(): void
    {
        $this->assertRefusedAndKept('pos_shifts', $this->moveAndDelete('pos_shifts'));
        $this->assertSame(1, DB::table('pos_cash_movements')->count());
    }

    public function test_a_branch_with_a_cash_movement_cannot_be_deleted(): void
    {
        $this->assertRefusedAndKept('pos_cash_movements', $this->moveAndDelete('pos_cash_movements'));
    }

    public function test_a_branch_with_a_refund_cannot_be_deleted(): void
    {
        $this->assertRefusedAndKept('pos_refunds', $this->moveAndDelete('pos_refunds'));
        $this->assertSame(1, DB::table('pos_refund_lines')->count());
    }

    public function test_a_branch_with_an_invoice_counter_cannot_be_deleted(): void
    {
        $this->assertRefusedAndKept('invoice_sequences', $this->moveAndDelete('invoice_sequences'));
    }

    public function test_a_branch_with_a_till_cannot_be_deleted_even_a_revoked_one(): void
    {
        DB::table('pos_terminals')->update(['revoked_at' => now()]);
        $this->assertRefusedAndKept('pos_terminals', $this->moveAndDelete('pos_terminals'));
    }

    public function test_a_branch_that_never_traded_is_still_deleted_with_its_tables(): void
    {
        // Regression guard: passes before and after XORD-077.
        $area = new DiningArea(['branch_id' => $this->zamalek->id, 'name_en' => 'Garden', 'is_active' => true]);
        $area->restaurant_id = $this->restaurant->id;
        $area->save();
        $t = new DiningTable(['dining_area_id' => $area->id, 'label' => 'G1', 'seats_count' => 2, 'is_active' => true,
            'public_token' => DiningTable::generateToken(), 'qr_generated_at' => now()]);
        $t->restaurant_id = $this->restaurant->id;
        $t->branch_id = $this->zamalek->id;
        $t->save();

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/branches/{$this->zamalek->id}")->assertOk();
        $this->assertNull(Branch::find($this->zamalek->id));
        $this->assertSame(0, DiningTable::where('branch_id', $this->zamalek->id)->count());
    }

    public function test_another_restaurants_branch_is_404_not_409(): void
    {
        DB::table('orders')->update(['branch_id' => $this->zamalek->id]);
        $stranger = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();

        $this->actingAs($stranger)->deleteJson("/api/dashboard/branches/{$this->zamalek->id}")->assertNotFound();
        $this->assertNotNull(Branch::withoutGlobalScopes()->find($this->zamalek->id));
    }
}
