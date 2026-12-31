<?php

namespace App\Http\Controllers\Dashboard;

use App\Enums\OrderStatus;
use App\Enums\PickupStatus;
use App\Enums\TableVisitStatus;
use App\Http\Controllers\Controller;
use App\Http\Resources\OrderResource;
use App\Models\DiningTable;
use App\Models\Notification;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Services\AuditLogger;
use App\Services\DaySales;
use App\Services\GuestPagingService;
use App\Support\CsvSafe;
use Closure;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;
use Symfony\Component\HttpFoundation\StreamedResponse;

class OrderController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $this->validateFilters($request);
        $restaurant = $request->user()->restaurant;

        // Everything the toolbar narrows by EXCEPT the status tabs. The counts
        // are drawn on the tabs themselves, so they have to answer "what would
        // I get if I clicked this?" — which means the search term, the type and
        // the date range apply to them and the selected status does not.
        $scoped = $this->scopedQuery($request, $restaurant);

        $orders = $this->withListRelations($scoped())
            ->when($request->filled('status'), fn ($q) => $q->where('status', $request->input('status')))
            ->latest()
            ->paginate(20);

        return OrderResource::collection($orders)
            ->additional(['summary' => $this->summary($restaurant, $scoped)])
            ->response();
    }

    /**
     * The filtered list as CSV — every row the current filters match (status
     * tab included), not just the page on screen. Streamed in chunks so a
     * year of orders never sits in memory at once.
     */
    public function export(Request $request): StreamedResponse
    {
        $this->validateFilters($request);
        $restaurant = $request->user()->restaurant;
        $lang = $restaurant->default_language?->value ?? 'en';
        $tz = $restaurant->localTimezone();

        $query = $this->withListRelations($this->scopedQuery($request, $restaurant)())
            ->when($request->filled('status'), fn ($q) => $q->where('status', $request->input('status')))
            ->latest();

        $label = fn (string $key) => __('xorder.orders_export.'.$key, [], $lang);
        $headers = array_map($label, [
            'code', 'placed_at', 'type', 'source', 'branch', 'table', 'customer', 'phone',
            'items', 'total', 'currency', 'status', 'payment', 'handled_by', 'closed_at',
            'minutes_to_complete', 'cancellation_reason', 'note',
        ]);

        $local = fn ($at) => $at?->copy()->setTimezone($tz)->format('Y-m-d H:i');
        $name = fn ($model) => $model ? ($lang === 'ar' ? ($model->name_ar ?: $model->name_en) : ($model->name_en ?: $model->name_ar)) : '';

        $filename = 'orders-'.now($tz)->format('Y-m-d').'.csv';

        return response()->streamDownload(function () use ($query, $headers, $label, $local, $name, $lang) {
            $out = fopen('php://output', 'w');
            fwrite($out, "\xEF\xBB\xBF"); // UTF-8 BOM so Excel reads Arabic correctly
            fputcsv($out, $headers);

            $query->chunk(500, function ($orders) use ($out, $label, $local, $name, $lang) {
                foreach ($orders as $order) {
                    $resource = OrderResource::make($order)->resolve();
                    $items = collect($order->items ?? [])->sum(fn ($i) => (int) ($i['qty'] ?? 1));
                    fputcsv($out, CsvSafe::row([
                        $order->code(),
                        $local($order->created_at),
                        $order->order_type ? __('xorder.orders_export.type_'.$order->order_type, [], $lang) : '',
                        $order->source ? __('xorder.orders_export.source_'.$order->source, [], $lang) : '',
                        $name($order->branch),
                        $order->table?->label ?? '',
                        $order->customer_name ?? '',
                        $order->customer_phone ?? '',
                        $items,
                        $order->total,
                        $order->currency,
                        $label('status_'.$order->status->value),
                        $resource['payment_status'] ?? '',
                        $resource['handled_by_name'] ?? '',
                        $local($order->completed_at ?? $order->cancelled_at),
                        $resource['minutes_to_complete'] ?? '',
                        $order->cancellation_reason ?? '',
                        $order->note ?? '',
                    ]));
                }
            });

            fclose($out);
        }, $filename, ['Content-Type' => 'text/csv; charset=UTF-8']);
    }

    private function validateFilters(Request $request): void
    {
        $request->validate([
            'status' => ['sometimes', Rule::in(OrderStatus::values())],
            'order_type' => ['sometimes', Rule::in(['dine_in', 'pickup', 'delivery'])],
            'table_id' => ['sometimes', 'integer'],
            'q' => ['sometimes', 'nullable', 'string', 'max:80'],
            // Restaurant-local calendar days, inclusive at both ends.
            'from' => ['sometimes', 'nullable', 'date_format:Y-m-d'],
            'to' => ['sometimes', 'nullable', 'date_format:Y-m-d', 'after_or_equal:from'],
        ]);
    }

    /**
     * The list's filters as a reusable query factory (tabs, list and export
     * all start from it).
     *
     * @return Closure(): Builder<Order>
     */
    private function scopedQuery(Request $request, Restaurant $restaurant): Closure
    {
        $term = trim((string) $request->input('q', ''));

        // Till sales and waiter orders live on their own page now
        // (dashboard-pos-orders, owner decision 2026-12-26, reversing S2-1):
        // this list, its tab counts and its export hold online, WhatsApp and
        // QR orders only — a diner's QR order stays here even once it was
        // settled at the till (its source is still the diner's).
        // `takeaway` stays a Pickup synonym for rows stored that way.
        $typeSynonyms = ['pickup' => ['pickup', 'takeaway', 'take_away']];
        $types = $typeSynonyms[$request->input('order_type')] ?? [$request->input('order_type')];

        // A day is the restaurant's day, not the server's: the local midnight
        // boundaries are converted to UTC and matched on the raw column, the
        // same way StatsController counts "today".
        $tz = $restaurant->localTimezone();
        $from = $request->filled('from') ? Carbon::parse($request->input('from'), $tz)->startOfDay()->utc() : null;
        $to = $request->filled('to') ? Carbon::parse($request->input('to'), $tz)->endOfDay()->utc() : null;

        return fn () => Order::query()
            ->whereNotIn('source', self::POS_SOURCES)
            ->when($request->filled('order_type'), fn ($q) => $q->whereIn('order_type', $types))
            ->when($request->filled('table_id'), fn ($q) => $q->where('table_id', $request->integer('table_id')))
            ->when($from, fn ($q) => $q->where('created_at', '>=', $from))
            ->when($to, fn ($q) => $q->where('created_at', '<=', $to))
            ->when($term !== '', fn ($q) => $q->where(function ($w) use ($term) {
                $w->where('customer_name', 'like', '%'.$term.'%')
                    ->orWhere('customer_phone', 'like', '%'.$term.'%');

                // Codes are shown as ORD-<id>, so both halves of what staff read
                // off the screen ("ORD-1024" or just "1024") find the row.
                if (preg_match('/(\\d+)$/', $term, $m)) {
                    $w->orWhere('id', (int) $m[1]);
                }
            }));
    }

    /**
     * What a row needs beyond its own columns: rounds for the item summary,
     * branch for its name, the three people who may have handled it, and the
     * paid sum a till order's payment state is derived from.
     *
     * @param  Builder<Order>  $query
     * @return Builder<Order>
     */
    private function withListRelations(Builder $query): Builder
    {
        return $query
            ->with([
                'rounds.items',
                'branch:id,name_ar,name_en',
                'canceller:id,name',
                'completer:id,name',
                'actingUser:id,name',
                'table:id,label',
            ])
            ->withSum('payments', 'amount_minor');
    }

    /**
     * Tab counts and the day's headline figures, in one trip with the list.
     *
     * Counts come from the same narrowed query the list does, so a tab never
     * promises rows the search would hide. The day figures are deliberately
     * unfiltered — they describe the restaurant's day, not the current view —
     * and turn over at the restaurant's own midnight, the same boundary the
     * views counter and the reports use.
     *
     * @param  Closure(): Builder<Order>  $scoped
     * @return array<string, mixed>
     */
    private function summary(Restaurant $restaurant, Closure $scoped): array
    {
        // toBase() drops the enum cast on `status`, which would otherwise come
        // back as an object and cannot key an array.
        $byStatus = $scoped()->toBase()
            ->selectRaw('status, count(*) as aggregate')
            ->groupBy('status')
            ->pluck('aggregate', 'status');

        $counts = ['all' => (int) $byStatus->sum()];
        foreach (OrderStatus::values() as $status) {
            $counts[$status] = (int) ($byStatus[$status] ?? 0);
        }

        $dayStart = now($restaurant->localTimezone())->startOfDay()->utc();
        // The same figure as the dashboard home, from the same place.
        $sales = app(DaySales::class)->for($restaurant);

        return [
            'counts' => $counts,
            'metrics' => [
                'new_orders' => $this->queue()->where('status', OrderStatus::NEW)->count(),
                'pending_orders' => $this->queue()->where('status', OrderStatus::PENDING)->count(),
                'orders_today' => Order::where('created_at', '>=', $dayStart)
                    ->where('status', '!=', OrderStatus::PENDING->value)->count(),
                // Includes the pending ones; orders_today does not.
                'received_today' => app(DaySales::class)->receivedToday($restaurant),
                'completed_today' => $sales['orders'],
                'sales_today' => number_format($sales['sales'], 2, '.', ''),
                'currency' => $restaurant->currency?->value,
            ],
        ];
    }

    /** Sources shown on the POS orders page instead of here (dashboard-pos-orders). */
    private const POS_SOURCES = ['pos', 'waiter'];

    /**
     * The orders this page's queue counts point at: a NEW waiter order is on
     * the POS orders page, so the menu badge must not send staff here for it.
     *
     * @return Builder<Order>
     */
    private function queue(): Builder
    {
        return Order::query()->whereNotIn('source', self::POS_SOURCES);
    }

    /** Lightweight badge for the dashboard nav: how many NEW orders wait. */
    public function newCount(): JsonResponse
    {
        return response()->json([
            'data' => [
                'new_orders' => $this->queue()->where('status', OrderStatus::NEW)->count(),
                // WhatsApp orders waiting for Accept / Reject.
                'pending_orders' => $this->queue()->where('status', OrderStatus::PENDING)->count(),
            ],
        ]);
    }

    /**
     * Accept a pending WhatsApp order: it becomes a normal NEW order. Safe to
     * repeat (a second tap, or two staff at once, finds it already NEW and
     * changes nothing); an order that was rejected or already handled is a 422.
     */
    public function accept(Request $request, Order $order): JsonResponse
    {
        return $this->decide($request, $order, OrderStatus::NEW);
    }

    /** Reject a pending WhatsApp order: it is cancelled, with an optional reason. */
    public function reject(Request $request, Order $order): JsonResponse
    {
        $request->validate(['reason' => ['sometimes', 'nullable', 'string', 'max:255']]);

        return $this->decide($request, $order, OrderStatus::CANCELLED);
    }

    private function decide(Request $request, Order $order, OrderStatus $to): JsonResponse
    {
        $ok = DB::transaction(function () use ($request, $order, $to) {
            // XORD-119: accepting a table order touches the table's bill, so
            // lock in the order table settle uses (table, visit, then orders),
            // never the order first, or the two could deadlock on PostgreSQL.
            $visit = null;
            if ($to === OrderStatus::NEW && $order->table_visit_id !== null) {
                if ($order->table_id !== null) {
                    DiningTable::whereKey($order->table_id)->lockForUpdate()->first();
                }
                $visit = TableVisit::whereKey($order->table_visit_id)->lockForUpdate()->first();
            }

            // Lock the row so two simultaneous decisions cannot both win; the
            // loser re-reads the new status below. (lockForUpdate is a no-op on
            // SQLite, so the race is only exercised on PostgreSQL.)
            $locked = Order::whereKey($order->id)->lockForUpdate()->firstOrFail();

            // Accepted onto a table's bill already (XORD-119): a retried accept
            // is a no-op, a reject after it is not allowed. Asked first: the
            // emptied order is CANCELLED, which a reject would take as its own.
            if ($locked->isMergedIntoBill()) {
                return $to === OrderStatus::NEW;
            }
            if ($locked->status === $to) {
                return true; // already decided the same way: no-op
            }
            if ($locked->status !== OrderStatus::PENDING) {
                return false;
            }

            $mergedInto = null;
            if ($to === OrderStatus::NEW && $locked->table_visit_id !== null) {
                // The table was settled, voided or expired while this waited:
                // there is no bill to join. Staff reject it instead.
                if ($visit === null || $visit->status !== TableVisitStatus::OPEN) {
                    return 'table_closed';
                }
                $mergedInto = $this->joinTableBill($locked, $visit);
            }

            if ($mergedInto !== null) {
                AuditLogger::record('order.accepted', [
                    'restaurant_id' => $locked->restaurant_id,
                    'actor' => $request->user(),
                    'auditable' => $locked,
                    'description' => sprintf('WhatsApp order %s accepted onto table bill %s', $locked->code(), $mergedInto->code()),
                    'properties' => ['merged_into_order_id' => $mergedInto->id, 'table_visit_id' => $visit->id],
                ]);
                $this->markAlertRead($locked);

                return true;
            }

            $locked->status = $to;
            if ($to === OrderStatus::CANCELLED) {
                $reason = trim((string) $request->input('reason', ''));
                $locked->cancelled_at = Carbon::now();
                $locked->cancelled_by = $request->user()->id;
                $locked->cancellation_reason = $reason !== '' ? $reason : null;
            }
            $locked->save();

            AuditLogger::record('order.'.($to === OrderStatus::NEW ? 'accepted' : 'rejected'), [
                'restaurant_id' => $locked->restaurant_id,
                'actor' => $request->user(),
                'auditable' => $locked,
                'description' => sprintf('WhatsApp order %s %s', $locked->code(), $to === OrderStatus::NEW ? 'accepted' : 'rejected'),
            ]);

            // XORD-119: accepted with no running bill on the visit yet, it is
            // the table's bill now; the check changed, so a till holding the
            // older one is told CHECK_CHANGED before it takes money.
            if ($visit !== null && $to === OrderStatus::NEW) {
                TableVisit::whereKey($visit->id)->increment('check_version');
            }

            $this->markAlertRead($locked);

            return true;
        });

        if ($ok === 'table_closed') {
            return response()->json(['message' => __('xorder.messages.pending_order_table_closed')], 422);
        }
        if (! $ok) {
            return $this->changedElsewhere($order, 422);
        }

        return response()->json([
            'data' => OrderResource::make($this->withListRelations(Order::whereKey($order->id))->firstOrFail()),
            'message' => __('xorder.messages.order_updated'),
        ]);
    }

    /**
     * XORD-159: refused because a colleague decided first. Says who and what,
     * with the order as it is now so the screen can show it.
     */
    private function changedElsewhere(Order $order, int $http): JsonResponse
    {
        $now = $this->withListRelations(Order::whereKey($order->id))->firstOrFail();
        $who = $now->handledByName();

        // Stored CANCELLED, but it was accepted: its food is on the table's bill.
        $message = $now->isMergedIntoBill() ? __('xorder.messages.order_joined_bill_elsewhere') : __('xorder.messages.order_changed_elsewhere'.($who === null ? '' : '_by'), [
            'name' => $who,
            'status' => __('xorder.orders_export.status_'.$now->status->value),
        ]);

        return response()->json([
            'message' => $message,
            'code' => 'ORDER_CHANGED',
            'data' => OrderResource::make($now),
        ], $http);
    }

    /** Decided: its "new order" alert is no longer unread. */
    private function markAlertRead(Order $order): void
    {
        Notification::query()
            ->where('type', 'order.created')
            ->where('data->order_id', (string) $order->id)
            ->whereNull('read_at')
            ->update(['read_at' => Carbon::now()]);
    }

    /**
     * XORD-119: put an accepted WhatsApp table order on the table's running
     * bill, exactly as a system-mode QR round joins it
     * (Public\PublicOrderController::store): its rounds and lines move onto the
     * visit's NEW order and its items are appended. Money fields are left to
     * settle, which prices the bill from its rounds (XORD-073). With no bill
     * yet, nothing moves: the caller makes this order NEW and it is the bill.
     *
     * The emptied order stays as the record of the diner's submission,
     * pointing at the bill in pos_meta.merged_into_order_id. It is CANCELLED
     * (with no who, when or reason: nobody rejected it) because every count —
     * sales, reports, the stats and insights tiles, the new-orders badge —
     * already leaves CANCELLED out, so one table bill stays one order; its
     * items and total move to the bill so nothing is counted twice even where
     * cancelled orders are listed. The dashboard shows it as "joined the
     * table's bill" (OrderResource::merged_into_order_id).
     *
     * Called inside the transaction with the table, visit and order locked.
     */
    private function joinTableBill(Order $pending, TableVisit $visit): ?Order
    {
        $bill = Order::where('table_visit_id', $visit->id)
            ->where('status', OrderStatus::NEW->value)
            ->orderBy('id')->lockForUpdate()->first();
        if ($bill === null) {
            return null;
        }

        $next = (int) OrderRound::where('order_id', $bill->id)->max('sequence');
        foreach (OrderRound::where('order_id', $pending->id)->orderBy('sequence')->get() as $round) {
            $round->forceFill(['order_id' => $bill->id, 'sequence' => ++$next])->save();
        }
        OrderItem::where('order_id', $pending->id)->update(['order_id' => $bill->id]);

        $bill->forceFill([
            'items' => array_merge($bill->items ?? [], $pending->items ?? []),
            'total' => min((float) $bill->total + (float) $pending->total, 99999999.99),
            'customer_id' => $bill->customer_id ?? $pending->customer_id,
            'customer_address_id' => $bill->customer_address_id ?? $pending->customer_address_id,
            'customer_name' => $bill->customer_name ?: $pending->customer_name,
            'customer_phone' => $bill->customer_phone ?: $pending->customer_phone,
        ])->save();

        $pending->forceFill([
            'status' => OrderStatus::CANCELLED->value,
            'items' => [],
            'total' => 0,
            'pos_meta' => array_merge($pending->pos_meta ?? [], ['merged_into_order_id' => $bill->id]),
        ])->save();

        TableVisit::whereKey($visit->id)->increment('check_version');

        return $bill;
    }

    /**
     * XORD-048: one order as its receipt read — invoice number, till, cashier,
     * table, the money breakdown and each payment. Loaded here and not on the
     * list, so the list never pays for payments it does not show. Another
     * restaurant's order is a 404 through the tenant scope on the binding.
     */
    public function show(Order $order): JsonResponse
    {
        $order = $this->withListRelations(Order::whereKey($order->id))
            ->with([
                'posTerminal:id,name',
                'diningArea:id,name_ar,name_en',
                'payments' => fn ($q) => $q->orderBy('id'),
                'payments.tenderType:id,name,kind',
            ])
            ->firstOrFail();

        return response()->json(['data' => OrderResource::make($order)]);
    }

    public function updateStatus(Request $request, Order $order): JsonResponse
    {
        $request->validate([
            'status' => ['required', Rule::in(OrderStatus::values())],
            // XORD-159: the status the employee's screen was showing.
            'expected_status' => ['sometimes', Rule::in(OrderStatus::values())],
            // Optional, and only meaningful on a cancellation; ignored otherwise.
            'reason' => ['sometimes', 'nullable', 'string', 'max:255'],
        ]);

        $status = $request->input('status');

        // One commit: the status flip, the pickup stamp and the alert courtesy
        // land together or not at all (a paged order must never read COMPLETED
        // on the queue and PREPARING on the board).
        $refused = DB::transaction(function () use ($request, $order, $status) {
            // Lock the row and judge it as it is now, not as it was when the
            // request came in: of two employees pressing together, the second
            // one sees the first one's decision (XORD-159).
            $order = Order::whereKey($order->id)->lockForUpdate()->firstOrFail();
            $to = OrderStatus::from($status);

            // The visit owns the lifecycle of its single running dine-in bill. If
            // this order were completed independently, the next round would create
            // a second order for the same party. Staff finish the visit instead.
            if ($order->table_visit_id !== null && $order->tableVisit?->status->value === 'OPEN') {
                return response()->json([
                    'message' => __('xorder.messages.close_table_visit_instead'),
                ], 422);
            }

            // A pending WhatsApp order is decided with Accept / Reject only, so the
            // alert, the audit entry and the idempotency all go through one path.
            // One accepted onto a table's bill (XORD-119) lives on as that bill.
            if ($order->status === OrderStatus::PENDING || $order->isMergedIntoBill()) {
                return response()->json([
                    'message' => __('xorder.messages.order_transition_invalid'),
                ], 422);
            }

            // Reject illegal jumps (e.g. reopening a completed/cancelled order back
            // to NEW), which would corrupt the new-orders badge and reporting.
            if (! $order->status->canTransitionTo($to)) {
                return response()->json([
                    'message' => __('xorder.messages.order_transition_invalid'),
                ], 422);
            }

            // XORD-159: a decision made on an old screen must not undo a
            // colleague's. Correcting a finished order (COMPLETED ↔ CANCELLED)
            // therefore has to say it saw the order finished; a request that
            // names no status comes from a page opened before this existed.
            $seen = $request->input('expected_status', OrderStatus::NEW->value);
            if ($order->status->value !== $seen && $order->status !== $to) {
                return $this->changedElsewhere($order, 409);
            }
            // Somebody already decided the same: nothing to do, and the first
            // one's name, time and reason stay.
            if ($order->status->value !== $seen) {
                return null;
            }

            // Who, when and why travel with the CANCELLED state: stamped when an
            // order becomes cancelled, cleared when a cancellation is corrected,
            // so they always describe the order as it stands now. Set outside
            // $fillable on purpose — the server decides them, not the payload.
            $order->status = $to;
            if ($status === OrderStatus::CANCELLED->value) {
                $reason = trim((string) $request->input('reason', ''));
                if ($order->isDirty('status')) {
                    $order->cancelled_at = Carbon::now();
                    $order->cancelled_by = $request->user()->id;
                }
                if ($request->has('reason') || $order->isDirty('status')) {
                    $order->cancellation_reason = $reason !== '' ? $reason : null;
                }
            } else {
                $order->cancelled_at = null;
                $order->cancelled_by = null;
                $order->cancellation_reason = null;
                // A till's rejection is a cancellation too: corrected away, the
                // diner and the tills must stop reading the order as rejected
                // (XORD-210). The audit trail keeps that it once was.
                $order->rejected_at = null;
                $order->reject_reason = null;
                $order->reject_client_request_id = null;
            }
            // The completion twin: stamped on becoming COMPLETED, cleared when a
            // completion is corrected away, so "time to complete" never measures
            // a state the order has left.
            if ($status === OrderStatus::COMPLETED->value) {
                if ($order->isDirty('status')) {
                    $order->completed_at = Carbon::now();
                    $order->completed_by = $request->user()->id;
                }
            } else {
                $order->completed_at = null;
                $order->completed_by = null;
            }
            $order->save();

            // Guest paging (BR-8): finishing a paged order from the queue means
            // the diner collected it. Forward-only inside the service (its own
            // transaction becomes a savepoint here); a no-op if the board
            // already said so.
            if ($status === OrderStatus::COMPLETED->value && $order->isPaged()) {
                app(GuestPagingService::class)->transition(
                    $order,
                    PickupStatus::PICKED_UP,
                    GuestPagingService::SOURCE_DASHBOARD,
                    $request->user(),
                );
            }

            // Once an order is acted on (moved out of NEW), its "new order" alert is
            // no longer new — clear the unread dot so the bell stays trustworthy.
            // The order_id linkage is stored (as a string) on the notification's
            // data payload by PublicOrderController when the order is placed.
            if ($status !== OrderStatus::NEW->value) {
                Notification::query()
                    ->where('type', 'order.created')
                    ->where('data->order_id', (string) $order->id)
                    ->whereNull('read_at')
                    ->update(['read_at' => Carbon::now()]);
            }

            return null;
        });

        if ($refused !== null) {
            return $refused;
        }

        return response()->json([
            'data' => OrderResource::make($this->withListRelations(Order::whereKey($order->id))->firstOrFail()),
            'message' => __('xorder.messages.order_updated'),
        ]);
    }
}
