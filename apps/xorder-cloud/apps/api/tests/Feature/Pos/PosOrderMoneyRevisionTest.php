<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Order;
use App\Models\PosMoneyRevision;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\Restaurant;
use App\Models\TaxRule;
use App\Services\PosMoneyRevisions;
use Illuminate\Support\Carbon;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;

/**
 * tax-change-safety stage 3: a counter sale is priced with the money revision
 * its till's shift opened with, within the abuse bound; an older till that
 * names none is priced as before.
 */
class PosOrderMoneyRevisionTest extends PosTestCase
{
    private MenuItem $burger;

    private string $token;

    private PosTerminal $terminal;

    private TaxRule $vat;

    protected function setUp(): void
    {
        parent::setUp();
        Carbon::setTestNow('2026-12-27 10:00:00');

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $this->burger = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id,
            'category_id' => $category->id,
            'price' => 100.00,
            'discounted_price' => null,
        ]);

        // Revision 1: VAT 14% added on top.
        $this->vat = new TaxRule(['name' => 'VAT', 'rate_bp' => 1400, 'mode' => 'exclusive']);
        $this->vat->restaurant_id = $this->restaurant->id;
        $this->vat->save();

        ['token' => $this->token, 'terminal' => $this->terminal] = $this->claimTerminal();
    }

    protected function tearDown(): void
    {
        Carbon::setTestNow();
        parent::tearDown();
    }

    /** Revision 2: the same VAT, now included in prices. */
    private function switchToInclusive(): void
    {
        $this->vat->update(['mode' => 'inclusive']);
    }

    private function shift(string $openedAt, ?string $receivedAt = null): string
    {
        $shift = new PosShift;
        $shift->forceFill([
            'restaurant_id' => $this->restaurant->id,
            'branch_id' => $this->branch->id,
            'pos_terminal_id' => $this->terminal->id,
            'client_transaction_id' => $id = (string) Str::uuid(),
            'opened_at' => Carbon::parse($openedAt),
            // When the platform heard of it: by default as it opened.
            'received_at' => Carbon::parse($receivedAt ?? $openedAt),
            'status' => PosShift::STATUS_OPEN,
        ])->save();

        return $id;
    }

    private function sell(array $extra = []): TestResponse
    {
        return $this->postJson('/api/pos/orders', array_merge([
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => '2026-12-27T10:00:00+02:00',
            'lines' => [['menu_item_id' => $this->burger->id, 'quantity' => 1, 'name_snapshot' => 'Burger']],
            'payments' => [],
        ], $extra), $this->deviceHeaders($this->token));
    }

    public function test_an_older_till_that_names_no_revision_is_priced_with_the_live_rules(): void
    {
        $this->switchToInclusive();

        $body = $this->sell()->assertCreated()->json('data');

        $this->assertSame(10000, $body['totals']['total_minor'], 'inclusive: VAT inside the 100.00');
        $this->assertSame(1228, $body['totals']['tax_minor']);
        $this->assertNull(Order::withoutGlobalScopes()->latest('id')->first()->money_revision);
    }

    public function test_the_current_revision_is_stored_on_the_sale(): void
    {
        $shift = $this->shift('2026-12-27 09:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated();

        $order = Order::withoutGlobalScopes()->latest('id')->first();
        $this->assertSame(1, (int) $order->money_revision);
        $this->assertSame(11400, (int) $order->total_minor);
        $this->assertArrayNotHasKey('price_source', $order->pos_meta);
    }

    public function test_a_shift_that_opened_before_a_switch_keeps_the_old_prices(): void
    {
        $shift = $this->shift('2026-12-27 09:00:00');
        Carbon::setTestNow('2026-12-27 09:30:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 10:00:00');

        $body = $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated()->json('data');

        $this->assertSame(11400, $body['totals']['total_minor'], 'still VAT on top, as the shift opened with');
        $this->assertFalse($body['totals_mismatch']);
        $order = Order::withoutGlobalScopes()->latest('id')->first();
        $this->assertSame(1, (int) $order->money_revision);
        $this->assertArrayNotHasKey('price_source', $order->pos_meta);

        // The next shift, on the new settings.
        $next = $this->shift('2026-12-27 11:00:00');
        $this->sell(['shift_client_id' => $next, 'money_revision' => 2])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 10000);
    }

    public function test_past_48_hours_the_old_prices_are_kept_and_the_sale_flagged(): void
    {
        $shift = $this->shift('2026-12-27 09:00:00');
        Carbon::setTestNow('2026-12-27 09:30:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-29 10:00:00'); // the till was offline two days

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 11400);

        $order = Order::withoutGlobalScopes()->latest('id')->first();
        $this->assertSame('earlier_money_revision', $order->pos_meta['price_source']);
    }

    public function test_a_revision_replaced_before_the_shift_opened_is_refused(): void
    {
        Carbon::setTestNow('2026-12-27 08:00:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 10:00:00');
        $shift = $this->shift('2026-12-27 09:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])
            ->assertStatus(422)->assertJsonPath('code', 'VALIDATION_FAILED');
        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    public function test_the_till_clock_offset_widens_the_bound(): void
    {
        $this->terminal->forceFill(['clock_offset_seconds' => -1800])->save();
        Carbon::setTestNow('2026-12-27 08:45:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 10:00:00');
        // The till's clock runs 30 minutes ahead: it says 09:00 for 08:30.
        $shift = $this->shift('2026-12-27 09:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 11400);
    }

    public function test_another_restaurants_revision_is_refused(): void
    {
        $other = Restaurant::factory()->create();
        foreach ([1, 2, 3] as $n) {
            $row = new PosMoneyRevision;
            $row->forceFill(['restaurant_id' => $other->id, 'revision' => $n, 'rules' => ['tax_rules' => [], 'charges' => []]])->save();
        }

        $this->sell(['money_revision' => 3])->assertStatus(422);
        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    public function test_a_superseded_revision_on_a_sale_with_an_unknown_shift_is_priced_live(): void
    {
        $this->switchToInclusive();

        $this->sell(['shift_client_id' => (string) Str::uuid(), 'money_revision' => 1])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 10000);
        $this->assertSame(2, (int) Order::withoutGlobalScopes()->latest('id')->first()->money_revision);
    }

    public function test_a_closed_shift_bounds_nothing_and_the_sale_is_priced_live(): void
    {
        // Security review 2026-12-27: a closed shift could be named for ever
        // to reach any revision replaced since it opened.
        $shift = $this->shift('2026-12-01 09:00:00');
        PosShift::withoutGlobalScopes()->where('client_transaction_id', $shift)->update(['status' => PosShift::STATUS_CLOSED]);
        Carbon::setTestNow('2026-12-27 09:30:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 10:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 10000);
        $this->assertSame(2, (int) Order::withoutGlobalScopes()->latest('id')->first()->money_revision);
    }

    public function test_a_till_cannot_widen_the_bound_with_a_huge_clock_offset(): void
    {
        $this->terminal->forceFill(['clock_offset_seconds' => 2_000_000_000])->save();
        Carbon::setTestNow('2026-12-27 08:00:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 10:00:00');
        $shift = $this->shift('2026-12-27 09:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertStatus(422);
    }

    public function test_a_backdated_shift_is_clamped_to_a_day_before_the_platform_heard_of_it(): void
    {
        Carbon::setTestNow('2026-12-20 08:00:00');
        $this->switchToInclusive(); // revision 1 replaced a week ago
        Carbon::setTestNow('2026-12-27 10:00:00');
        // The till claims the shift opened a month ago; the platform heard of it today.
        $shift = $this->shift('2026-11-27 09:00:00', receivedAt: '2026-12-27 09:00:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertStatus(422);
        $this->assertSame(0, Order::withoutGlobalScopes()->count());
    }

    public function test_an_honest_offline_shift_reported_late_keeps_its_prices(): void
    {
        // Opened at 09:00 offline, the switch at 09:30, the shift reaches the
        // platform at 15:00 (within a day): the old prices stand.
        $shift = $this->shift('2026-12-27 09:00:00', receivedAt: '2026-12-27 15:00:00');
        Carbon::setTestNow('2026-12-27 09:30:00');
        $this->switchToInclusive();
        Carbon::setTestNow('2026-12-27 15:01:00');

        $this->sell(['shift_client_id' => $shift, 'money_revision' => 1])->assertCreated()
            ->assertJsonPath('data.totals.total_minor', 11400);
    }

    public function test_a_revision_prices_exactly_as_the_same_rows_live(): void
    {
        $live = $this->sell()->assertCreated()->json('data.totals');
        $pinned = $this->sell(['money_revision' => 1])->assertCreated()->json('data.totals');

        $this->assertSame($live, $pinned);
        $this->assertSame(
            app(PosMoneyRevisions::class)->snapshot($this->restaurant->id),
            app(PosMoneyRevisions::class)->current($this->restaurant->id)->rules,
        );
    }
}
