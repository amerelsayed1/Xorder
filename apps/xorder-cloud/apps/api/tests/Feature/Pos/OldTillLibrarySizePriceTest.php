<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Option;
use App\Models\TenderType;
use Illuminate\Support\Str;

/**
 * XORD-076 — a till that predates per-item size prices (POS-BE-037) charges a
 * shared size at its LIBRARY price, because it ignores `option_overrides`. The
 * platform used to price the line from the item's own row: a cheaper item was
 * refused (payments above the total), a dearer one stored underpaid, and a
 * size the item no longer sells refused ("Option does not apply").
 *
 * Decision: a counter sale's line is honoured at the library price when, and
 * only when, the till's `unit_price_minor` equals the figure the SERVER
 * derives for the same options over the library groups. It is marked
 * `price_source: library_price`. Any other figure keeps today's behaviour.
 */
class OldTillLibrarySizePriceTest extends PosTestCase
{
    private int $groupId;

    private int $small;

    private int $medium;

    private MenuItem $latte;

    private TenderType $cash;

    private string $token;

    protected function setUp(): void
    {
        parent::setUp();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);

        // Library size group: Small 20.00, Medium 25.00.
        $this->groupId = $this->actingAs($this->owner)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Size', 'name_ar' => 'الحجم', 'is_variant' => true,
            'options' => [
                ['name_en' => 'Small', 'name_ar' => 'صغير', 'price' => 20],
                ['name_en' => 'Medium', 'name_ar' => 'وسط', 'price' => 25],
            ],
        ])->assertCreated()->json('data.id');

        [$this->small, $this->medium] = Option::where('option_group_id', $this->groupId)
            ->orderBy('sort_order')->pluck('id')->all();

        $this->latte = MenuItem::factory()->create([
            'restaurant_id' => $this->restaurant->id, 'category_id' => $category->id,
            'name_en' => 'Latte', 'price' => 1, 'discounted_price' => null, 'is_available' => true,
        ]);

        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $this->cash = $cash;

        $this->token = $this->claimTerminal()['token'];
    }

    /** The owner's per-item size prices, through the dashboard as the editor sends them. */
    private function priceLatte(array $optionPrices): void
    {
        $this->actingAs($this->owner)->putJson("/api/dashboard/items/{$this->latte->id}", [
            'option_groups' => [['ref' => 'shared', 'option_group_id' => $this->groupId, 'option_prices' => $optionPrices]],
        ])->assertOk();
        $this->app['auth']->forgetGuards();
    }

    /** A counter sale as the till's outbox sends it: one line, paid in full at what the till charged. */
    private function sell(array $optionIds, ?int $unitMinor, int $paidMinor, array $lineExtra = [])
    {
        $line = ['menu_item_id' => $this->latte->id, 'quantity' => 1, 'name_snapshot' => 'Latte', 'option_ids' => $optionIds]
            + ($unitMinor === null ? [] : ['unit_price_minor' => $unitMinor]) + $lineExtra;

        return $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => '2026-12-15T08:00:00+02:00',
            'lines' => [$line],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => $paidMinor]],
        ], $this->deviceHeaders($this->token));
    }

    public function test_an_old_till_selling_a_size_the_item_prices_lower_is_accepted_at_what_it_charged(): void
    {
        $this->priceLatte([['option_id' => $this->small, 'price' => 15]]);

        // The till charged the library Small (20.00) and took 20.00.
        $body = $this->sell([$this->small], 2000, 2000)->assertCreated()->json('data');

        $this->assertSame(2000, $body['totals']['total_minor']);
        $this->assertSame(2000, $body['lines'][0]['unit_price_minor']);
        $this->assertSame('library_price', $body['lines'][0]['price_source']);
        $this->assertSame('PAID', $body['settlement_status']);
    }

    public function test_an_old_till_selling_a_size_the_item_prices_higher_is_paid_not_underpaid(): void
    {
        $this->priceLatte([['option_id' => $this->medium, 'price' => 35]]);

        $body = $this->sell([$this->medium], 2500, 2500)->assertCreated()->json('data');

        $this->assertSame(2500, $body['totals']['total_minor']);
        $this->assertSame('library_price', $body['lines'][0]['price_source']);
        $this->assertSame('PAID', $body['settlement_status']);
    }

    public function test_an_old_till_selling_a_size_the_item_no_longer_sells_is_accepted_at_the_library_price(): void
    {
        $this->priceLatte([['option_id' => $this->medium, 'is_offered' => false]]);

        $body = $this->sell([$this->medium], 2500, 2500)->assertCreated()->json('data');

        $this->assertSame(2500, $body['totals']['total_minor']);
        $this->assertSame(['Medium'], $body['lines'][0]['options']);
        $this->assertSame('library_price', $body['lines'][0]['price_source']);
    }

    public function test_an_untouched_add_priced_at_the_library_default_size_is_honoured(): void
    {
        $this->priceLatte([['option_id' => $this->small, 'price' => 15]]);

        // No size sent: an old till derives the product price from the
        // library's default size (Small 20.00); the server's default is 15.00.
        $body = $this->sell([], 2000, 2000)->assertCreated()->json('data');

        $this->assertSame(2000, $body['totals']['total_minor']);
        $this->assertSame('library_price', $body['lines'][0]['price_source']);
    }

    public function test_add_ons_and_quantity_are_part_of_the_figure_the_till_must_match(): void
    {
        $extras = $this->actingAs($this->owner)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Extras', 'name_ar' => 'إضافات', 'is_variant' => false,
            'options' => [['name_en' => 'Shot', 'name_ar' => 'شوت', 'price' => 5]],
        ])->assertCreated()->json('data.id');
        $shot = Option::where('option_group_id', $extras)->value('id');
        $this->actingAs($this->owner)->putJson("/api/dashboard/items/{$this->latte->id}", [
            'option_groups' => [
                ['ref' => 'shared', 'option_group_id' => $this->groupId, 'option_prices' => [['option_id' => $this->small, 'price' => 15]]],
                ['ref' => 'shared', 'option_group_id' => $extras],
            ],
        ])->assertOk();
        $this->app['auth']->forgetGuards();

        // Library Small 20.00 + Shot 5.00 = 25.00 a unit, two of them.
        $body = $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(), 'branch_id' => $this->branch->id,
            'order_type' => 'takeaway', 'created_at' => '2026-12-15T08:00:00+02:00',
            'lines' => [['menu_item_id' => $this->latte->id, 'quantity' => 2, 'name_snapshot' => 'Latte',
                'option_ids' => [$this->small, $shot], 'unit_price_minor' => 2500]],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $this->cash->id, 'amount_minor' => 5000]],
        ], $this->deviceHeaders($this->token))->assertCreated()->json('data');

        $this->assertSame(5000, $body['totals']['total_minor']);
        $this->assertSame('library_price', $body['lines'][0]['price_source']);
        $this->assertSame('PAID', $body['settlement_status']);

        // The library size without the add-on is not the figure: server price.
        $this->assertSame('server', $this->sell([$this->small, $shot], 2000, 2000)->assertCreated()->json('data.lines.0.price_source'));
    }

    public function test_a_current_till_charging_the_items_own_price_is_priced_by_the_server_as_before(): void
    {
        $this->priceLatte([['option_id' => $this->small, 'price' => 15]]);

        $body = $this->sell([$this->small], 1500, 1500)->assertCreated()->json('data');

        $this->assertSame(1500, $body['totals']['total_minor']);
        $this->assertSame('server', $body['lines'][0]['price_source']);
    }

    public function test_any_other_figure_from_the_till_is_not_honoured(): void
    {
        $this->priceLatte([
            ['option_id' => $this->small, 'price' => 15],
            ['option_id' => $this->medium, 'is_offered' => false],
        ]);

        // Neither the item's nor the library's price: the server's figure stands.
        $body = $this->sell([$this->small], 1000, 1000)->assertCreated()->json('data');
        $this->assertSame(1500, $body['totals']['total_minor']);
        $this->assertSame('server', $body['lines'][0]['price_source']);

        // No asserted unit price at all: unchanged.
        $this->assertSame('server', $this->sell([$this->small], null, 1500)->assertCreated()->json('data.lines.0.price_source'));

        // An unsold size at a made-up price is still refused, as before.
        $this->sell([$this->medium], 999, 999)->assertStatus(422);
    }

    public function test_an_item_without_its_own_size_prices_is_untouched(): void
    {
        $this->actingAs($this->owner)->putJson("/api/dashboard/items/{$this->latte->id}", [
            'option_groups' => [['ref' => 'shared', 'option_group_id' => $this->groupId]],
        ])->assertOk();
        $this->app['auth']->forgetGuards();

        // A stale figure on an item with no per-item rows is the old mismatch
        // behaviour: server price, flagged, never the till's number.
        $body = $this->sell([$this->small], 1800, 1800)->assertCreated()->json('data');
        $this->assertSame(2000, $body['totals']['total_minor']);
        $this->assertSame('server', $body['lines'][0]['price_source']);
    }
}
