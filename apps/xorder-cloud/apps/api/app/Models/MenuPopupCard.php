<?php

namespace App\Models;

use App\Models\Concerns\Auditable;
use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

/**
 * One card of the popup that opens with the diner menu. View only: the cart,
 * the order and the till never read it (menu-offers-dialog, BR-13).
 */
class MenuPopupCard extends Model
{
    use Auditable, BelongsToRestaurant;

    public const BEST_SELLER = 'best_seller';

    public const DEAL = 'deal';

    public const COMBO = 'combo';

    public const TYPES = [self::BEST_SELLER, self::DEAL, self::COMBO];

    /** How many cards may be switched on at once (BR-3). */
    public const MAX_ACTIVE = 10;

    /** Cards kept, switched on or not: the dashboard loads them all at once. */
    public const MAX_TOTAL = 100;

    protected $fillable = [
        'type',
        'title_ar',
        'title_en',
        'text_ar',
        'text_en',
        'benefit_ar',
        'benefit_en',
        'image_url',
        'price',
        'is_active',
        'starts_at',
        'ends_at',
        'sort_order',
    ];

    protected function casts(): array
    {
        return [
            'price' => 'decimal:2',
            'is_active' => 'boolean',
            'starts_at' => 'datetime',
            'ends_at' => 'datetime',
            'sort_order' => 'integer',
        ];
    }

    public function lines(): HasMany
    {
        return $this->hasMany(MenuPopupCardLine::class)->orderBy('sort_order')->orderBy('id');
    }

    protected function auditLabel(): string
    {
        return $this->title_en ?? $this->title_ar ?? '#'.$this->getKey();
    }
}
