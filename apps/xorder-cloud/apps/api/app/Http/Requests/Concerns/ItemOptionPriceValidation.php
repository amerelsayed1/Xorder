<?php

namespace App\Http\Requests\Concerns;

use App\Models\OptionGroup;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Validator;

/**
 * An item's own size prices (option_groups.{g}.option_prices) may only name
 * sizes of a library size group of this restaurant that the entry links, must
 * keep at least one size on sale, and a sale price must undercut the item's
 * price for that size (a sale price without one is refused the same way).
 *
 * OptionGroup::global() runs under RestaurantScope, so another tenant's group
 * id resolves to nothing and is refused like an unknown one.
 */
class ItemOptionPriceValidation
{
    public static function check(FormRequest $request, Validator $validator): void
    {
        $entries = collect((array) $request->input('option_groups', []))
            ->filter(fn ($g) => is_array($g) && is_array($g['option_prices'] ?? null) && $g['option_prices'] !== []);

        if ($entries->isEmpty()) {
            return;
        }

        $groups = OptionGroup::global()
            ->where('restaurant_id', $request->user()->restaurant_id)
            ->whereIn('id', $entries->pluck('option_group_id')->filter(fn ($id) => is_numeric($id))->map(fn ($id) => (int) $id))
            ->with('options:id,option_group_id,is_available')
            ->get()
            ->keyBy('id');

        foreach ($entries as $gi => $entry) {
            $prefix = "option_groups.{$gi}.option_prices";
            $group = ($entry['ref'] ?? 'inline') === 'shared'
                ? $groups->get((int) ($entry['option_group_id'] ?? 0))
                : null;

            if ($group === null || ! $group->is_variant) {
                $validator->errors()->add($prefix, __('xorder.validation.item_size_price_not_size'));

                continue;
            }

            $sizeIds = $group->options->pluck('id')->map(fn ($id) => (int) $id);
            // Sizes the library itself has switched off cannot be the one left on sale.
            $librarySellable = $group->options->where('is_available', true)->pluck('id')->map(fn ($id) => (int) $id);
            $notOffered = [];

            foreach ($entry['option_prices'] as $pi => $row) {
                $optionId = is_array($row) ? (int) ($row['option_id'] ?? 0) : 0;
                if (! $sizeIds->contains($optionId)) {
                    $validator->errors()->add("{$prefix}.{$pi}.option_id", __('xorder.validation.item_size_price_unknown_size'));

                    continue;
                }
                if (array_key_exists('is_offered', $row) && ! filter_var($row['is_offered'], FILTER_VALIDATE_BOOLEAN)) {
                    $notOffered[] = $optionId;
                }

                $discount = $row['discounted_price'] ?? null;
                if (is_numeric($discount)) {
                    $price = $row['price'] ?? null;
                    if (! is_numeric($price) || (float) $discount >= (float) $price) {
                        $validator->errors()->add("{$prefix}.{$pi}.discounted_price", __('xorder.validation.discounted_price_lt'));
                    }
                }
            }

            if ($librarySellable->isNotEmpty() && $librarySellable->diff($notOffered)->isEmpty()) {
                $validator->errors()->add($prefix, __('xorder.validation.item_size_price_one_offered'));
            }
        }
    }
}
