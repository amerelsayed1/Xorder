<?php

namespace App\Services;

use App\Enums\CurrencyEnum;
use App\Enums\OrderStatus;
use App\Models\Charge;
use App\Models\Order;
use App\Models\TaxRule;

/**
 * Whether an order's stored total still lacks the tax and service its table
 * will be billed (H-20, owner decision 2026-12-29: the dashboard says so).
 *
 * A diner's round is stored at menu prices; the till's check adds the branch's
 * charges and exclusive tax when it prices the table. This only answers yes or
 * no for a label: no amount is computed here, and nothing is written.
 *
 * Bound per request (AppServiceProvider), so a list reads the rules once.
 */
class OpenTableTotals
{
    /** @var array<int, list<array<string,mixed>|null>> scopes that add to a bill, by restaurant */
    private array $scopes = [];

    public function excludeCharges(Order $order): bool
    {
        if ($order->table_id === null
            || $order->order_type !== 'dine_in'
            || ! in_array($order->status, [OrderStatus::NEW, OrderStatus::PENDING], true)
            || $this->isPriced($order)) {
            return false;
        }

        foreach ($this->scopes[$order->restaurant_id] ??= $this->load($order->restaurant_id) as $scope) {
            $types = $scope['order_types'] ?? [];
            $branches = array_map('intval', $scope['branch_ids'] ?? []);
            if (($types === [] || in_array('dine_in', $types, true))
                && ($branches === [] || in_array((int) $order->branch_id, $branches, true))) {
                return true;
            }
        }

        return false;
    }

    /** The till or waiter priced it, and no diner round was added since (that moves only `total`). */
    private function isPriced(Order $order): bool
    {
        $exponent = CurrencyEnum::tryFrom((string) $order->currency)?->exponent() ?? 2;

        return $order->total_minor !== null
            && (int) $order->total_minor === (int) round((float) $order->total * 10 ** $exponent);
    }

    /** @return list<array<string,mixed>|null> */
    private function load(int $restaurantId): array
    {
        // Inclusive tax is already inside the prices, so it does not count.
        $tax = TaxRule::where('restaurant_id', $restaurantId)->where('mode', '!=', 'inclusive')->where('rate_bp', '>', 0)->get();
        $charges = Charge::where('restaurant_id', $restaurantId)
            ->where(fn ($q) => $q->where('rate_bp', '>', 0)->orWhere('amount_minor', '>', 0))->get();

        return $tax->concat($charges)->map(fn ($row) => $row->applies_to)->all();
    }
}
