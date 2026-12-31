<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * A waiter's phone (POS-BE-033). Created by its first sign-in; the token is
 * shown once and kept only as an HMAC. Always queried with an explicit
 * restaurant_id: the wire resolves the tenant from the slug first.
 */
class PosWaiterDevice extends Model
{
    /** Works every branch's tables. */
    public const SCOPE_ALL = 'all';

    /** Works the tables of `branch_id` only. */
    public const SCOPE_BRANCH = 'branch';

    /** New in a restaurant with several branches: no tables until one is chosen. */
    public const SCOPE_WAITING = 'waiting';

    protected $guarded = [];

    protected $hidden = ['token_hash'];

    protected function casts(): array
    {
        return ['last_seen_at' => 'datetime', 'revoked_at' => 'datetime'];
    }

    /** @return BelongsTo<Branch, $this> */
    public function branch(): BelongsTo
    {
        return $this->belongsTo(Branch::class);
    }

    /**
     * Tied to a branch that was deleted or deactivated: nobody works on this
     * phone until the branch is active again or another is chosen (XORD-203).
     */
    public function branchClosed(): bool
    {
        return $this->branch_scope === self::SCOPE_BRANCH && ! $this->branch?->is_active;
    }

    /** The one branch whose tables this phone may touch; null is every branch, 0 is none. */
    public function tableBranchId(): ?int
    {
        return $this->branch_scope === self::SCOPE_ALL ? null : (int) $this->branch_id;
    }

    public function isRevoked(): bool
    {
        return $this->revoked_at !== null;
    }
}
