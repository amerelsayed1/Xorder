<?php

namespace App\Services;

use App\Models\MenuItem;
use App\Models\MenuPopupCard;
use App\Models\MenuPopupCardLine;
use App\Models\OptionGroup;
use App\Models\Restaurant;
use App\Support\TenantContext;
use Carbon\CarbonImmutable;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * The popup a diner sees when the menu opens (menu-offers-dialog).
 *
 * View only: cards describe best sellers, deals and combos, and nothing here is
 * read by order pricing. Which cards are showing is decided once, in status(),
 * for the dashboard and the diner alike.
 */
class MenuPopupService
{
    public const LIVE = 'live';

    public const OFF = 'off';

    public const SCHEDULED = 'scheduled';

    public const ENDED = 'ended';

    public const ITEM_UNAVAILABLE = 'item_unavailable';

    /** Wall-clock format the dashboard sends and receives, in the restaurant's timezone. */
    public const LOCAL_FORMAT = 'Y-m-d\TH:i';

    /** The written fields each type keeps; the others are stored as null. */
    private const CONTENT = [
        MenuPopupCard::BEST_SELLER => [],
        MenuPopupCard::DEAL => ['title_ar', 'title_en', 'text_ar', 'text_en', 'benefit_ar', 'benefit_en', 'image_url'],
        MenuPopupCard::COMBO => ['title_ar', 'title_en', 'text_ar', 'text_en', 'image_url', 'price'],
    ];

    private const ALL_CONTENT = ['title_ar', 'title_en', 'text_ar', 'text_en', 'benefit_ar', 'benefit_en', 'image_url', 'price'];

    /**
     * Every card in the owner's order, ready for status(): items resolved with
     * the option groups the menu resolves, so a best seller's price is the
     * figure on its menu card.
     *
     * @return Collection<int, MenuPopupCard>
     */
    public function cards(Restaurant $restaurant, bool $activeOnly = false): Collection
    {
        $cards = MenuPopupCard::query()
            ->when($activeOnly, fn ($q) => $q->where('is_active', true))
            ->with([
                'lines.menuItem.category',
                'lines.menuItem.optionGroups.options',
                'lines.menuItem.sharedOptionGroups.options',
                'lines.menuItem.optionPrices',
            ])
            ->orderBy('sort_order')
            ->orderBy('id')
            ->get();

        $items = $cards->flatMap->lines->pluck('menuItem')->filter();
        if ($items->isNotEmpty()) {
            $autoGroups = OptionGroup::autoApplied()
                ->with(['options', 'categories:id'])
                ->orderBy('name_en')->orderBy('name_ar')->orderBy('id')
                ->get();

            foreach ($items as $item) {
                $item->withAutoOptionGroups($autoGroups);
                // Serving hours are read in the restaurant's timezone, which
                // the category takes from this relation (UTC without it).
                $item->category?->setRelation('restaurant', $restaurant);
            }
        }

        return $cards;
    }

    /**
     * The cards a diner sees right now.
     *
     * @return Collection<int, MenuPopupCard>
     */
    public function liveCards(Restaurant $restaurant): Collection
    {
        if (! $restaurant->menu_popup_enabled) {
            return collect();
        }

        // Public request: no signed-in tenant, so pin it for the scoped queries.
        TenantContext::overrideId($restaurant->id);

        try {
            return $this->cards($restaurant, activeOnly: true)
                ->filter(fn (MenuPopupCard $card) => $this->status($card) === self::LIVE)
                ->values();
        } finally {
            TenantContext::clearOverride();
        }
    }

    /** Is the card showing, and if not, why. The switch above all cards is not part of it. */
    public function status(MenuPopupCard $card): string
    {
        return match (true) {
            ! $card->is_active => self::OFF,
            $card->ends_at !== null && $card->ends_at->lessThanOrEqualTo(now()) => self::ENDED,
            $card->starts_at !== null && $card->starts_at->isFuture() => self::SCHEDULED,
            $card->lines->isEmpty(),
            $card->type === MenuPopupCard::BEST_SELLER && $card->lines->first()->menuItem === null,
            $card->lines->contains(fn (MenuPopupCardLine $line) => ! $this->lineAvailable($line)) => self::ITEM_UNAVAILABLE,
            default => self::LIVE,
        };
    }

    /** A typed name is always available; a menu item only while the menu serves it (BR-11). */
    public function lineAvailable(MenuPopupCardLine $line): bool
    {
        if ($line->menu_item_id === null) {
            // Neither an item nor a name: the item's row was removed for good.
            return filled($line->name_ar) || filled($line->name_en);
        }

        $item = $line->menuItem;

        return $item instanceof MenuItem
            && ! $item->trashed()
            && $item->is_available
            && $item->category !== null
            && $item->category->is_active
            && $item->category->isAvailableNow();
    }

    /** @param  array<string, mixed>  $data  validated request data */
    public function create(Restaurant $restaurant, array $data): MenuPopupCard
    {
        return DB::transaction(function () use ($restaurant, $data) {
            $this->lock($restaurant);
            $this->guardTotalLimit();

            $card = new MenuPopupCard($this->attributes($restaurant, $data));
            $card->is_active = (bool) ($data['is_active'] ?? false);
            $card->sort_order = ((int) MenuPopupCard::query()->max('sort_order')) + 1;
            $this->guardActiveLimit($card);
            $card->save();
            $this->syncLines($card, $data['lines']);

            return $card;
        });
    }

    /** @param  array<string, mixed>  $data  validated request data */
    public function update(Restaurant $restaurant, MenuPopupCard $card, array $data): MenuPopupCard
    {
        return DB::transaction(function () use ($restaurant, $card, $data) {
            $this->lock($restaurant);
            $card = $this->current($card);

            $card->fill($this->attributes($restaurant, $data));
            if (array_key_exists('is_active', $data)) {
                $card->is_active = (bool) $data['is_active'];
            }
            $this->guardActiveLimit($card);
            $card->save();
            $this->syncLines($card, $data['lines']);

            return $card;
        });
    }

    public function setActive(Restaurant $restaurant, MenuPopupCard $card, bool $active): MenuPopupCard
    {
        return DB::transaction(function () use ($restaurant, $card, $active) {
            $this->lock($restaurant);
            $card = $this->current($card);

            $card->is_active = $active;
            $this->guardActiveLimit($card);
            $card->save();

            return $card;
        });
    }

    public function delete(Restaurant $restaurant, MenuPopupCard $card): void
    {
        DB::transaction(function () use ($restaurant, $card) {
            $this->lock($restaurant);
            $this->current($card)->delete();
        });
    }

    /** The stored moment of a wall-clock time typed in the restaurant's timezone. */
    public static function toUtc(Restaurant $restaurant, ?string $local): ?CarbonImmutable
    {
        return blank($local)
            ? null
            : CarbonImmutable::createFromFormat('!'.self::LOCAL_FORMAT, $local, $restaurant->localTimezone())->utc();
    }

    /** One writer at a time per restaurant, so two saves cannot both be the tenth. */
    private function lock(Restaurant $restaurant): void
    {
        Restaurant::whereKey($restaurant->getKey())->lockForUpdate()->first();
    }

    /**
     * The card as it stands now that the lock is held. The copy the route loaded
     * may be older than a save that has just finished: writing through it would
     * skip the columns that look unchanged and mix the two saves. Gone means 404.
     */
    private function current(MenuPopupCard $card): MenuPopupCard
    {
        return MenuPopupCard::whereKey($card->getKey())->firstOrFail();
    }

    private function guardTotalLimit(): void
    {
        if (MenuPopupCard::count() >= MenuPopupCard::MAX_TOTAL) {
            throw ValidationException::withMessages([
                'is_active' => __('xorder.validation.menu_popup_total_limit', ['max' => MenuPopupCard::MAX_TOTAL]),
            ]);
        }
    }

    private function guardActiveLimit(MenuPopupCard $card): void
    {
        // Only switching a card on is refused, never an edit of one already on.
        if (! $card->is_active || ($card->exists && ! $card->isDirty('is_active'))) {
            return;
        }

        if (MenuPopupCard::where('is_active', true)->count() >= MenuPopupCard::MAX_ACTIVE) {
            throw ValidationException::withMessages([
                'is_active' => __('xorder.validation.menu_popup_limit', ['max' => MenuPopupCard::MAX_ACTIVE]),
            ]);
        }
    }

    /**
     * @param  array<string, mixed>  $data
     * @return array<string, mixed>
     */
    private function attributes(Restaurant $restaurant, array $data): array
    {
        $out = ['type' => $data['type']];

        foreach (self::ALL_CONTENT as $field) {
            if (! in_array($field, self::CONTENT[$data['type']], true)) {
                $out[$field] = null;
            } elseif (array_key_exists($field, $data)) {
                $out[$field] = $data[$field];
            }
        }

        foreach (['starts_at', 'ends_at'] as $field) {
            if (array_key_exists($field, $data)) {
                $out[$field] = self::toUtc($restaurant, $data[$field]);
            }
        }

        return $out;
    }

    /** @param  list<array<string, mixed>>  $lines */
    private function syncLines(MenuPopupCard $card, array $lines): void
    {
        $card->lines()->delete();

        foreach (array_values($lines) as $i => $line) {
            $itemId = $line['menu_item_id'] ?? null;

            $card->lines()->create([
                'role' => $line['role'],
                'menu_item_id' => $itemId,
                'name_ar' => $itemId === null ? ($line['name_ar'] ?? null) : null,
                'name_en' => $itemId === null ? ($line['name_en'] ?? null) : null,
                'quantity' => $line['quantity'] ?? 1,
                'sort_order' => $i,
            ]);
        }

        $card->unsetRelation('lines');
    }
}
