<?php

namespace App\Http\Resources;

use App\Models\MenuPopupCard;
use App\Models\Restaurant;
use App\Services\MenuPopupService;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * A popup card for the dashboard, with the reason it is or is not showing.
 *
 * @mixin MenuPopupCard
 */
class MenuPopupCardResource extends JsonResource
{
    public function toArray(Request $request): array
    {
        $popup = app(MenuPopupService::class);
        $restaurant = $request->user()->restaurant;

        return [
            'id' => $this->id,
            'type' => $this->type,
            'title_ar' => $this->title_ar,
            'title_en' => $this->title_en,
            'text_ar' => $this->text_ar,
            'text_en' => $this->text_en,
            'benefit_ar' => $this->benefit_ar,
            'benefit_en' => $this->benefit_en,
            'image_url' => $this->image_url,
            'price' => $this->price,
            'is_active' => $this->is_active,
            'starts_at' => $this->local('starts_at', $restaurant),
            'ends_at' => $this->local('ends_at', $restaurant),
            'sort_order' => $this->sort_order,
            'status' => $popup->status($this->resource),
            'lines' => $this->lines->map(fn ($line) => [
                'id' => $line->id,
                'role' => $line->role,
                'menu_item_id' => $line->menu_item_id,
                // A menu item is named by the menu; a typed line by itself.
                'name_ar' => $line->menuItem ? $line->menuItem->name_ar : $line->name_ar,
                'name_en' => $line->menuItem ? $line->menuItem->name_en : $line->name_en,
                'image_url' => $line->menuItem?->image_url,
                'quantity' => $line->quantity,
                'is_available' => $popup->lineAvailable($line),
                'is_deleted' => $line->menuItem
                    ? $line->menuItem->trashed()
                    : blank($line->name_ar) && blank($line->name_en),
            ])->values(),
        ];
    }

    /** The restaurant's own wall-clock time, so no browser timezone is involved. */
    private function local(string $field, Restaurant $restaurant): ?string
    {
        return $this->{$field}?->copy()
            ->setTimezone($restaurant->localTimezone())
            ->format(MenuPopupService::LOCAL_FORMAT);
    }
}
