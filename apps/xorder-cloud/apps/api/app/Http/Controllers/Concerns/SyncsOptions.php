<?php

namespace App\Http\Controllers\Concerns;

use App\Models\OptionGroup;

/**
 * Saves a group's options without giving the kept ones new ids. Tills and open
 * guest carts name an option by its id, and an id that is gone is refused.
 * Used for library groups and for the groups typed on one item.
 */
trait SyncsOptions
{
    /**
     * Match the group's options to the payload. An option sent with the id of
     * one of THIS group's options is updated in place, so its id — and every
     * item's own price for it (menu_item_option_prices) — survives a rename or
     * a price change. Options without a known id are created; existing ones
     * left out are deleted, and their per-item prices cascade away with them.
     * A client that sends no ids gets the old behaviour: all recreated.
     */
    private function syncOptions(OptionGroup $group, array $options): void
    {
        $existing = $group->options()->get()->keyBy('id');
        $keep = collect($options)->pluck('id')->filter()->map(fn ($id) => (int) $id)
            ->filter(fn ($id) => $existing->has($id))->unique();

        $group->options()->whereNotIn('id', $keep->all())->delete();

        $seen = [];
        foreach (array_values($options) as $oi => $o) {
            $id = (int) ($o['id'] ?? 0);
            // The same id twice in one payload updates once, then creates.
            $target = $keep->contains($id) && ! isset($seen[$id]) ? $existing->get($id) : null;
            if ($target !== null) {
                $seen[$id] = true;
            }

            $attributes = [
                'name_en' => $o['name_en'] ?? null,
                'name_ar' => $o['name_ar'] ?? null,
                'price' => $o['price'] ?? 0,
                // Only a variant group's option carries a sale price — there the
                // option IS the item price. An add-on price is a delta, so a
                // discount on it would be meaningless.
                'discounted_price' => $group->is_variant ? ($o['discounted_price'] ?? null) : null,
                // An option kept in place keeps its availability unless the
                // client sent one (the dashboard editors do not send it).
                'is_available' => $o['is_available'] ?? $target?->is_available ?? true,
                'sort_order' => $oi,
            ];

            $target !== null ? $target->update($attributes) : $group->options()->create($attributes);
        }
    }
}
