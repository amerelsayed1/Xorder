<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\MenuItemOptionPrice;
use App\Models\Option;
use App\Models\Restaurant;
use App\Models\User;
use App\Services\PosBootstrapService;
use App\Services\PosPricingEngine;
use App\Services\WaiterMenuService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use ReflectionMethod;
use Tests\TestCase;

/**
 * Per-item prices for the sizes of a shared library size group
 * (docs/features/library-size-item-prices). One library "Size" group
 * (S 20 / M 25) is linked to a latte and a juice; the latte sets its own
 * prices and every menu and pricing path must charge them, while the juice
 * keeps the library's.
 */
class LibrarySizeItemPricesTest extends TestCase
{
    use RefreshDatabase;

    private User $admin;

    private Restaurant $restaurant;

    private int $groupId;

    private int $small;

    private int $medium;

    private MenuItem $latte;

    private MenuItem $juice;

    protected function setUp(): void
    {
        parent::setUp();
        $this->restaurant = Restaurant::factory()->withOrdering()->create(['slug' => 'sizes', 'currency' => 'EGP']);
        $this->admin = User::factory()->restaurantAdmin($this->restaurant->id)->create();
        $category = Category::factory()->for($this->restaurant)->create();

        $this->groupId = $this->actingAs($this->admin)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Size', 'name_ar' => 'الحجم', 'is_variant' => true,
            'options' => [
                ['name_en' => 'Small', 'name_ar' => 'صغير', 'price' => 20],
                ['name_en' => 'Medium', 'name_ar' => 'وسط', 'price' => 25],
            ],
        ])->assertCreated()->json('data.id');

        [$this->small, $this->medium] = Option::where('option_group_id', $this->groupId)
            ->orderBy('sort_order')->pluck('id')->all();

        $this->latte = MenuItem::factory()->for($this->restaurant)->for($category)
            ->create(['name_en' => 'Latte', 'name_ar' => 'لاتيه', 'price' => 1, 'is_available' => true]);
        $this->juice = MenuItem::factory()->for($this->restaurant)->for($category)
            ->create(['name_en' => 'Juice', 'name_ar' => 'عصير', 'price' => 1, 'is_available' => true]);

        $this->link($this->juice);
    }

    private function link(MenuItem $item, ?array $optionPrices = null)
    {
        $entry = ['ref' => 'shared', 'option_group_id' => $this->groupId];
        if ($optionPrices !== null) {
            $entry['option_prices'] = $optionPrices;
        }

        return $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'option_groups' => [$entry],
        ]);
    }

    private function priceLatte(): void
    {
        $this->link($this->latte, [
            ['option_id' => $this->small, 'price' => 30, 'discounted_price' => 28],
            ['option_id' => $this->medium, 'price' => 35],
        ])->assertOk();
    }

    private function publicItem(string $name): array
    {
        $items = collect($this->getJson('/api/public/restaurants/sizes/menu')->assertOk()
            ->json('data.categories'))->flatMap(fn ($c) => $c['items']);

        return $items->firstWhere('name_en', $name);
    }

    private function sizesOf(array $item): array
    {
        return collect($item['option_groups'][0]['options'])
            ->mapWithKeys(fn ($o) => [$o['name_en'] => [(float) $o['price'], $o['discounted_price'] === null ? null : (float) $o['discounted_price']]])
            ->all();
    }

    public function test_the_item_sells_the_library_sizes_at_its_own_prices_and_others_keep_the_library_ones(): void
    {
        $this->priceLatte();

        // Dashboard: the latte's own pair, the library pair beside it.
        $dash = $this->actingAs($this->admin)->getJson("/api/dashboard/items/{$this->latte->id}")->assertOk();
        $small = $dash->json('data.option_groups.0.options.0');
        $this->assertEquals([30, 28, 20, 30, 28, true], [
            $small['price'], $small['discounted_price'], $small['library_price'],
            $small['item_price'], $small['item_discounted_price'], $small['is_offered'],
        ]);
        // The item's advertised pair follows its own default size (BR-5).
        $this->assertEquals([30, 28], [$dash->json('data.price'), $dash->json('data.discounted_price')]);
        $this->assertEquals(['30.00', '28.00'], [$this->latte->fresh()->price, $this->latte->fresh()->discounted_price]);

        // Public menu: the latte at its prices, the juice untouched (no bleed).
        $this->assertSame(['Small' => [30.0, 28.0], 'Medium' => [35.0, null]], $this->sizesOf($this->publicItem('Latte')));
        $this->assertSame(['Small' => [20.0, null], 'Medium' => [25.0, null]], $this->sizesOf($this->publicItem('Juice')));
        $this->assertEquals('20.00', $this->juice->fresh()->price);
    }

    public function test_a_diner_order_and_the_cloud_pos_charge_the_items_own_size_price(): void
    {
        $this->priceLatte();

        $this->postJson('/api/public/restaurants/sizes/orders', [
            'items' => [
                ['kind' => 'item', 'menu_item_id' => $this->latte->id, 'qty' => 1, 'option_ids' => [$this->medium]],
                ['kind' => 'item', 'menu_item_id' => $this->juice->id, 'qty' => 1, 'option_ids' => [$this->medium]],
            ],
            'customer_name' => 'Nour', 'customer_phone' => '+201234567890', 'lang' => 'en',
        ])->assertCreated();
        $this->assertDatabaseHas('order_items', ['menu_item_id' => $this->latte->id, 'unit_price_minor' => 3500]);
        $this->assertDatabaseHas('order_items', ['menu_item_id' => $this->juice->id, 'unit_price_minor' => 2500]);

        $engine = app(PosPricingEngine::class);
        $unitPrice = new ReflectionMethod($engine, 'unitPrice');
        $latte = MenuItem::with(['optionGroups.options', 'sharedOptionGroups.options', 'optionPrices'])->find($this->latte->id);
        $this->assertSame(2800, $unitPrice->invoke($engine, $latte, ['option_ids' => [$this->small]], 100, 0)[0]);
        $juice = MenuItem::with(['optionGroups.options', 'sharedOptionGroups.options'])->find($this->juice->id);
        $this->assertSame(2000, $unitPrice->invoke($engine, $juice, ['option_ids' => [$this->small]], 100, 0)[0]);
    }

    public function test_pos_bootstrap_and_waiter_menu_keep_library_groups_and_add_per_item_overrides(): void
    {
        $this->priceLatte();

        $catalog = (new ReflectionMethod(PosBootstrapService::class, 'catalog'))
            ->invoke(app(PosBootstrapService::class), 100);
        $group = collect($catalog['option_groups']['data'])->firstWhere('id', $this->groupId);
        $this->assertSame([2000, 2500], array_column($group['options'], 'price_delta_minor'), 'shared index stays library-priced');

        $latte = collect($catalog['items']['data'])->firstWhere('id', $this->latte->id);
        $this->assertSame(2800, $latte['discounted_price_minor']);
        $this->assertSame([
            ['option_id' => $this->small, 'price_delta_minor' => 2800, 'is_offered' => true],
            ['option_id' => $this->medium, 'price_delta_minor' => 3500, 'is_offered' => true],
        ], $latte['option_overrides']);
        $this->assertSame([], collect($catalog['items']['data'])->firstWhere('id', $this->juice->id)['option_overrides']);

        $menu = app(WaiterMenuService::class)->menu($this->restaurant);
        $waiterLatte = collect($menu['products'])->firstWhere('id', $this->latte->id);
        $this->assertSame(2800, $waiterLatte['price_minor']);
        $this->assertSame([
            ['id' => $this->small, 'delta_minor' => 0, 'available' => true],
            ['id' => $this->medium, 'delta_minor' => 700, 'available' => true],
        ], $waiterLatte['modifier_overrides']);
        $this->assertSame([], collect($menu['products'])->firstWhere('id', $this->juice->id)['modifier_overrides']);

        // The shared group is built against the library default (20), so a
        // product without its own prices reads the right deltas whichever
        // product came first.
        $group = collect($menu['groups'])->firstWhere('id', $this->groupId);
        $this->assertSame([0, 500], array_column($group['modifiers'], 'delta_minor'));
        $this->assertSame(2000, collect($menu['products'])->firstWhere('id', $this->juice->id)['price_minor']);
    }

    public function test_a_size_the_item_does_not_sell_is_hidden_and_refused(): void
    {
        $this->link($this->latte, [['option_id' => $this->medium, 'is_offered' => false]])->assertOk();

        $this->assertSame(['Small'], array_keys($this->sizesOf($this->publicItem('Latte'))));
        $this->assertSame(['Small', 'Medium'], array_keys($this->sizesOf($this->publicItem('Juice'))));

        $medium = $this->actingAs($this->admin)->getJson("/api/dashboard/items/{$this->latte->id}")
            ->json('data.option_groups.0.options.1');
        $this->assertFalse($medium['is_offered']);
        $this->assertFalse($medium['is_available']);

        $this->postJson('/api/public/restaurants/sizes/orders', [
            'items' => [['kind' => 'item', 'menu_item_id' => $this->latte->id, 'qty' => 1, 'option_ids' => [$this->medium]]],
            'customer_name' => 'Nour', 'customer_phone' => '+201234567890',
        ])->assertStatus(422);

        $catalog = (new ReflectionMethod(PosBootstrapService::class, 'catalog'))
            ->invoke(app(PosBootstrapService::class), 100);
        $this->assertSame(
            [['option_id' => $this->medium, 'price_delta_minor' => 2500, 'is_offered' => false]],
            collect($catalog['items']['data'])->firstWhere('id', $this->latte->id)['option_overrides'],
        );
    }

    public function test_a_size_off_in_the_library_cannot_be_the_last_one_on_sale(): void
    {
        $this->actingAs($this->admin)->putJson("/api/dashboard/option-groups/{$this->groupId}", [
            'options' => [
                ['id' => $this->small, 'name_en' => 'Small', 'name_ar' => 'صغير', 'price' => 20],
                ['id' => $this->medium, 'name_en' => 'Medium', 'name_ar' => 'وسط', 'price' => 25, 'is_available' => false],
            ],
        ])->assertOk();

        $this->link($this->latte, [['option_id' => $this->small, 'is_offered' => false]])
            ->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices');
    }

    public function test_at_least_one_size_stays_on_sale(): void
    {
        $this->link($this->latte, [
            ['option_id' => $this->small, 'is_offered' => false],
            ['option_id' => $this->medium, 'is_offered' => false],
        ])->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices');
    }

    public function test_a_library_rename_keeps_item_prices_and_a_new_size_starts_at_the_library_price(): void
    {
        $this->priceLatte();

        $this->actingAs($this->admin)->putJson("/api/dashboard/option-groups/{$this->groupId}", [
            'options' => [
                ['id' => $this->small, 'name_en' => 'Short', 'name_ar' => 'صغير', 'price' => 21],
                ['id' => $this->medium, 'name_en' => 'Medium', 'name_ar' => 'وسط', 'price' => 25],
                ['name_en' => 'Large', 'name_ar' => 'كبير', 'price' => 40],
            ],
        ])->assertOk();

        $this->assertSame(
            ['Short' => [30.0, 28.0], 'Medium' => [35.0, null], 'Large' => [40.0, null]],
            $this->sizesOf($this->publicItem('Latte')),
        );
        $this->assertSame(
            ['Short' => [21.0, null], 'Medium' => [25.0, null], 'Large' => [40.0, null]],
            $this->sizesOf($this->publicItem('Juice')),
        );
        $this->assertSame(2, Option::where('option_group_id', $this->groupId)->whereIn('id', [$this->small, $this->medium])->count());
    }

    public function test_removing_a_size_from_the_library_drops_its_item_prices(): void
    {
        $this->priceLatte();

        $this->actingAs($this->admin)->putJson("/api/dashboard/option-groups/{$this->groupId}", [
            'options' => [['id' => $this->small, 'name_en' => 'Small', 'name_ar' => 'صغير', 'price' => 20]],
        ])->assertOk();

        $this->assertSame([$this->small], MenuItemOptionPrice::where('menu_item_id', $this->latte->id)->pluck('option_id')->all());
    }

    public function test_an_old_client_without_option_prices_keeps_them_and_detaching_drops_them(): void
    {
        $this->priceLatte();

        $this->link($this->latte)->assertOk();
        $this->assertSame(2, MenuItemOptionPrice::where('menu_item_id', $this->latte->id)->count());

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$this->latte->id}", ['option_groups' => []])
            ->assertOk();
        $this->assertSame(0, MenuItemOptionPrice::where('menu_item_id', $this->latte->id)->count());
    }

    public function test_an_item_price_without_a_sale_drops_the_library_sale_price(): void
    {
        $this->actingAs($this->admin)->putJson("/api/dashboard/option-groups/{$this->groupId}", [
            'options' => [
                ['id' => $this->small, 'name_en' => 'Small', 'name_ar' => 'صغير', 'price' => 20, 'discounted_price' => 18],
                ['id' => $this->medium, 'name_en' => 'Medium', 'name_ar' => 'وسط', 'price' => 25],
            ],
        ])->assertOk();

        $this->link($this->latte, [['option_id' => $this->small, 'price' => 30]])->assertOk();

        $this->assertSame([30.0, null], $this->sizesOf($this->publicItem('Latte'))['Small']);
        $this->assertSame([20.0, 18.0], $this->sizesOf($this->publicItem('Juice'))['Small']);
    }

    public function test_sale_prices_must_undercut_the_items_price(): void
    {
        $this->link($this->latte, [['option_id' => $this->small, 'discounted_price' => 10]])
            ->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices.0.discounted_price');
        $this->link($this->latte, [['option_id' => $this->small, 'price' => 30, 'discounted_price' => 30]])
            ->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices.0.discounted_price');
    }

    public function test_only_sizes_of_the_linked_library_group_of_this_restaurant_are_accepted(): void
    {
        // A size of another group of the same restaurant.
        $otherGroup = $this->actingAs($this->admin)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Cup', 'name_ar' => 'كوب', 'is_variant' => true,
            'options' => [['name_en' => 'Mug', 'name_ar' => 'مج', 'price' => 5]],
        ])->json('data.id');
        $mug = Option::where('option_group_id', $otherGroup)->value('id');
        $this->link($this->latte, [['option_id' => $mug, 'price' => 1]])
            ->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices.0.option_id');

        // An add-on (not a size) library group.
        $addOns = $this->actingAs($this->admin)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Syrup', 'name_ar' => 'شراب',
            'options' => [['name_en' => 'Vanilla', 'name_ar' => 'فانيليا', 'price' => 5]],
        ])->json('data.id');
        $vanilla = Option::where('option_group_id', $addOns)->value('id');
        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$this->latte->id}", [
            'option_groups' => [['ref' => 'shared', 'option_group_id' => $addOns, 'option_prices' => [['option_id' => $vanilla, 'price' => 1]]]],
        ])->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices');

        // Another restaurant's library size group.
        $intruder = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();
        $category = Category::factory()->for($intruder->restaurant)->create();
        $theirItem = MenuItem::factory()->for($intruder->restaurant)->for($category)->create();
        $this->actingAs($intruder)->putJson("/api/dashboard/items/{$theirItem->id}", [
            'option_groups' => [['ref' => 'shared', 'option_group_id' => $this->groupId, 'option_prices' => [['option_id' => $this->small, 'price' => 1]]]],
        ])->assertStatus(422)->assertJsonValidationErrors('option_groups.0.option_prices');
        $this->assertSame(0, MenuItemOptionPrice::withoutGlobalScopes()->count());
    }

    public function test_arabic_digits_are_accepted_for_item_size_prices(): void
    {
        $this->link($this->latte, [['option_id' => $this->small, 'price' => '٣٠']])->assertOk();

        $this->assertSame([30.0, null], $this->sizesOf($this->publicItem('Latte'))['Small']);
    }
}
