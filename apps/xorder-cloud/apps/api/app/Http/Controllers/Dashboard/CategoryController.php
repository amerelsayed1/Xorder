<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\BulkDeleteCategoriesRequest;
use App\Http\Requests\Dashboard\BulkStoreCategoriesRequest;
use App\Http\Requests\Dashboard\ReorderRequest;
use App\Http\Requests\Dashboard\StoreCategoryRequest;
use App\Http\Requests\Dashboard\UpdateCategoryRequest;
use App\Http\Resources\CategoryResource;
use App\Models\Category;
use App\Models\Restaurant;
use App\Services\PlanLimitService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class CategoryController extends Controller
{
    public function index(): JsonResponse
    {
        $categories = Category::withCount('menuItems')
            ->orderBy('display_order')
            ->orderBy('id')
            ->get();

        return CategoryResource::collection($categories)->response();
    }

    public function store(StoreCategoryRequest $request, PlanLimitService $limits): JsonResponse
    {
        $restaurant = $request->user()->restaurant;

        // Limit check + insert are serialized per tenant under a row lock so
        // concurrent creates cannot all slip past the plan's category cap.
        $result = DB::transaction(function () use ($restaurant, $limits, $request) {
            Restaurant::whereKey($restaurant->getKey())->lockForUpdate()->first();

            if (($limit = $limits->categoryLimitReached($restaurant)) !== null) {
                return ['limit' => $limit];
            }

            // restaurant_id is stamped by the BelongsToRestaurant trait.
            return ['category' => Category::create($request->validated())];
        });

        if (isset($result['limit'])) {
            return response()->json([
                'message' => __('xorder.messages.plan_limit_categories', ['limit' => $result['limit']]),
            ], 422);
        }

        return response()->json([
            'data' => CategoryResource::make($result['category']),
            'message' => __('xorder.messages.category_created'),
        ], 201);
    }

    /**
     * Create several categories in one request (XORD-007), all-or-nothing.
     *
     * Validation has already refused duplicates (against the menu and within
     * the batch) and rows with no name. What is left is the plan cap, counted
     * for the whole batch under the same tenant row lock `store()` takes, and
     * the insert itself, one transaction: an exception rolls every row back.
     * New rows are appended after the current last one, in the order sent.
     */
    public function bulkStore(BulkStoreCategoriesRequest $request, PlanLimitService $limits): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        // validated() lists a row where its first matching rule found it, not
        // where it was sent (a row with only name_ar comes before one with
        // name_en), so restore the order the owner typed them in.
        $rows = $request->validated('categories');
        ksort($rows);
        $rows = array_values($rows);

        $result = DB::transaction(function () use ($restaurant, $limits, $rows) {
            Restaurant::whereKey($restaurant->getKey())->lockForUpdate()->first();

            if (($limit = $limits->categoryLimitWouldBeExceeded($restaurant, count($rows))) !== null) {
                return ['limit' => $limit];
            }

            $next = ((int) Category::query()->max('display_order')) + 1;
            $created = [];
            foreach ($rows as $offset => $row) {
                // restaurant_id is stamped by the BelongsToRestaurant trait.
                $created[] = Category::create([
                    'name_ar' => $row['name_ar'] ?? null,
                    'name_en' => $row['name_en'] ?? null,
                    'is_active' => $row['is_active'] ?? true,
                    'display_order' => $next + $offset,
                ]);
            }

            return ['categories' => $created];
        });

        if (isset($result['limit'])) {
            return response()->json([
                'message' => __('xorder.messages.plan_limit_categories', ['limit' => $result['limit']]),
            ], 422);
        }

        return response()->json([
            'data' => CategoryResource::collection(collect($result['categories'])),
            'message' => trans_choice('xorder.messages.categories_created', count($result['categories']), ['count' => count($result['categories'])]),
        ], 201);
    }

    public function show(Category $category): JsonResponse
    {
        return response()->json([
            'data' => CategoryResource::make($category->loadCount('menuItems')),
        ]);
    }

    public function update(UpdateCategoryRequest $request, Category $category): JsonResponse
    {
        $category->update($request->validated());

        return response()->json([
            'data' => CategoryResource::make($category->fresh()),
            'message' => __('xorder.messages.category_updated'),
        ]);
    }

    /**
     * Delete the category and its products together, so both drop off the
     * dashboard, the public menu and the till's bundle at once. See
     * deleteWithProducts() for the rule.
     */
    public function destroy(Category $category): JsonResponse
    {
        DB::transaction(fn () => $this->deleteWithProducts($category));

        return response()->json(['message' => __('xorder.messages.category_deleted')]);
    }

    /**
     * Delete several categories at once. Every id is verified against the
     * tenant scope first (same guard as reorder()), so a client cannot delete
     * categories outside its restaurant by injecting foreign ids. Each
     * category takes its products with it, matching destroy().
     */
    public function bulkDestroy(BulkDeleteCategoriesRequest $request): JsonResponse
    {
        $ids = collect($request->validated('ids'))->unique();

        $ownedIds = Category::whereIn('id', $ids)->pluck('id');
        if ($ownedIds->count() !== $ids->count()) {
            return response()->json(['message' => __('xorder.messages.categories_not_found')], 422);
        }

        DB::transaction(function () use ($ownedIds) {
            Category::whereIn('id', $ownedIds)->each(fn (Category $category) => $this->deleteWithProducts($category));
        });

        return response()->json([
            'message' => trans_choice('xorder.messages.categories_deleted', $ownedIds->count(), ['count' => $ownedIds->count()]),
        ]);
    }

    /**
     * XORD-013 (owner decision 2026-12-14): a deleted category takes with it the
     * products that belong to no other category; a product also in another
     * category is unlinked and kept. On the cloud a product has exactly one
     * category (menu_items.category_id, no pivot), so every product here is
     * exclusive to this category and is deleted with it; there is nothing to
     * unlink.
     *
     * Still a soft delete: the hard delete is XORD-012 and awaits approval
     * (PosPricingEngine prices queued till sales of deleted items through
     * withTrashed()). The till's bundle sends complete lists, so it drops a
     * soft-deleted category and its products by their absence.
     *
     * One model delete per product, not a mass update: a query-builder delete
     * fires no model events, so the products used to vanish without an audit
     * line. The caller holds the transaction.
     */
    private function deleteWithProducts(Category $category): void
    {
        $category->menuItems()->get()->each(fn ($item) => $item->delete());
        $category->delete();
    }

    /** PATCH status: set is_active explicitly, or toggle when omitted. */
    public function toggleStatus(Request $request, Category $category): JsonResponse
    {
        $request->validate(['is_active' => ['sometimes', 'boolean']]);

        $category->is_active = $request->has('is_active')
            ? $request->boolean('is_active')
            : ! $category->is_active;
        $category->save();

        return response()->json([
            'data' => CategoryResource::make($category),
            'message' => __('xorder.messages.category_status_updated'),
        ]);
    }

    public function reorder(ReorderRequest $request): JsonResponse
    {
        $order = collect($request->validated('order'));
        $ids = $order->pluck('id');

        // Only ids that belong to this tenant survive the scoped query.
        $ownedIds = Category::whereIn('id', $ids)->pluck('id');
        if ($ownedIds->count() !== $ids->unique()->count()) {
            return response()->json(['message' => __('xorder.messages.categories_not_found')], 422);
        }

        DB::transaction(function () use ($order) {
            foreach ($order as $row) {
                Category::whereKey($row['id'])->update(['display_order' => $row['display_order']]);
            }
        });

        return response()->json(['message' => __('xorder.messages.categories_reordered')]);
    }
}
