<?php

namespace App\Http\Controllers\Dashboard;

use App\Enums\OrderStatus;
use App\Http\Controllers\Controller;
use App\Http\Resources\OrderResource;
use App\Models\Notification;
use App\Models\Order;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Validation\Rule;

class OrderController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $request->validate([
            'status' => ['sometimes', Rule::in(OrderStatus::values())],
            'table_id' => ['sometimes', 'integer'],
            'needs_review' => ['sometimes', 'boolean'],
        ]);

        $orders = Order::query()
            ->when($request->filled('status'), fn ($q) => $q->where('status', $request->input('status')))
            ->when($request->filled('table_id'), fn ($q) => $q->where('table_id', $request->integer('table_id')))
            ->when($request->boolean('needs_review'), fn ($q) => $q->needsReview())
            ->latest()
            ->paginate(20);

        return OrderResource::collection($orders)->response();
    }

    /** Lightweight badges for the dashboard nav: pending NEW + unverified orders. */
    public function newCount(): JsonResponse
    {
        return response()->json([
            'data' => [
                'new_orders' => Order::where('status', OrderStatus::NEW)->count(),
                'needs_review' => Order::needsReview()->count(),
            ],
        ]);
    }

    /**
     * Clear the presence-check flag once a staff member has verified the order
     * (e.g. confirmed the diner is really seated at the table).
     */
    public function markReviewed(Order $order): JsonResponse
    {
        $order->forceFill(['reviewed_at' => Carbon::now()])->save();

        return response()->json([
            'data' => OrderResource::make($order->fresh()),
            'message' => __('xorder.messages.order_updated'),
        ]);
    }

    public function updateStatus(Request $request, Order $order): JsonResponse
    {
        $request->validate([
            'status' => ['required', Rule::in(OrderStatus::values())],
        ]);

        $status = $request->input('status');
        $order->update(['status' => $status]);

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

        return response()->json([
            'data' => OrderResource::make($order->fresh()),
            'message' => __('xorder.messages.order_updated'),
        ]);
    }
}
