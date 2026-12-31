<?php

namespace App\Services;

use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Exceptions\PosApiException;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\User;

/**
 * Who is acting on a till, and whether the till is on the clock, for the calls
 * where naming a staff member is required (POS-BE-033 accept / reject / handled).
 *
 * The same rules as the table calls (PosTableCheckService::actor): the staff
 * member is of the terminal's restaurant, active, a tenant user and holds the
 * capability. Errors use the POS envelope (PosApiException), not the waiter wire.
 */
class PosStaffGuard
{
    /** The verified staff member; every audit row of this request then carries their name. */
    public function actor(PosTerminal $terminal, int $userId, TenantCapability $required): User
    {
        // Active users only: a suspended user's id must not still authorise (XORD-080).
        $user = User::where('restaurant_id', $terminal->restaurant_id)
            ->where('status', UserStatus::ACTIVE)
            ->find($userId);

        // A user of another restaurant is unknown here, not forbidden.
        if ($user === null || ! $user->isTenantUser()) {
            throw new PosApiException('VALIDATION_FAILED', 422, ['errors' => ['acting_user_id' => ['Unknown user.']]]);
        }

        if (! $user->holdsTenantCapability($required)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => $required->value]);
        }

        AuditLogger::attachPosActingUser($user);

        return $user;
    }

    /** The terminal's open shift, or SHIFT_REQUIRED (403). */
    public function openShift(PosTerminal $terminal): PosShift
    {
        $shift = PosShift::where('pos_terminal_id', $terminal->id)
            ->where('status', PosShift::STATUS_OPEN)
            ->latest('id')
            ->first();

        if ($shift === null) {
            throw new PosApiException('SHIFT_REQUIRED', 403);
        }

        return $shift;
    }
}
