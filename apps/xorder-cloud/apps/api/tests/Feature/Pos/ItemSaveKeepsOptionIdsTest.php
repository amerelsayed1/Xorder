<?php

namespace Tests\Feature\Pos;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\OptionGroup;
use App\Models\Restaurant;
use App\Models\TenderType;
use App\Models\User;
use Illuminate\Support\Str;
use Illuminate\Testing\TestResponse;

/**
 * Saving a menu item keeps the ids of the sizes and add-ons typed on it. A till
 * and an open guest cart name a size by its id, and a sale naming an id that is
 * gone is refused (docs/harness/investigations/item-save-renumbers-sizes.md).
 */
class ItemSaveKeepsOptionIdsTest extends PosTestCase
{
    private MenuItem $kofta;

    protected function setUp(): void
    {
        parent::setUp();

        $category = Category::factory()->create(['restaurant_id' => $this->restaurant->id]);
        $id = $this->actingAs($this->owner)->postJson('/api/dashboard/items', [
            'category_id' => $category->id, 'name_en' => 'Kofta', 'price' => 260,
            'option_groups' => [
                ['name_en' => 'Size', 'is_variant' => true, 'options' => [
                    ['name_en' => 'Quarter', 'price' => 260],
                    ['name_en' => 'Half', 'price' => 500, 'is_available' => false],
                    ['name_en' => 'Kilo', 'price' => 980],
                ]],
                ['name_en' => 'Extras', 'max_select' => 2, 'options' => [['name_en' => 'Tahini', 'price' => 10]]],
            ],
        ])->assertCreated()->json('data.id');
        $this->kofta = MenuItem::findOrFail($id);
    }

    /** The item's groups as the editor loads them. */
    private function savedGroups(): array
    {
        return $this->actingAs($this->owner)->getJson("/api/dashboard/items/{$this->kofta->id}")->assertOk()->json('data.option_groups');
    }

    /** What the editor sends back: ids and texts, never the availability. */
    private function asSent(array $groups): array
    {
        return array_map(fn (array $g) => [
            'ref' => 'inline',
            ...array_intersect_key($g, array_flip(['id', 'name_en', 'name_ar', 'is_required', 'is_variant', 'max_select'])),
            'options' => array_map(fn (array $o) => array_intersect_key($o, array_flip(['id', 'name_en', 'name_ar', 'price', 'discounted_price'])), $g['options']),
        ], $groups);
    }

    private function save(array $groups): TestResponse
    {
        return $this->actingAs($this->owner)->putJson("/api/dashboard/items/{$this->kofta->id}", [
            'name_en' => 'Kofta', 'price' => '260.00', 'option_groups' => $groups,
        ]);
    }

    public function test_a_save_with_nothing_changed_changes_nothing(): void
    {
        $before = $this->savedGroups();

        $this->save($this->asSent($before))->assertOk();

        // Ids, order, prices, and "Half" still sold out.
        $this->assertSame($before, $this->savedGroups());
        $this->assertFalse($before[0]['options'][1]['is_available']);
    }

    public function test_a_till_that_has_not_refreshed_its_menu_can_still_sell_the_size(): void
    {
        $groups = $this->savedGroups();
        [$size, $extra] = [$groups[0]['options'][0]['id'], $groups[1]['options'][0]['id']];
        $cash = new TenderType(['name' => 'Cash', 'kind' => 'cash']);
        $cash->restaurant_id = $this->restaurant->id;
        $cash->save();
        $token = $this->claimTerminal()['token'];

        $this->save($this->asSent($groups))->assertOk();
        $this->app['auth']->forgetGuards();

        $this->postJson('/api/pos/orders', [
            'client_transaction_id' => (string) Str::uuid(),
            'branch_id' => $this->branch->id,
            'order_type' => 'takeaway',
            'created_at' => now()->toIso8601String(),
            'lines' => [['menu_item_id' => $this->kofta->id, 'quantity' => 1, 'name_snapshot' => 'Kofta', 'option_ids' => [$size, $extra]]],
            'payments' => [['client_transaction_id' => (string) Str::uuid(), 'tender_type_id' => $cash->id, 'amount_minor' => 27000]],
        ], $this->deviceHeaders($token))->assertCreated()->assertJsonPath('data.totals.total_minor', 27000);
    }

    public function test_edits_reorders_removals_and_new_sizes_touch_only_what_changed(): void
    {
        $before = $this->savedGroups();
        [$quarter, $half, $kilo] = $before[0]['options'];

        $sent = $this->asSent([$before[0]]); // the Extras group is removed
        $sent[0]['name_en'] = 'Weight';
        $sent[0]['options'] = [
            ['id' => $kilo['id'], 'name_en' => 'Kilo', 'price' => 990, 'discounted_price' => 900],
            ['id' => $quarter['id'], 'name_en' => 'Quarter kilo', 'price' => 270],
            ['name_en' => 'Two kilos', 'price' => 1900],
        ];
        $this->save($sent)->assertOk()->assertJsonPath('data.price', '990.00')->assertJsonPath('data.discounted_price', '900.00');

        $after = $this->savedGroups();
        $this->assertCount(1, $after);
        $this->assertSame([$before[0]['id'], 'Weight'], [$after[0]['id'], $after[0]['name_en']]);
        $this->assertSame(['Kilo', 'Quarter kilo', 'Two kilos'], array_column($after[0]['options'], 'name_en'));
        $this->assertSame([$kilo['id'], $quarter['id']], array_slice(array_column($after[0]['options'], 'id'), 0, 2));
        $this->assertDatabaseMissing('options', ['id' => $half['id']]);
        $this->assertDatabaseMissing('option_groups', ['id' => $before[1]['id']]);
        $this->assertDatabaseMissing('options', ['id' => $before[1]['options'][0]['id']]);
    }

    public function test_a_client_that_sends_no_ids_still_replaces_the_groups(): void
    {
        $before = $this->savedGroups();

        $this->save([['name_en' => 'Size', 'is_variant' => true, 'options' => [['name_en' => 'Plate', 'price' => 200]]]])->assertOk();

        $after = $this->savedGroups();
        $this->assertSame(['Plate'], array_column($after[0]['options'], 'name_en'));
        $this->assertCount(1, $after);
        $this->assertDatabaseMissing('option_groups', ['id' => $before[0]['id']]);
    }

    public function test_the_same_id_twice_keeps_one_and_adds_the_other(): void
    {
        $sent = $this->asSent($this->savedGroups());
        $this->save([$sent[0], [...$sent[0], 'name_en' => 'Copy']])->assertOk();

        $after = $this->savedGroups();
        $this->assertSame(['Size', 'Copy'], array_column($after, 'name_en'));
        $this->assertSame($sent[0]['id'], $after[0]['id']);
        $this->assertNotSame($sent[0]['id'], $after[1]['id']);
        $this->assertCount(3, $after[1]['options']);
    }

    /** Ids of another item, the library or another restaurant change nothing there. */
    public function test_an_id_that_is_not_this_items_is_a_new_entry(): void
    {
        $other = Restaurant::factory()->create();
        $foreignOwner = User::factory()->restaurantAdmin($other->id)->create();
        $group = fn (User $as, array $body) => $this->actingAs($as)->postJson('/api/dashboard/items', [
            'category_id' => Category::factory()->create(['restaurant_id' => $as->restaurant_id])->id, 'name_en' => 'Rice', 'price' => 20, 'option_groups' => [$body],
        ])->assertCreated()->json('data.option_groups.0');
        $body = ['name_en' => 'Theirs', 'options' => [['name_en' => 'Kept', 'price' => 5]]];

        $library = $this->actingAs($this->owner)->postJson('/api/dashboard/option-groups', $body)->assertCreated()->json('data');
        $mine = $this->asSent($this->savedGroups());

        foreach ([$group($foreignOwner, $body), $group($this->owner, $body), $library] as $theirs) {
            $stolen = [['ref' => 'inline', 'id' => $theirs['id'], 'name_en' => 'Stolen', 'options' => [['id' => $theirs['options'][0]['id'], 'name_en' => 'Stolen', 'price' => 1]]]];
            // As a group, and as an option inside a group that is this item's.
            $mixed = [...$mine[1], 'options' => $stolen[0]['options']];
            $this->save([...$stolen, $mixed])->assertOk();

            $row = OptionGroup::withoutGlobalScopes()->findOrFail($theirs['id']);
            $this->assertSame('Theirs', $row->name_en);
            $this->assertDatabaseHas('options', ['id' => $theirs['options'][0]['id'], 'option_group_id' => $theirs['id'], 'name_en' => 'Kept']);
            $this->assertNotContains($theirs['id'], array_column($this->savedGroups(), 'id'));
        }
    }
}
