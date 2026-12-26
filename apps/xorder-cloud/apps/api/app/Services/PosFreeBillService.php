<?php

namespace App\Services;

use App\Enums\TenantCapability;
use App\Enums\UserStatus;
use App\Exceptions\PosApiException;
use App\Models\Order;
use App\Models\PosTerminal;
use App\Models\User;

/**
 * XORD-107 — a "free bill": a till sale or table bill closed at 0.00 because
 * everything on it was discounted away.
 *
 * Owner's rules (2026-12-14): it always carries a supervisor's approval, a
 * reason code and who received it (the staff member for a staff meal,
 * otherwise the customer's name and phone), and it is counted in the shift and
 * sales reports. Accepted only when the SERVER's total is 0; the till's own
 * figure is never trusted.
 *
 * The approver is checked, not just recorded: an ACTIVE tenant user of the
 * terminal's restaurant who holds `pos.discount` (the owner holds every
 * capability). The platform keeps no per-person discount ceiling (that lives
 * on the till), so `pos.discount` — the verb that already gates giving value
 * away on an order — is the closest server-side meaning of "supervisor".
 *
 * Stored without a migration, in `orders.pos_meta.free_bill`.
 */
class PosFreeBillService
{
    /** Whether an order's stored meta marks it as a free bill. */
    public static function isFreeBill(?array $posMeta): bool
    {
        return is_array($posMeta['free_bill'] ?? null);
    }

    /**
     * Resolve and check the people a free bill names, before anything is
     * written. Deliberately not PosOrderService::resolveActor: that one makes
     * the user the audit actor of the request, and the approver is not the
     * person ringing the sale.
     *
     * @param  array<string,mixed>  $freeBill  the validated `free_bill` object
     * @return array{approver: User, staff: ?User}
     */
    public function resolve(PosTerminal $terminal, array $freeBill): array
    {
        $approver = $this->tenantUser($terminal, (int) $freeBill['approved_by_user_id'], true);
        if ($approver === null) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['free_bill.approved_by_user_id' => ['Unknown user.']],
            ]);
        }
        if (! $approver->holdsTenantCapability(TenantCapability::POS_DISCOUNT)) {
            throw new PosApiException('POS_CAPABILITY_MISSING', 403, [
                'capability' => TenantCapability::POS_DISCOUNT->value,
            ]);
        }

        $staff = null;
        if (($freeBill['recipient']['kind'] ?? null) === 'staff') {
            // Who ate it: any staff account of this restaurant, active or not
            // (a meal eaten before a deactivation is still theirs).
            $staff = $this->tenantUser($terminal, (int) $freeBill['recipient']['staff_user_id'], false);
            if ($staff === null) {
                throw new PosApiException('VALIDATION_FAILED', 422, [
                    'errors' => ['free_bill.recipient.staff_user_id' => ['Unknown user.']],
                ]);
            }
        }

        return ['approver' => $approver, 'staff' => $staff];
    }

    /** 422 unless the server's total is exactly 0. */
    public function assertTotalIsZero(int $totalMinor): void
    {
        if ($totalMinor !== 0) {
            throw new PosApiException('VALIDATION_FAILED', 422, [
                'errors' => ['free_bill' => [
                    'A free bill closes a bill whose total is 0; this one totals '.$totalMinor.'.',
                ]],
            ]);
        }
    }

    /**
     * The `pos_meta.free_bill` record.
     *
     * @param  array<string,mixed>  $freeBill
     * @return array<string,mixed>
     */
    public function meta(array $freeBill, User $approver, ?User $staff, int $valueGivenMinor): array
    {
        $recipient = $freeBill['recipient'];
        $isStaff = $recipient['kind'] === 'staff';

        return [
            'approved_by' => ['user_id' => $approver->id, 'name' => $approver->name],
            'reason_code' => $freeBill['reason_code'],
            'reason' => $freeBill['reason'] ?? null,
            'recipient' => [
                'kind' => $recipient['kind'],
                'staff_user_id' => $staff?->id,
                'name' => $isStaff
                    ? (($recipient['name'] ?? null) ?: $staff?->name)
                    : $recipient['name'],
                // A staff meal records who ate it, not their phone.
                'phone' => $isStaff ? null : $recipient['phone'],
            ],
            'value_given_minor' => $valueGivenMinor,
            'recorded_at' => now()->toIso8601String(),
        ];
    }

    /**
     * A customer recipient becomes the order's customer snapshot, unless the
     * sale already named one (a customer record on the ticket wins).
     *
     * @param  array<string,mixed>  $meta  as built by meta()
     */
    public function applyCustomer(Order $order, array $meta): void
    {
        if ($meta['recipient']['kind'] !== 'customer') {
            return;
        }
        if (blank($order->customer_name)) {
            $order->customer_name = $meta['recipient']['name'];
        }
        if (blank($order->customer_phone)) {
            $order->customer_phone = $meta['recipient']['phone'];
        }
    }

    /** One audit row per free bill. No phone in it: kind and staff id only. */
    public function audit(Order $order, PosTerminal $terminal, ?User $actor, array $meta): void
    {
        AuditLogger::record('pos_order.free_bill', [
            'restaurant_id' => $order->restaurant_id,
            'actor' => $actor,
            'actor_role' => $actor === null ? 'TERMINAL' : null,
            'auditable' => $order,
            'description' => sprintf('POS order %s closed as a free bill', $order->invoice_number),
            'properties' => [
                'invoice_number' => $order->invoice_number,
                'approved_by_user_id' => $meta['approved_by']['user_id'],
                'reason_code' => $meta['reason_code'],
                'recipient_kind' => $meta['recipient']['kind'],
                'staff_user_id' => $meta['recipient']['staff_user_id'],
                'value_given_minor' => $meta['value_given_minor'],
                'terminal' => $terminal->terminal_id,
            ],
        ]);
    }

    /**
     * The wire/dashboard shape of a stored free bill, or null.
     *
     * @return array<string,mixed>|null
     */
    public static function present(?array $posMeta): ?array
    {
        if (! self::isFreeBill($posMeta)) {
            return null;
        }
        $fb = $posMeta['free_bill'];

        return [
            'approved_by' => $fb['approved_by'] ?? null,
            'reason_code' => $fb['reason_code'] ?? null,
            'reason' => $fb['reason'] ?? null,
            'recipient' => $fb['recipient'] ?? null,
            'value_given_minor' => (int) ($fb['value_given_minor'] ?? 0),
            'recorded_at' => $fb['recorded_at'] ?? null,
        ];
    }

    private function tenantUser(PosTerminal $terminal, int $userId, bool $activeOnly): ?User
    {
        $user = User::where('restaurant_id', $terminal->restaurant_id)
            ->when($activeOnly, fn ($q) => $q->where('status', UserStatus::ACTIVE))
            ->find($userId);

        return $user !== null && $user->isTenantUser() ? $user : null;
    }
}
