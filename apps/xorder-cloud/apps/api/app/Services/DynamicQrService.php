<?php

namespace App\Services;

use App\Models\DiningTable;
use App\Models\DynamicQr;
use App\Models\DynamicQrScanDay;
use App\Models\Restaurant;
use Illuminate\Database\QueryException;
use Illuminate\Support\Carbon;

/**
 * Where a dynamic QR code leads, and its daily scan counts
 * (docs/features/dynamic-qr BR-3 to BR-8).
 */
class DynamicQrService
{
    /**
     * The destination right now, or null when the code must not redirect:
     * disabled, its table gone, inactive or another restaurant's (BR-6).
     */
    public function resolve(DynamicQr $qr, Restaurant $restaurant): ?string
    {
        if (! $qr->is_active || $qr->trashed() || (int) $qr->restaurant_id !== (int) $restaurant->id) {
            return null;
        }

        if ($qr->target_type === DynamicQr::TARGET_MENU) {
            return $restaurant->publicUrl(); // follows slug changes (BR-5)
        }

        if ($qr->target_type !== DynamicQr::TARGET_TABLE || ! $qr->dining_table_id) {
            return null;
        }

        // Called from the public scan with no tenant in context: scope by hand.
        $table = DiningTable::withoutGlobalScopes()
            ->whereKey($qr->dining_table_id)
            ->where('restaurant_id', $restaurant->id)
            ->first();

        if (! $table || ! $table->is_active) {
            return null;
        }

        // The table's CURRENT token, so a regenerated table QR does not break
        // this code (BR-4).
        return $restaurant->tableUrl($table->public_token);
    }

    /**
     * One more scan today, atomically: increment, else create the day row;
     * a concurrent create that wins the unique index is retried as an
     * increment. Same statements on SQLite and PostgreSQL.
     */
    public function recordScan(DynamicQr $qr, Restaurant $restaurant): void
    {
        // The restaurant's own calendar day, as every other "today" in the
        // dashboard (Restaurant::today), not the server's UTC day.
        $day = $restaurant->today();
        $query = fn () => DynamicQrScanDay::query()->where('dynamic_qr_id', $qr->id)->whereDate('day', $day);

        if ($query()->increment('scans') > 0) {
            return;
        }

        try {
            DynamicQrScanDay::create(['dynamic_qr_id' => $qr->id, 'day' => $day, 'scans' => 1]);
        } catch (QueryException) {
            $query()->increment('scans');
        }
    }

    /**
     * Totals for today, the last 7 and last 30 days, and the 30-day series.
     *
     * @return array{today:int, last_7:int, last_30:int, total:int, series: list<array{day:string, scans:int}>}
     */
    public function stats(DynamicQr $qr, Restaurant $restaurant): array
    {
        $today = Carbon::parse($restaurant->today());
        $rows = $qr->relationLoaded('scanDays') ? $qr->scanDays : $qr->scanDays()->get(['day', 'scans']);
        $sumSince = fn (Carbon $from) => (int) $rows->filter(fn ($r) => $r->day->gte($from))->sum('scans');

        $byDay = $rows->mapWithKeys(fn ($r) => [$r->day->toDateString() => (int) $r->scans]);
        $series = [];
        for ($i = 29; $i >= 0; $i--) {
            $d = $today->copy()->subDays($i)->toDateString();
            $series[] = ['day' => $d, 'scans' => $byDay[$d] ?? 0];
        }

        return [
            'today' => $sumSince($today),
            'last_7' => $sumSince($today->copy()->subDays(6)),
            'last_30' => $sumSince($today->copy()->subDays(29)),
            'total' => (int) $rows->sum('scans'),
            'series' => $series,
        ];
    }
}
