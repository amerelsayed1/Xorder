<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Resources\PosOrderListResource;
use App\Models\Branch;
use App\Models\Order;
use App\Models\PosShift;
use App\Models\PosTerminal;
use App\Models\PosWaiterShift;
use App\Models\TenderType;
use App\Models\User;
use App\Services\PosOrderListService;
use App\Support\CsvSafe;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * dashboard-pos-orders: the POS orders page — till sales and waiter orders,
 * read-only, behind `feature:pos` + `can:orders.read` (routes/api.php).
 */
class PosOrderController extends Controller
{
    public function __construct(private readonly PosOrderListService $list) {}

    public function index(Request $request): JsonResponse
    {
        $filters = $request->validate(PosOrderListService::rules());
        $restaurant = $request->user()->restaurant;

        $orders = $this->list->withRow($this->list->query($restaurant, $filters))->paginate(20);

        return PosOrderListResource::collection($orders)->response();
    }

    /** The filtered list as CSV (UTF-8 BOM, so Excel shows Arabic), every matching row. */
    public function export(Request $request): StreamedResponse
    {
        $filters = $request->validate(PosOrderListService::rules());
        $restaurant = $request->user()->restaurant;
        $lang = $restaurant->default_language?->value ?? 'en';
        $tz = $restaurant->localTimezone();
        $query = $this->list->withRow($this->list->query($restaurant, $filters));

        $label = fn (string $key) => __('xorder.pos_orders_export.'.$key, [], $lang);
        $headers = array_map($label, [
            'code', 'invoice', 'placed_at', 'source', 'branch', 'till', 'table',
            'customer', 'phone', 'cashier', 'waiter', 'status', 'payment_methods', 'total', 'currency',
        ]);
        $local = fn ($at) => $at?->copy()->setTimezone($tz)->format('Y-m-d H:i');
        $filename = 'pos-orders-'.($filters['day'] ?? $filters['month'] ?? now($tz)->format('Y-m-d')).'.csv';

        return response()->streamDownload(function () use ($query, $headers, $label, $local, $lang) {
            $out = fopen('php://output', 'w');
            fwrite($out, "\xEF\xBB\xBF"); // UTF-8 BOM so Excel reads Arabic correctly
            fputcsv($out, $headers);

            $query->chunk(500, function ($orders) use ($out, $label, $local, $lang) {
                foreach ($orders as $order) {
                    /** @var Order $order */
                    $row = PosOrderListResource::make($order)->resolve();
                    $branch = $row['branch'] ? ($lang === 'ar' ? ($row['branch']['name_ar'] ?: $row['branch']['name_en']) : ($row['branch']['name_en'] ?: $row['branch']['name_ar'])) : '';
                    fputcsv($out, CsvSafe::row([
                        $row['code'],
                        $row['invoice_number'] ?? '',
                        $local($order->created_at),
                        $label('source_'.$row['source']),
                        $branch,
                        $row['terminal']['name'] ?? '',
                        $row['table_label'] ?? '',
                        $row['customer_name'] ?? '',
                        $row['customer_phone'] ?? '',
                        $row['cashier_name'] ?? '',
                        $row['waiter_name'] ?? '',
                        __('xorder.orders_export.status_'.$row['status'], [], $lang),
                        implode(' + ', $row['payment_methods']),
                        $row['total'],
                        $row['currency'],
                    ]));
                }
            });

            fclose($out);
        }, $filename, ['Content-Type' => 'text/csv; charset=UTF-8']);
    }

    /**
     * Names and ids for the page's dropdowns, nothing more. The usual sources
     * (tills, shift detail, tender types) sit behind other capabilities; an
     * `orders.view` user gets only what a filter needs. Shifts are limited to
     * the chosen day or month (the latest 50 when neither is chosen).
     */
    public function filters(Request $request): JsonResponse
    {
        $filters = $request->validate(PosOrderListService::rules());
        $restaurant = $request->user()->restaurant;
        $period = $this->list->period($restaurant, $filters);

        $waiterIds = Order::query()->whereIn('source', PosOrderListService::SOURCES)
            ->whereNotNull('waiter_user_id')->distinct()->pluck('waiter_user_id');

        $tillShifts = PosShift::query()
            ->with(['terminal:id,name', 'openedBy:id,name'])
            // Overlapping the period: opened before its end, not closed before its start.
            ->when($period, fn ($q) => $q->where('opened_at', '<=', $period[1])
                ->where(fn ($w) => $w->whereNull('closed_at')->orWhere('closed_at', '>=', $period[0])))
            ->orderByDesc('opened_at')->limit($period ? 500 : 50)->get();

        $waiterShifts = PosWaiterShift::query()
            ->with('user:id,name')
            ->when($period, fn ($q) => $q->where('started_at', '<=', $period[1])
                ->where(fn ($w) => $w->whereNull('ended_at')->orWhere('ended_at', '>=', $period[0])))
            ->orderByDesc('started_at')->limit($period ? 500 : 50)->get();

        return response()->json(['data' => [
            'terminals' => PosTerminal::query()->orderBy('name')->get(['id', 'name', 'branch_id']),
            'branches' => Branch::query()->orderBy('id')->get(['id', 'name_en', 'name_ar']),
            // User has no RestaurantScope: scoped by hand.
            'waiters' => User::query()->where('restaurant_id', $restaurant->id)->whereIn('id', $waiterIds)
                ->orderBy('name')->get(['id', 'name']),
            'tender_types' => TenderType::query()->orderBy('sort_order')->orderBy('id')->get(['id', 'name', 'kind']),
            'shifts' => $tillShifts->map(fn (PosShift $s) => [
                'id' => $s->id,
                'opened_at' => $s->opened_at?->toIso8601String(),
                'closed_at' => $s->closed_at?->toIso8601String(),
                'terminal_name' => $s->terminal?->name,
                'opened_by' => $s->openedBy?->name,
            ])->values(),
            'waiter_shifts' => $waiterShifts->map(fn (PosWaiterShift $s) => [
                'id' => $s->id,
                'started_at' => $s->started_at?->toIso8601String(),
                'ended_at' => $s->ended_at?->toIso8601String(),
                'waiter_name' => $s->user?->name,
            ])->values(),
        ]]);
    }
}
