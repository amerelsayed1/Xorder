<?php

namespace App\Http\Resources\Public;

use App\Models\MenuPopupCard;
use App\Support\PublicImageUrl;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * A popup card as the diner sees it. Display fields only: no menu item ids,
 * because nothing in the popup can be tapped or ordered (BR-15).
 *
 * @mixin MenuPopupCard
 */
class MenuPopupCardPublicResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $base = ['id' => $this->id, 'type' => $this->type];

        if ($this->type === MenuPopupCard::BEST_SELLER) {
            $item = $this->lines->first()->menuItem;
            // The same pair the item's own menu card shows.
            [$price, $discountedPrice] = $item->displayPricing();

            return $base + [
                'title_ar' => $item->name_ar,
                'title_en' => $item->name_en,
                'image_url' => PublicImageUrl::relative($item->image_url),
                'price' => $price,
                'discounted_price' => $discountedPrice,
            ];
        }

        return $base + [
            'title_ar' => $this->title_ar,
            'title_en' => $this->title_en,
            'text_ar' => $this->text_ar,
            'text_en' => $this->text_en,
            'benefit_ar' => $this->benefit_ar,
            'benefit_en' => $this->benefit_en,
            'image_url' => PublicImageUrl::relative($this->image_url),
            'price' => $this->price,
            'lines' => $this->lines->map(fn ($line) => [
                'role' => $line->role,
                'name_ar' => $line->menuItem ? $line->menuItem->name_ar : $line->name_ar,
                'name_en' => $line->menuItem ? $line->menuItem->name_en : $line->name_en,
                'quantity' => $line->quantity,
                // Pictures the card when the owner gave it no photo of its own.
                'image_url' => PublicImageUrl::relative($line->menuItem?->image_url),
            ])->values(),
        ];
    }
}
