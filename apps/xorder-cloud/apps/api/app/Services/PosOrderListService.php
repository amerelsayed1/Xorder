<?php

namespace App\Services;

use App\Models\Order;
use App\Models\Restaurant;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Carbon;

/**
 * dashboard-pos-orders: the read-only list of till sales and waiter orders.
 *
 * Only `source` pos (rung up on a till) and waiter (sent from the handheld, or
 * a table rung on the till) — never a diner's QR order, even once it was
 * settled at the till (its `channel` becomes pos, its `source` does not).
 * Tenant scope comes from RestaurantScope on Order, so an id belonging to
 * another restaurant simply matches nothing.
 */
class PosOrderListService
{
    public const SOURCES = ['pos', 'waiter'];

    /** Validation rules for the list, the export and the filter options. @return array<string,mixed> */
    public static function rules(): array
    {
        return [
            // Restaurant-local calendar day or month; one or the other.
            'day' => ['sometimes', 'nullable', 'date_format:Y-m-d', 'prohibits:month'],
            'month' => ['sometimes', 'nullable', 'date_format:Y-m'],
            'waiter_id' => ['sometimes', 'nullable', 'integer'],
            'waiter_shift_id' => ['sometimes', 'nullable', 'integer'],
            // A till shift id, or "unpaid": a waiter order not settled yet.
            'shift_id' => ['sometimes', 'nullable', 'regex:/^(\d+|unpaid)$/'],
            'terminal_id' => ['sometimes', 'nullable', 'integer'],
            'branch_id' => ['sometimes', 'nullable', 'integer'],
            'tender_type_id' => ['sometimes', 'nullable', 'integer'],
        ];
    }

    /**
     * The chosen day or month as UTC bounds of the restaurant's own calendar,
     * the way the Orders page counts a day. Null when neither is given.
     *
     * @param  array<string,mixed>  $f
     * @return array{0: Carbon, 1: Carbon}|null
     */
    public function period(Restaurant $restaurant, array $f): ?array
    {
        $tz = $restaurant->localTimezone();

        if (! empty($f['day'])) {
            $day = Carbon::createFromFormat('Y-m-d', $f['day'], $tz);

            return [$day->copy()->startOfDay()->utc(), $day->copy()->endOfDay()->utc()];
        }
        if (! empty($f['month'])) {
            $month = Carbon::createFromFormat('Y-m-d', $f['month'].'-01', $tz);

            return [$month->copy()->startOfMonth()->utc(), $month->copy()->endOfMonth()->utc()];
        }

        return null;
    }

    /**
     * @param  array<string,mixed>  $f  validated filters
     * @return Builder<Order>
     */
    public function query(Restaurant $restaurant, array $f): Builder
    {
        $period = $this->period($restaurant, $f);
        $shift = $f['shift_id'] ?? null;

        return Order::query()
            ->whereIn('source', self::SOURCES)
            ->when($period, fn ($q) => $q->whereBetween('created_at', $period))
            ->when(! empty($f['waiter_id']), fn ($q) => $q->where('waiter_user_id', (int) $f['waiter_id']))
            ->when(! empty($f['waiter_shift_id']), fn ($q) => $q->where('pos_waiter_shift_id', (int) $f['waiter_shift_id']))
            ->when($shift === 'unpaid', fn ($q) => $q->whereNull('pos_shift_id'))
            ->when($shift !== null && $shift !== 'unpaid', fn ($q) => $q->where('pos_shift_id', (int) $shift))
            ->when(! empty($f['terminal_id']), fn ($q) => $q->where('pos_terminal_id', (int) $f['terminal_id']))
            ->when(! empty($f['branch_id']), fn ($q) => $q->where('branch_id', (int) $f['branch_id']))
            // Any of the order's payments: a split bill matches each method it used.
            ->when(! empty($f['tender_type_id']), fn ($q) => $q->whereHas(
                'payments', fn ($p) => $p->where('tender_type_id', (int) $f['tender_type_id']),
            ));
    }

    /**
     * What a row shows beyond its own columns; loaded once per page, never per row.
     *
     * @param  Builder<Order>  $query
     * @return Builder<Order>
     */
    public function withRow(Builder $query): Builder
    {
        return $query
            ->with([
                'branch:id,name_ar,name_en',
                'table:id,label',
                'posTerminal:id,name',
                'actingUser:id,name',
                'waiter:id,name',
                'posShift:id,opened_at',
                'payments:id,order_id,tender_type_id,amount_minor',
                'payments.tenderType:id,name',
            ])
            ->orderByDesc('created_at')
            ->orderByDesc('id');
    }
}
