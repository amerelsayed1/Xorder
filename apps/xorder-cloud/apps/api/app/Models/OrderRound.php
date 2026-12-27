<?php

namespace App\Models;

use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class OrderRound extends Model
{
    use BelongsToRestaurant;

    protected $fillable = ['order_id', 'menu_session_id', 'sequence', 'total', 'note', 'submitted_at'];

    protected function casts(): array
    {
        return [
            'total' => 'decimal:2',
            'submitted_at' => 'datetime',
            'review_reasons' => 'array',
            'checked_at' => 'datetime',
        ];
    }

    /** dine-in-order-review-flag: flagged for a staff check and not yet cleared. */
    public function needsCheck(): bool
    {
        return ! empty($this->review_reasons) && $this->checked_at === null;
    }

    public function order(): BelongsTo
    {
        return $this->belongsTo(Order::class);
    }

    public function items(): HasMany
    {
        return $this->hasMany(OrderItem::class);
    }
}
