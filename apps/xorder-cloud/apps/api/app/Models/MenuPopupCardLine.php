<?php

namespace App\Models;

use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class MenuPopupCardLine extends Model
{
    use BelongsToRestaurant;

    public const ITEM = 'item';

    public const BUY = 'buy';

    public const GET = 'get';

    protected $fillable = [
        'role',
        'menu_item_id',
        'name_ar',
        'name_en',
        'quantity',
        'sort_order',
    ];

    protected function casts(): array
    {
        return [
            'quantity' => 'integer',
            'sort_order' => 'integer',
        ];
    }

    /** Deleted items included, so the dashboard can say which one is gone. */
    public function menuItem(): BelongsTo
    {
        return $this->belongsTo(MenuItem::class)->withTrashed();
    }
}
