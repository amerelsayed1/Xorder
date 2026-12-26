<?php

namespace Tests\Feature;

use App\Models\Category;
use App\Models\MenuItem;
use App\Models\Restaurant;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Log;
use RuntimeException;
use Tests\TestCase;

/**
 * XORD-013 (owner decision 2026-12-14): deleting a category deletes the
 * products that belong to no other category and keeps the rest. On the cloud
 * a product has exactly one category (menu_items.category_id), so every
 * product of the category is exclusive to it and goes with it.
 *
 * The delete stays a soft delete until XORD-012 (hard delete) is approved.
 * What these tests pin: only that category's products go, every product
 * deletion is audited (a mass update used to skip the audit trail), and the
 * category and its products go together or not at all.
 */
class CategoryDeleteTest extends TestCase
{
    use RefreshDatabase;

    private string $dir;

    private Restaurant $restaurant;

    private User $owner;

    protected function setUp(): void
    {
        parent::setUp();

        $this->dir = storage_path('framework/testing/audit-'.uniqid());
        config([
            'platform.activity_log_file' => true,
            'logging.channels.activity.path' => $this->dir.'/activity.log',
        ]);
        Log::forgetChannel('activity');

        $this->restaurant = Restaurant::factory()->create();
        $this->owner = User::factory()->restaurantAdmin($this->restaurant->id)->create();
    }

    protected function tearDown(): void
    {
        Log::forgetChannel('activity');
        File::deleteDirectory($this->dir);

        parent::tearDown();
    }

    /** @return list<array<string,mixed>> */
    private function events(string $action): array
    {
        $file = $this->dir.'/activity-'.now()->format('Y-m-d').'.log';
        if (! file_exists($file)) {
            return [];
        }

        $all = array_map(fn ($l) => json_decode($l, true), array_values(array_filter(explode("\n", file_get_contents($file)))));

        return array_values(array_filter($all, fn ($e) => $e['action'] === $action));
    }

    private function category(): Category
    {
        return Category::factory()->for($this->restaurant)->create();
    }

    private function item(Category $category): MenuItem
    {
        return MenuItem::factory()->for($this->restaurant)->for($category)->create();
    }

    public function test_deleting_a_category_deletes_its_products_and_keeps_the_others(): void
    {
        $gone = $this->category();
        $kept = $this->category();
        $a = $this->item($gone);
        $b = $this->item($gone);
        $other = $this->item($kept);

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/categories/{$gone->id}")->assertOk();

        $this->assertSoftDeleted($gone);
        $this->assertSoftDeleted($a);
        $this->assertSoftDeleted($b);
        $this->assertNotSoftDeleted($kept);
        $this->assertNotSoftDeleted($other);
    }

    public function test_every_product_deleted_with_its_category_is_audited(): void
    {
        $gone = $this->category();
        $a = $this->item($gone);
        $b = $this->item($gone);
        $this->item($this->category());

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/categories/{$gone->id}")->assertOk();

        $this->assertCount(1, $this->events('category.deleted'));
        $deleted = $this->events('menu_item.deleted');
        $this->assertEqualsCanonicalizing([$a->id, $b->id], array_column($deleted, 'subject_id'));
        foreach ($deleted as $event) {
            $this->assertSame($this->owner->id, $event['actor_id']);
            $this->assertSame($this->restaurant->id, $event['tenant_id']);
        }
    }

    public function test_bulk_delete_deletes_and_audits_each_categorys_products(): void
    {
        $one = $this->category();
        $two = $this->category();
        $kept = $this->category();
        $a = $this->item($one);
        $b = $this->item($two);
        $other = $this->item($kept);

        $this->actingAs($this->owner)
            ->deleteJson('/api/dashboard/categories/bulk', ['ids' => [$one->id, $two->id]])
            ->assertOk();

        $this->assertSoftDeleted($a);
        $this->assertSoftDeleted($b);
        $this->assertNotSoftDeleted($other);
        $this->assertNotSoftDeleted($kept);
        $this->assertCount(2, $this->events('category.deleted'));
        $this->assertEqualsCanonicalizing([$a->id, $b->id], array_column($this->events('menu_item.deleted'), 'subject_id'));
    }

    public function test_a_failure_part_way_through_leaves_the_category_and_all_its_products(): void
    {
        $gone = $this->category();
        $a = $this->item($gone);
        $b = $this->item($gone);
        Category::deleting(function () {
            throw new RuntimeException('disk full');
        });

        $this->withoutExceptionHandling();
        try {
            $this->actingAs($this->owner)->deleteJson("/api/dashboard/categories/{$gone->id}");
            $this->fail('the exception should have escaped the request');
        } catch (RuntimeException) {
            // expected
        }

        $this->assertNotSoftDeleted($gone);
        $this->assertNotSoftDeleted($a);
        $this->assertNotSoftDeleted($b);
    }

    public function test_another_restaurants_category_is_a_404_and_nothing_is_deleted(): void
    {
        $theirs = Restaurant::factory()->create();
        $category = Category::factory()->for($theirs)->create();
        $item = MenuItem::factory()->for($theirs)->for($category)->create();

        $this->actingAs($this->owner)->deleteJson("/api/dashboard/categories/{$category->id}")->assertNotFound();

        $this->assertNotSoftDeleted($category);
        $this->assertNotSoftDeleted($item);
    }
}
