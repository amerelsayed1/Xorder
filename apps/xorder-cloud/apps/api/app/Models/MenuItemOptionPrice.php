<?php

namespace App\Models;

use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * One item's own price for one size of a shared library size group. See
 * MenuItem::orderedOptionGroups() for how it is applied.
 */
class MenuItemOptionPrice extends Model
{
    use BelongsToRestaurant;

    protected $fillable = [
        'menu_item_id',
        'option_id',
        'price',
        'discounted_price',
        'is_offered',
    ];

    protected function casts(): array
    {
        return [
            'price' => 'decimal:2',
            'discounted_price' => 'decimal:2',
            'is_offered' => 'boolean',
        ];
    }

    public function menuItem(): BelongsTo
    {
        return $this->belongsTo(MenuItem::class);
    }

    public function option(): BelongsTo
    {
        return $this->belongsTo(Option::class);
    }
}
