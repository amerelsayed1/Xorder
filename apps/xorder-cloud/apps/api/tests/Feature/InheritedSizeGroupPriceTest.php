<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Restaurant;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

/**
 * XORD-087: an item priced by a category- or restaurant-wide size group used
 * to accept a new price with 200 and then lose it to the group in the same
 * save (audit: 0.00 → 15 → 0.00). Owner decision 2026-12-14: refuse the price
 * with a 422 that says a size group sets it (the form also locks the field).
 */
class InheritedSizeGroupPriceTest extends TestCase
{
    use RefreshDatabase;

    private User $admin;

    private Category $drinks;

    private Category $mains;

    protected function setUp(): void
    {
        parent::setUp();

        $restaurant = Restaurant::factory()->create();
        $this->admin = User::factory()->restaurantAdmin($restaurant->id)->create();
        $this->drinks = Category::factory()->for($restaurant)->create();
        $this->mains = Category::factory()->for($restaurant)->create();
    }

    private function item(Category $category, float $price = 0): MenuItem
    {
        return MenuItem::factory()->for($category)->create([
            'restaurant_id' => $this->admin->restaurant_id,
            'name_en' => 'Mint Lemonade',
            'price' => $price,
            'discounted_price' => null,
        ]);
    }

    private function sizeGroup(string $scope, array $categoryIds = []): void
    {
        $this->actingAs($this->admin)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Drink size', 'is_variant' => true, 'apply_scope' => $scope,
            'category_ids' => $categoryIds,
            'options' => [
                ['name_en' => 'Small', 'price' => 20],
                ['name_en' => 'Large', 'price' => 30],
            ],
        ])->assertCreated();
    }

    public function test_a_price_change_on_an_item_priced_by_a_category_size_group_is_refused(): void
    {
        $item = $this->item($this->drinks);
        $this->sizeGroup('categories', [$this->drinks->id]);
        $this->assertSame('20.00', $item->fresh()->price);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'name_en' => 'Mint Lemonade', 'price' => 15,
        ])->assertStatus(422)
            ->assertJsonValidationErrors('price')
            ->assertJsonPath('errors.price.0', __('xorder.validation.price_set_by_size_group', ['group' => 'Drink size']));

        $this->assertSame('20.00', $item->fresh()->price);
    }

    public function test_a_price_change_on_an_item_priced_by_a_restaurant_wide_size_group_is_refused(): void
    {
        $item = $this->item($this->mains);
        $this->sizeGroup('all');

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", ['price' => 15])
            ->assertStatus(422)->assertJsonValidationErrors('price');

        $this->assertSame('20.00', $item->fresh()->price);
    }

    public function test_a_sale_price_on_such_an_item_is_refused_too(): void
    {
        $item = $this->item($this->drinks);
        $this->sizeGroup('categories', [$this->drinks->id]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'price' => 20, 'discounted_price' => 12,
        ])->assertStatus(422)->assertJsonValidationErrors('discounted_price');
    }

    /** The form resends the price it was given on every save ("20.00"). */
    public function test_saving_other_fields_with_the_unchanged_price_still_works(): void
    {
        $item = $this->item($this->drinks);
        $this->sizeGroup('categories', [$this->drinks->id]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'name_en' => 'Fresh Mint Lemonade', 'price' => '20.00', 'discounted_price' => null,
        ])->assertOk()->assertJsonPath('data.name_en', 'Fresh Mint Lemonade');

        $this->assertSame('20.00', $item->fresh()->price);
    }

    /** A stale stored price sent back unchanged is not a change either. */
    public function test_a_stale_stored_price_sent_back_unchanged_is_not_refused(): void
    {
        $item = $this->item($this->drinks, 7);
        $this->sizeGroup('categories', [$this->drinks->id]);
        MenuItem::whereKey($item->id)->update(['price' => 7]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'name_en' => 'Renamed', 'price' => 7,
        ])->assertOk();

        $this->assertSame('20.00', $item->fresh()->price);
    }

    public function test_moving_the_item_out_of_the_category_frees_its_price(): void
    {
        $item = $this->item($this->drinks);
        $this->sizeGroup('categories', [$this->drinks->id]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'category_id' => $this->mains->id, 'price' => 15,
        ])->assertOk();

        $this->assertSame('15.00', $item->fresh()->price);
    }

    /** The item's own sizes win over the inherited group (existing rule). */
    public function test_an_item_with_its_own_sizes_is_not_refused(): void
    {
        $item = $this->item($this->drinks);
        $this->sizeGroup('categories', [$this->drinks->id]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", [
            'price' => 15,
            'option_groups' => [['name_en' => 'Cup', 'is_variant' => true, 'options' => [
                ['name_en' => 'Cup', 'price' => 9],
            ]]],
        ])->assertOk()->assertJsonPath('data.price', '9.00');
    }

    public function test_an_item_outside_the_group_keeps_an_editable_price(): void
    {
        $item = $this->item($this->mains, 50);
        $this->sizeGroup('categories', [$this->drinks->id]);

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", ['price' => 55])
            ->assertOk()->assertJsonPath('data.price', '55.00');
    }

    public function test_another_tenants_size_group_does_not_lock_this_item(): void
    {
        $item = $this->item($this->mains, 50);

        $other = User::factory()->restaurantAdmin(Restaurant::factory()->create()->id)->create();
        $this->actingAs($other)->postJson('/api/dashboard/option-groups', [
            'name_en' => 'Size', 'is_variant' => true, 'apply_scope' => 'all',
            'options' => [['name_en' => 'Small', 'price' => 1]],
        ])->assertCreated();

        $this->actingAs($this->admin)->putJson("/api/dashboard/items/{$item->id}", ['price' => 55])
            ->assertOk()->assertJsonPath('data.price', '55.00');
    }
}
