<?php

namespace App\Http\Controllers\Public;

use App\Enums\OrderStatus;
use App\Http\Controllers\Controller;
use App\Http\Requests\Public\StoreOrderRequest;
use App\Models\Customer;
use App\Models\CustomerAddress;
use App\Models\MenuSession;
use App\Models\Order;
use App\Rules\MobileNumber;
use App\Services\NotificationService;
use App\Services\PublicMenuService;
use App\Support\TenantContext;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Log;

class PublicOrderController extends Controller
{
    public function __construct(private readonly PublicMenuService $menu) {}

    /**
     * Record a guest order before the WhatsApp handoff so the restaurant has
     * durable order history — the wa.me link alone leaves no trace if the
     * customer never sends the message.
     */
    public function store(StoreOrderRequest $request, string $slug): JsonResponse
    {
        $restaurant = $this->menu->findBySlug($slug);

        if ($restaurant === null || ! $this->menu->isVisible($restaurant)) {
            return response()->json(['message' => __('xorder.messages.restaurant_not_found')], 404);
        }

        // The plan decides whether this menu takes orders at all: with no
        // entitled ordering channel the public menu is display-only. Read the
        // plan-capped mode, never the raw column, so a plan change is honoured
        // immediately without waiting for a reconciliation.
        $mode = $restaurant->effectiveOrderingMode();

        if ($mode === null) {
            return response()->json(['message' => __('xorder.messages.ordering_disabled')], 422);
        }

        // WhatsApp-only restaurants take orders through WhatsApp, not the system,
        // so there is no order record to create here.
        if (! $mode->usesSystem()) {
            return response()->json(['message' => __('xorder.messages.ordering_disabled')], 422);
        }

        // Pin the tenant so the customer directory upsert below is scoped and
        // stamped to this restaurant (public request has no auth context). The
        // override is released in a finally so a thrown exception can never leak
        // the pin into a later request on a reused worker (Octane/queue).
        TenantContext::overrideId($restaurant->id);

        try {
            [$customer, $address, $customerKnown] = $this->resolveCustomer($request->validated());

            $order = new Order($request->validated() + [
                'status' => OrderStatus::NEW->value,
                'currency' => $restaurant->currency->value,
                'source' => $mode->usesWhatsapp() ? 'whatsapp' : 'system',
            ]);
            $order->restaurant_id = $restaurant->id;
            $order->customer_id = $customer?->id;
            $order->customer_address_id = $address?->id;

            // A table QR session binds the order to its physical table/area/branch
            // and pins it to Dine-in (FR-ORDER-001/009). A stale token simply
            // records an untagged order rather than losing it — but an EXPIRED
            // token is a presence-check signal (see below).
            $sessionStale = $this->bindTableSession($order, $restaurant->id, $request->input('session_token'));

            // Flag dine-in orders that may have been placed off-premises so staff
            // verify before acting — never block, just surface (review_reason).
            $order->review_reason = $this->determineReviewReason($order, $sessionStale, $customerKnown);

            $order->save();
        } finally {
            TenantContext::clearOverride();
        }

        // Notify the restaurant's admin devices — after the response is flushed
        // so the FCM round-trip never delays order recording. Best-effort.
        $lang = $restaurant->default_language->value;
        $title = __('xorder.messages.push_new_order_title', [], $lang);
        $body = __('xorder.messages.push_new_order_body', [
            'code' => $order->code(),
            'total' => $order->total,
            'currency' => $order->currency,
        ], $lang);
        app()->terminating(function () use ($restaurant, $order, $title, $body) {
            app(NotificationService::class)->toRestaurant(
                $restaurant->id,
                'order.created',
                $title,
                $body,
                ['order_id' => (string) $order->id],
                '/admin/orders',
            );
        });

        return response()->json([
            'data' => ['id' => $order->id, 'code' => $order->code()],
            'message' => __('xorder.messages.order_received'),
        ], 201);
    }

    /**
     * Stamp the order with its table context from a menu session, if the token
     * resolves to one belonging to this restaurant.
     *
     * @return bool true when the bound session had already expired — a signal
     *              the order may have been placed from a shared/old QR link.
     */
    private function bindTableSession(Order $order, int $restaurantId, ?string $token): bool
    {
        if (empty($token)) {
            return false;
        }

        $session = MenuSession::withoutGlobalScopes()
            ->where('restaurant_id', $restaurantId)
            ->where('session_token', $token)
            ->first();

        if ($session === null) {
            return false;
        }

        $order->menu_session_id = $session->id;
        $order->table_id = $session->table_id;
        $order->dining_area_id = $session->dining_area_id;
        $order->branch_id = $session->branch_id;
        $order->order_type = 'dine_in';

        $session->forceFill(['last_activity_at' => now()])->save();

        return $session->isExpired();
    }

    /**
     * Decide whether a dine-in order needs a staff presence-check, and why.
     *
     * Only dine-in (table) orders carry a "must be here" expectation — pickup
     * and delivery are legitimately placed off-premises, so we never flag them.
     * Returns a machine code for the strongest signal, or null when trusted.
     */
    private function determineReviewReason(Order $order, bool $sessionStale, ?bool $customerKnown): ?string
    {
        if ($order->order_type !== 'dine_in') {
            return null;
        }

        // Rode in on an EXPIRED table token — the strongest "old/shared link"
        // signal, so it outranks the softer customer-familiarity checks.
        if ($sessionStale) {
            return 'stale_session';
        }

        // The phone given has never ordered at this restaurant before...
        if ($customerKnown === false) {
            return 'new_customer';
        }

        // ...or no phone was given at all, so we cannot recognise the diner.
        if ($customerKnown === null) {
            return 'no_phone';
        }

        return null;
    }

    /**
     * Upsert the directory customer (by phone) and, for deliveries, remember
     * the address. Best-effort: a hiccup here must never block the order.
     *
     * The third element reports whether the diner is recognised: true = the
     * phone already existed in this restaurant's directory (returning), false =
     * a first-time phone, null = no phone supplied (can't tell). It feeds the
     * dine-in presence-check flag.
     *
     * @return array{0: ?Customer, 1: ?CustomerAddress, 2: ?bool}
     */
    private function resolveCustomer(array $data): array
    {
        // Normalize Arabic/Persian digits so the customer directory keys on a
        // single canonical form (the unique index is on restaurant_id + phone).
        $phone = MobileNumber::normalizeDigits((string) ($data['customer_phone'] ?? ''));
        if ($phone === '') {
            return [null, null, null];
        }

        try {
            $customer = Customer::firstOrNew(['phone' => $phone]);
            // Captured before the upsert save() below flips ->exists to true.
            $known = $customer->exists;
            if (! empty($data['customer_name'])) {
                $customer->name = $data['customer_name'];
            }
            if (! empty($data['customer_email'])) {
                $customer->email = $data['customer_email'];
            }
            $customer->save();

            $address = null;
            $text = trim((string) ($data['customer_address'] ?? ''));
            if ($text !== '') {
                $address = $customer->addresses()->where('address', $text)->first();
                if ($address === null) {
                    $address = $customer->addresses()->create([
                        'label' => $data['address_label'] ?? null,
                        'address' => $text,
                        'is_default' => $customer->addresses()->count() === 0,
                    ]);
                }
            }

            return [$customer, $address, $known];
        } catch (\Throwable $e) {
            Log::warning('Customer upsert failed on order', ['error' => $e->getMessage()]);

            return [null, null, null];
        }
    }
}
