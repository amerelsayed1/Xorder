<?php

namespace App\Services;

use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Exceptions\PosApiException;
use App\Models\PosTerminal;
use App\Models\User;

/**
 * POS-BE-039 — a supervisor's approval, given on the till, stands in for a
 * permission the cashier does not hold.
 *
 * The till asks a supervisor for their PIN before a discount, a price change,
 * a refund or a cash movement the cashier may not do alone, and names that
 * person on the request. The platform cannot check the PIN; it checks that the
 * person named may do the act. The cashier stays the acting user: an approver
 * is recorded beside them and never becomes the audit actor.
 */
class PosApprovalService
{
    /**
     * Either the acting user or the approver must hold `$capability`.
     *
     * A null `$actor` is §006's v1 relaxation (terminal-only attribution, no
     * capability check). An approver who IS named must be a real, active user
     * of this restaurant, or the record would name a stranger.
     *
     * One exception (owner, 2026-12-28): a supervisor suspended before the till
     * synced does not hold up what the acting user may do alone. It is accepted
     * on their own permission, and the suspended person is not returned.
     *
     * @param  string  $field  the request field naming the approver
     * @return ?User the approver to record, if any
     */
    public function authorize(
        PosTerminal $terminal,
        ?User $actor,
        ?int $approverId,
        TenantCapability $capability,
        string $field,
    ): ?User {
        $approver = $approverId === null ? null : $this->approver($terminal, $approverId, $field);
        $actorMay = $actor !== null && $actor->holdsTenantCapability($capability);

        if ($approver !== null && $approver->status !== UserStatus::ACTIVE) {
            if ($actorMay) {
                return null;
            }

            throw $this->unknownUser($field);
        }

        if ($actor !== null
            && ! $actorMay
            && ! ($approver?->holdsTenantCapability($capability) ?? false)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, ['capability' => $capability->value]);
        }

        return $approver;
    }

    /** Of this restaurant, whatever their status; anyone else is unknown. */
    private function approver(PosTerminal $terminal, int $userId, string $field): User
    {
        $user = User::where('restaurant_id', $terminal->restaurant_id)->find($userId);

        if ($user === null || ! $user->isTenantUser()) {
            throw $this->unknownUser($field);
        }

        return $user;
    }

    private function unknownUser(string $field): PosApiException
    {
        return new PosApiException('VALIDATION_FAILED', 422, [
            'errors' => [$field => ['Unknown user.']],
        ]);
    }
}
