<?php

namespace App\Http\Requests\Concerns;

use App\Models\MenuItem;
use App\Models\OptionGroup;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Validator;

/**
 * XORD-087: an item with no size group of its own can still be priced by a
 * library size group that applies to its category or to the whole
 * restaurant. VariantPricingService::syncItem() then overwrites whatever
 * price was saved, so the owner's edit was answered 200 and silently undone.
 * Owner decision 2026-12-14: refuse such a price change with a 422 that says
 * a size group sets the price (the item form also locks the field).
 *
 * Only a CHANGE is refused: a value equal to the stored one (the form resends
 * it on every save, possibly stale) or to the default size's own figure is
 * let through, and syncItem() keeps the columns right. An item whose own
 * size group prices it is left to the existing rule (its sizes win quietly;
 * VariantPricingTest pins that).
 */
class InheritedSizePriceValidation
{
    public static function check(FormRequest $request, Validator $validator): void
    {
        $item = $request->route('item');
        if (! $item instanceof MenuItem
            || (! $request->has('price') && ! $request->has('discounted_price'))) {
            return;
        }

        if (self::hasOwnSizeGroup($request, $item)) {
            return;
        }

        $categoryId = (int) ($request->input('category_id') ?? $item->category_id);
        [$group, $default] = self::inheritedDefault($item->restaurant_id, $categoryId);
        if ($default === null) {
            return;
        }

        $name = app()->getLocale() === 'ar'
            ? ($group->name_ar ?: $group->name_en)
            : ($group->name_en ?: $group->name_ar);
        $message = __('xorder.validation.price_set_by_size_group', ['group' => (string) $name]);

        foreach (['price', 'discounted_price'] as $field) {
            if (! $request->has($field)) {
                continue;
            }
            $sent = $request->input($field);
            if (self::same($sent, $item->getRawOriginal($field)) || self::same($sent, $default->{$field})) {
                continue;
            }
            $validator->errors()->add($field, $message);
        }
    }

    /** Whether the item, as this request leaves it, has a size group of its own. */
    private static function hasOwnSizeGroup(FormRequest $request, MenuItem $item): bool
    {
        if (! $request->has('option_groups')) {
            $item->loadMissing(['optionGroups', 'sharedOptionGroups']);

            return $item->optionGroups->contains('is_variant', true)
                || $item->sharedOptionGroups->contains('is_variant', true);
        }

        $entries = collect((array) $request->input('option_groups', []))->filter(fn ($g) => is_array($g));

        if ($entries->contains(fn ($g) => ($g['ref'] ?? 'inline') !== 'shared' && filter_var($g['is_variant'] ?? false, FILTER_VALIDATE_BOOL))) {
            return true;
        }

        $sharedIds = $entries
            ->filter(fn ($g) => ($g['ref'] ?? 'inline') === 'shared' && is_numeric($g['option_group_id'] ?? null))
            ->map(fn ($g) => (int) $g['option_group_id']);

        return $sharedIds->isNotEmpty() && OptionGroup::global()
            ->where('restaurant_id', $item->restaurant_id)
            ->whereIn('id', $sharedIds)
            ->where('is_variant', true)
            ->exists();
    }

    /**
     * The category-/restaurant-wide size group that would price an item of
     * this category, and its default size, in the order MenuItem resolves
     * them (auto groups by name then id, then by sort_order; first available
     * size). [null, null] when none applies.
     *
     * @return array{0: ?OptionGroup, 1: mixed}
     */
    private static function inheritedDefault(int $restaurantId, int $categoryId): array
    {
        $group = OptionGroup::autoApplied()
            ->where('restaurant_id', $restaurantId)
            ->where('is_variant', true)
            ->with(['options', 'categories:id'])
            ->orderBy('name_en')->orderBy('name_ar')->orderBy('id')
            ->get()
            ->filter(fn (OptionGroup $g) => $g->apply_scope === OptionGroup::SCOPE_ALL
                || ($g->apply_scope === OptionGroup::SCOPE_CATEGORIES && $g->categories->contains('id', $categoryId)))
            ->sortBy('sort_order')
            ->first();

        $default = $group?->options->firstWhere('is_available', true);

        return $default ? [$group, $default] : [null, null];
    }

    private static function same(mixed $a, mixed $b): bool
    {
        $blankA = $a === null || $a === '';
        $blankB = $b === null || $b === '';
        if ($blankA || $blankB) {
            return $blankA && $blankB;
        }
        if (! is_numeric($a) || ! is_numeric($b)) {
            return false;
        }

        return (int) round((float) $a * 100) === (int) round((float) $b * 100);
    }
}
