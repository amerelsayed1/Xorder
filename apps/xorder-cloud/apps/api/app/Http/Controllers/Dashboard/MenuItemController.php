<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Concerns\SyncsOptions;
use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\BulkDeleteItemsRequest;
use App\Http\Requests\Dashboard\ReorderRequest;
use App\Http\Requests\Dashboard\StoreMenuItemRequest;
use App\Http\Requests\Dashboard\UpdateMenuItemRequest;
use App\Http\Resources\MenuItemResource;
use App\Models\MenuItem;
use App\Models\Option;
use App\Models\OptionGroup;
use App\Models\Restaurant;
use App\Services\PlanLimitService;
use App\Services\VariantPricingService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class MenuItemController extends Controller
{
    use SyncsOptions;

    public function __construct(private readonly VariantPricingService $pricing) {}

    public function index(Request $request): JsonResponse
    {
        // POS-BE-003: ?resolve=full returns the same COMPLETE option-group set
        // the public menu resolves — inline + shared + the category-/
        // restaurant-wide auto-applied groups. Opt-in so existing dashboard
        // callers keep their payload size. Without it, a restaurant-wide
        // "Extras" group is invisible here and a POS cache built from this
        // endpoint offers a cart the diner's phone would price differently.
        $resolveFull = $request->query('resolve') === 'full';

        $items = MenuItem::query()
            // Items of an inactive category are hidden from the management view,
            // mirroring the public menu (see PublicMenuService).
            ->whereHas('category', fn ($q) => $q->where('is_active', true))
            ->when($request->filled('category_id'), fn ($q) => $q->where('category_id', $request->integer('category_id')))
            ->when($request->filled('availability'), function ($q) use ($request) {
                $q->where('is_available', $request->string('availability') === 'available');
            })
            ->when($request->filled('search'), function ($q) use ($request) {
                $term = '%'.$request->string('search').'%';
                $q->where(fn ($q) => $q->where('name_en', 'like', $term)->orWhere('name_ar', 'like', $term));
            })
            ->with($resolveFull
                ? ['category', 'optionGroups.options', 'sharedOptionGroups.options', 'optionPrices']
                : ['category'])
            ->orderBy('category_id')
            ->orderBy('display_order')
            ->orderBy('id')
            ->get();

        if ($resolveFull) {
            // One restaurant-level query, merged per item — the same N+1-free
            // shape PublicMenuService uses.
            $autoGroups = OptionGroup::autoApplied()
                ->with(['options', 'categories:id'])
                ->orderBy('name_en')->orderBy('name_ar')->orderBy('id')
                ->get();

            $items->each(fn (MenuItem $item) => $item->withAutoOptionGroups($autoGroups));
        }

        return MenuItemResource::collection($items)->response();
    }

    public function store(StoreMenuItemRequest $request, PlanLimitService $limits): JsonResponse
    {
        $restaurant = $request->user()->restaurant;

        $data = $request->validated();
        $groups = $data['option_groups'] ?? [];
        unset($data['option_groups']);

        // Limit check + insert are serialized per tenant under a row lock so
        // concurrent creates cannot all slip past the plan's item cap (TOCTOU).
        $result = DB::transaction(function () use ($restaurant, $limits, $data, $groups) {
            Restaurant::whereKey($restaurant->getKey())->lockForUpdate()->first();

            if (($limit = $limits->itemLimitReached($restaurant)) !== null) {
                return ['limit' => $limit];
            }

            $item = MenuItem::create($data);
            $this->syncOptionGroups($item, $groups);
            // A size group prices the item, so the submitted price is only a
            // placeholder — replace it with the default size's own figures.
            $this->pricing->syncItem($item);

            return ['item' => $item];
        });

        if (isset($result['limit'])) {
            return response()->json([
                'message' => __('xorder.messages.plan_limit_items', ['limit' => $result['limit']]),
            ], 422);
        }

        $item = $result['item'];

        return response()->json([
            'data' => MenuItemResource::make($item->load('category', 'optionGroups.options', 'sharedOptionGroups.options')),
            'message' => __('xorder.messages.item_created'),
        ], 201);
    }

    public function show(MenuItem $item): JsonResponse
    {
        return response()->json([
            'data' => MenuItemResource::make($item->load('category', 'optionGroups.options', 'sharedOptionGroups.options')),
        ]);
    }

    public function update(UpdateMenuItemRequest $request, MenuItem $item): JsonResponse
    {
        $data = $request->validated();
        $groups = $data['option_groups'] ?? null;
        unset($data['option_groups']);

        DB::transaction(function () use ($item, $data, $groups) {
            $item->update($data);
            // Only resync when the client actually sent the option_groups key.
            if ($groups !== null) {
                $this->syncOptionGroups($item, $groups);
                $item->unsetRelation('optionGroups')->unsetRelation('sharedOptionGroups');
            }
            // Unconditional: a partial update that touches only `price` must
            // still lose to the sizes on an item those sizes already price.
            $this->pricing->syncItem($item);
        });

        return response()->json([
            'data' => MenuItemResource::make($item->fresh()->load('category', 'optionGroups.options', 'sharedOptionGroups.options')),
            'message' => __('xorder.messages.item_updated'),
        ]);
    }

    /**
     * Replace an item's option groups with the supplied ordered list. Each entry
     * is either an inline group (typed for this item) or a reference to a global
     * group from the shared library (`ref: 'shared'` + `option_group_id`). The
     * array index is the unified display position for both flavours.
     *
     * An inline group sent with the id of one of THIS item's groups is updated in
     * place, and so are its options (SyncsOptions); one without a known id is
     * created, and existing ones left out are deleted. A client that sends no
     * ids gets the old behaviour: all recreated.
     *
     * Global groups are never touched here — they live in the library and are
     * only attached/detached via the pivot, so edits to a shared group stay live
     * across every item that uses it.
     */
    private function syncOptionGroups(MenuItem $item, array $entries): void
    {
        $entries = array_values($entries);

        // Resolve which referenced ids are real global groups in this tenant, in
        // one query — a client cannot attach a foreign or inline group's id.
        $referencedIds = collect($entries)
            ->filter(fn ($g) => ($g['ref'] ?? 'inline') === 'shared')
            ->pluck('option_group_id')
            ->filter()
            ->map(fn ($id) => (int) $id);

        $validGlobalIds = $referencedIds->isEmpty()
            ? collect()
            : OptionGroup::global()->whereIn('id', $referencedIds)->pluck('id')->flip();

        // Delete the inline groups left out (no orderBy → valid on Postgres); FK
        // cascade removes their options. Global groups (menu_item_id null) are
        // outside this filter and untouched.
        $existing = OptionGroup::where('menu_item_id', $item->id)->get()->keyBy('id');
        $keep = collect($entries)
            ->filter(fn ($g) => ($g['ref'] ?? 'inline') !== 'shared')
            ->map(fn ($g) => (int) ($g['id'] ?? 0))
            ->filter(fn ($id) => $existing->has($id));
        OptionGroup::where('menu_item_id', $item->id)->whereNotIn('id', $keep->all())->delete();

        $pivot = [];

        foreach ($entries as $i => $g) {
            if (($g['ref'] ?? 'inline') === 'shared') {
                $groupId = (int) ($g['option_group_id'] ?? 0);
                if ($validGlobalIds->has($groupId)) {
                    $pivot[$groupId] = [
                        'sort_order' => $i,
                        'restaurant_id' => $item->restaurant_id,
                    ];
                }

                continue;
            }

            // A variant (size/portion) group is always single-select and must be
            // chosen — the chosen option sets the item price, so "no size" makes
            // no sense. Force those invariants regardless of what the client sent.
            $isVariant = (bool) ($g['is_variant'] ?? false);

            $attributes = [
                'is_global' => false,
                'name_en' => $g['name_en'] ?? null,
                'name_ar' => $g['name_ar'] ?? null,
                'is_required' => $isVariant ? true : ($g['is_required'] ?? false),
                'is_variant' => $isVariant,
                'max_select' => $isVariant ? 1 : ($g['max_select'] ?? 1),
                'sort_order' => $i,
            ];

            // pull(): the same id twice in one payload updates once, then creates.
            $group = $existing->pull((int) ($g['id'] ?? 0));
            if ($group !== null) {
                $group->update($attributes);
            } else {
                $group = $item->optionGroups()->create($attributes);
            }

            $this->syncOptions($group, $g['options'] ?? []);
        }

        // Attach/detach global groups to match the payload (pivot sort_order
        // shares the same index sequence as inline groups above).
        $item->sharedOptionGroups()->sync($pivot);

        $this->syncOptionPrices($item, $entries, array_keys($pivot));
    }

    /**
     * This item's own prices for the sizes of its linked library size groups.
     * A group sent with `option_prices` has its rows replaced by the payload
     * (validated in ItemOptionPriceValidation); a group sent without the key
     * keeps its rows, so an older client cannot wipe them; rows of a group no
     * longer linked are dropped. Only rows that change something are stored.
     *
     * @param  list<int>  $linkedGroupIds
     */
    private function syncOptionPrices(MenuItem $item, array $entries, array $linkedGroupIds): void
    {
        $linkedOptionIds = Option::whereIn('option_group_id', $linkedGroupIds)->pluck('option_group_id', 'id');

        // Unlinked groups' rows go; so do the rows of every group re-sent.
        $resent = collect($entries)
            ->filter(fn ($g) => ($g['ref'] ?? 'inline') === 'shared' && array_key_exists('option_prices', $g))
            ->map(fn ($g) => (int) ($g['option_group_id'] ?? 0))
            ->intersect($linkedGroupIds);

        $item->optionPrices()
            ->where(fn ($q) => $q
                ->whereNotIn('option_id', $linkedOptionIds->keys()->all())
                ->orWhereIn('option_id', $linkedOptionIds->filter(fn ($gid) => $resent->contains($gid))->keys()->all()))
            ->delete();

        foreach ($entries as $g) {
            $groupId = (int) ($g['option_group_id'] ?? 0);
            if (! $resent->contains($groupId)) {
                continue;
            }

            foreach ((array) ($g['option_prices'] ?? []) as $row) {
                $optionId = (int) ($row['option_id'] ?? 0);
                $price = $row['price'] ?? null;
                $offered = (bool) ($row['is_offered'] ?? true);

                // Validated already; this only guards against storing a row
                // for another group's size or a row that changes nothing.
                if (($linkedOptionIds[$optionId] ?? null) !== $groupId || ($price === null && $offered)) {
                    continue;
                }

                $item->optionPrices()->create([
                    'option_id' => $optionId,
                    'price' => $price,
                    'discounted_price' => $price === null ? null : ($row['discounted_price'] ?? null),
                    'is_offered' => $offered,
                ]);
            }
        }

        $item->unsetRelation('optionPrices');
    }

    public function destroy(MenuItem $item): JsonResponse
    {
        $item->delete(); // soft delete

        return response()->json(['message' => __('xorder.messages.item_deleted')]);
    }

    /**
     * Soft-delete several items at once. Every id is verified against the
     * tenant scope first (same guard as reorder()), so a client cannot delete
     * items outside its restaurant by injecting foreign ids into the list.
     */
    public function bulkDestroy(BulkDeleteItemsRequest $request): JsonResponse
    {
        $ids = collect($request->validated('ids'))->unique();

        $ownedIds = MenuItem::whereIn('id', $ids)->pluck('id');
        if ($ownedIds->count() !== $ids->count()) {
            return response()->json(['message' => __('xorder.messages.items_not_found')], 422);
        }

        MenuItem::whereIn('id', $ownedIds)->delete(); // soft delete

        return response()->json([
            'message' => trans_choice('xorder.messages.items_deleted', $ownedIds->count(), ['count' => $ownedIds->count()]),
        ]);
    }

    public function toggleAvailability(Request $request, MenuItem $item): JsonResponse
    {
        $request->validate(['is_available' => ['sometimes', 'boolean']]);

        $item->is_available = $request->has('is_available')
            ? $request->boolean('is_available')
            : ! $item->is_available;
        $item->save();

        return response()->json([
            'data' => MenuItemResource::make($item),
            'message' => __('xorder.messages.availability_updated'),
        ]);
    }

    public function reorder(ReorderRequest $request): JsonResponse
    {
        $order = collect($request->validated('order'));
        $ids = $order->pluck('id');

        $ownedIds = MenuItem::whereIn('id', $ids)->pluck('id');
        if ($ownedIds->count() !== $ids->unique()->count()) {
            return response()->json(['message' => __('xorder.messages.items_not_found')], 422);
        }

        DB::transaction(function () use ($order) {
            foreach ($order as $row) {
                MenuItem::whereKey($row['id'])->update(['display_order' => $row['display_order']]);
            }
        });

        return response()->json(['message' => __('xorder.messages.items_reordered')]);
    }
}
