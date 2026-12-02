<?php

namespace App\Http\Resources;

use App\Models\MenuItem;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/** @mixin MenuItem */
class MenuItemResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        // Same derivation the public menu uses: a size group prices the item,
        // so the form and list show the default size rather than a column the
        // diner never pays. Unloaded relations derive nothing and fall back.
        [$price, $discountedPrice] = $this->resource->displayPricing();

        return [
            'id' => $this->id,
            'restaurant_id' => $this->restaurant_id,
            'category_id' => $this->category_id,
            'name_ar' => $this->name_ar,
            'name_en' => $this->name_en,
            'description_ar' => $this->description_ar,
            'description_en' => $this->description_en,
            'price' => $price,
            'discounted_price' => $discountedPrice,
            'image_url' => $this->image_url,
            'is_available' => $this->is_available,
            'is_featured' => $this->is_featured,
            'display_order' => $this->display_order,
            'category' => CategoryResource::make($this->whenLoaded('category')),
            // Inline + shared (library) groups merged in the admin's chosen order.
            // `is_global` tells the form which entries are library references.
            'option_groups' => $this->when(
                $this->relationLoaded('optionGroups') || $this->relationLoaded('sharedOptionGroups'),
                fn () => $this->optionGroupsPayload()
            ),
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }

    /**
     * Groups with every LIBRARY size listed (the editor needs the ones this
     * item does not sell too). On a shared size group each option's `price`,
     * `discounted_price` and `is_available` are what THIS item sells it at —
     * the same figures every menu and pricing path uses — so a consumer that
     * ignores the extra keys still sees the right price and hides a size the
     * item does not sell. The additive keys (library_price,
     * library_discounted_price, library_is_available, item_price,
     * item_discounted_price, is_offered) let the item editor show and edit both.
     */
    private function optionGroupsPayload()
    {
        $groups = $this->resource->libraryOptionGroups();
        $hasSharedSizes = $groups->contains(fn ($g) => $g->is_shared && $g->is_variant);
        $rows = $hasSharedSizes && $this->resource->exists
            ? $this->resource->loadMissing('optionPrices')->optionPrices->keyBy('option_id')
            : collect();

        return $groups->map(function ($g) use ($rows) {
            $itemPriced = $g->is_shared && $g->is_variant;

            return [
                'id' => $g->id,
                'is_global' => $g->is_global,
                'name_en' => $g->name_en,
                'name_ar' => $g->name_ar,
                'is_required' => $g->is_required,
                'is_variant' => $g->is_variant,
                'max_select' => $g->max_select,
                'options' => $g->options->map(function ($o) use ($rows, $itemPriced) {
                    $out = [
                        'id' => $o->id,
                        'name_en' => $o->name_en,
                        'name_ar' => $o->name_ar,
                        'price' => $o->price,
                        'discounted_price' => $o->discounted_price,
                        'is_available' => $o->is_available,
                    ];
                    if (! $itemPriced) {
                        return $out;
                    }

                    $row = $rows->get($o->id);
                    $hasPrice = $row !== null && $row->price !== null;
                    $offered = $row === null || $row->is_offered;

                    return array_merge($out, [
                        'price' => $hasPrice ? $row->price : $o->price,
                        'discounted_price' => $hasPrice ? $row->discounted_price : $o->discounted_price,
                        'is_available' => $o->is_available && $offered,
                        'library_is_available' => $o->is_available,
                        'library_price' => $o->price,
                        'library_discounted_price' => $o->discounted_price,
                        'item_price' => $hasPrice ? $row->price : null,
                        'item_discounted_price' => $hasPrice ? $row->discounted_price : null,
                        'is_offered' => $offered,
                    ]);
                })->values(),
            ];
        })->values();
    }
}
