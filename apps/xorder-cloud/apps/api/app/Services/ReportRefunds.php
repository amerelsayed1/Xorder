<?php

namespace App\Services;

use App\Models\Order;
use App\Models\OrderItem;
use App\Models\PosRefundLine;
use Illuminate\Support\Collection;

/**
 * What refunds take off each product in the reports (owner decision
 * 2026-12-29: reports show sales after refunds). Read-only; the refund records
 * stay the truth about money.
 *
 *  - A refunded dish takes its share of its own line (2 of 4 pieces = half).
 *    The refund's own amount is not used: it holds tax and service, and the
 *    product figures do not.
 *  - An amount off the bill names no dish (XORD-109), so it is spread over the
 *    bill's products by their sales: a tenth of the bill is a tenth of each.
 *
 * Nothing goes below zero, and quantities are untouched: the dish was sold and
 * made, only its money went back.
 */
class ReportRefunds
{
    /**
     * @param  Collection<int,Order>  $orders  with id, items, total, total_minor, refunded_minor
     * @param  callable(mixed): string  $nameOf  the report's own product name of a line
     * @return array<int,array<string,float>> order id => product name => amount to take off
     */
    public function byProduct(Collection $orders, callable $nameOf, int $exponent): array
    {
        $refunded = $orders->filter(fn (Order $o) => (int) $o->refunded_minor > 0)->keyBy('id');
        $off = [];

        // In pieces: a long range must not outgrow the database's bind limit.
        foreach ($refunded->chunk(500) as $chunk) {
            $ids = $chunk->keys()->all();
            $dishes = OrderItem::whereIn('order_id', $ids)->where('refunded_quantity', '>', 0)
                ->get(['order_id', 'name', 'quantity', 'refunded_quantity', 'line_total'])->groupBy('order_id');
            $dishMinor = PosRefundLine::query()
                ->join('pos_refunds', 'pos_refunds.id', '=', 'pos_refund_lines.pos_refund_id')
                ->whereIn('pos_refunds.order_id', $ids)
                ->groupBy('pos_refunds.order_id')
                ->selectRaw('pos_refunds.order_id as order_id, SUM(pos_refund_lines.amount_minor) as minor')
                ->toBase()->pluck('minor', 'order_id');

            foreach ($chunk as $id => $order) {
                $off[$id] = $this->forOrder($order, $dishes->get($id, collect()), (int) ($dishMinor[$id] ?? 0), $nameOf, $exponent);
            }
        }

        return $off;
    }

    /** @return array<string,float> */
    private function forOrder(Order $order, Collection $dishes, int $dishMinor, callable $nameOf, int $exponent): array
    {
        $sales = [];
        foreach (($order->items ?? []) as $line) {
            $name = $nameOf($line);
            $sales[$name] = ($sales[$name] ?? 0.0) + (float) ($line['line_total'] ?? 0);
        }

        $billMinor = (int) ($order->total_minor ?? round((float) $order->total * 10 ** $exponent));
        if ($billMinor <= 0 || (int) $order->refunded_minor >= $billMinor) {
            return $sales; // the whole bill went back
        }

        $off = [];
        foreach ($dishes as $dish) {
            $name = $nameOf(['name' => $dish->name]);
            $share = min(1, $dish->refunded_quantity / max(1, $dish->quantity));
            $off[$name] = ($off[$name] ?? 0.0) + (float) $dish->line_total * $share;
        }

        $amountShare = max(0, (int) $order->refunded_minor - $dishMinor) / $billMinor;
        foreach ($sales as $name => $sold) {
            $off[$name] = min($sold, ($off[$name] ?? 0.0) + $sold * $amountShare);
        }

        return array_intersect_key($off, $sales);
    }
}
