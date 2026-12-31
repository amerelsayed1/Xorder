<?php

namespace App\Services;

use App\Enums\OrderStatus;
use App\Models\Order;
use App\Models\Restaurant;
use Illuminate\Support\Carbon;

/**
 * "Sales today", in one place: the dashboard home and the Orders page both read
 * it, so they cannot disagree again (owner decision 2026-12-29).
 *
 * A sale is a COMPLETED order, as in the reports (XORD-125). What was given
 * back on those orders (`refunded_minor`, refunds and till voids alike) is taken
 * off. A refund therefore counts on the day of its sale, not on the day the
 * money was handed back; the cash of that day is the shift's figure.
 */
class DaySales
{
    /**
     * One local day of the restaurant, `$daysAgo` back. `created_at` is UTC, so
     * the restaurant's own midnights are turned into a UTC range. Queries are
     * tenant-scoped by the model, as everywhere on the dashboard.
     *
     * @return array{sales: float, orders: int}
     */
    public function for(Restaurant $restaurant, int $daysAgo = 0): array
    {
        $day = Carbon::now($restaurant->localTimezone())->subDays($daysAgo);

        $row = Order::query()
            ->where('status', OrderStatus::COMPLETED->value)
            ->whereBetween('created_at', [
                $day->copy()->startOfDay()->utc(),
                $day->copy()->endOfDay()->utc(),
            ])
            ->toBase()
            ->selectRaw('COUNT(*) as orders, COALESCE(SUM(total), 0) as sales, COALESCE(SUM(refunded_minor), 0) as refunded_minor')
            ->first();

        $refunded = (int) $row->refunded_minor / 10 ** $restaurant->currency->exponent();

        return ['sales' => round((float) $row->sales - $refunded, 2), 'orders' => (int) $row->orders];
    }

    /**
     * Every order that came in today, whatever became of it, including WhatsApp
     * orders still waiting for Accept / Reject. A count of requests, not of
     * sales: it is what a WhatsApp-only restaurant sees instead of money, since
     * the platform never learns whether those orders were paid.
     */
    public function receivedToday(Restaurant $restaurant): int
    {
        return Order::query()
            ->where('created_at', '>=', Carbon::now($restaurant->localTimezone())->startOfDay()->utc())
            ->count();
    }
}
