<?php

namespace App\Models;

use App\Models\Concerns\BelongsToRestaurant;
use Illuminate\Database\Eloquent\Model;

/**
 * tax-change-safety: one version of a restaurant's money settings. `rules` is
 * `{tax_rules: [...], charges: [...]}`, the raw rows as they were. Written
 * only by PosMoneyRevisions, never from request input.
 */
class PosMoneyRevision extends Model
{
    use BelongsToRestaurant;

    public const UPDATED_AT = null;

    protected $guarded = ['*'];

    protected function casts(): array
    {
        return [
            'revision' => 'integer',
            'rules' => 'array',
            'superseded_at' => 'datetime',
        ];
    }
}
