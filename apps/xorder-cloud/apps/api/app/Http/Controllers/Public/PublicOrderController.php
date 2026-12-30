<?php

namespace App\Http\Controllers\Public;

use App\Enums\OrderStatus;
use App\Enums\PickupStatus;
use App\Http\Controllers\Controller;
use App\Http\Requests\Public\QuoteOrderRequest;
use App\Http\Requests\Public\StoreOrderRequest;
use App\Models\MenuSession;
use App\Models\Order;
use App\Models\OrderItem;
use App\Models\OrderRound;
use App\Models\Restaurant;
use App\Models\TableVisit;
use App\Services\BranchEgressIpService;
use App\Services\CustomerDirectory;
use App\Services\DinerOrderPricing;
use App\Services\GuestPagingService;
use App\Services\NotificationService;
use App\Services\PublicMenuService;
use App\Services\RoundReviewSignals;
use App\Services\TableVisitService;
use App\Services\WaiterCheckService;
use App\Support\TenantContext;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;

class PublicOrderController extends Controller
{
    public function __construct(
        private readonly PublicMenuService $menu,
        private readonly CustomerDirectory $directory,
    ) {}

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

        // XORD-155: a basket already recorded is answered with its order, before
        // any rule that may have changed since (paused, sold out, session over):
        // the diner is asking about an order the restaurant already has.
        $data = $request->validated();
        $key = isset($data['client_key']) ? strtolower($data['client_key']) : null;
        $hash = $key === null ? null : $this->payloadHash($data);
        unset($data['client_key']);
        if ($key !== null && ($repeat = $this->answerRepeat($restaurant, $key, $hash)) !== null) {
            return $repeat;
        }

        // The plan decides whether this menu takes orders at all: with no
        // entitled ordering channel the public menu is display-only. Read the
        // plan-capped mode, never the raw column, so a plan change is honoured
        // immediately without waiting for a reconciliation.
        $mode = $restaurant->effectiveOrderingMode();

        if ($mode === null) {
            return response()->json(['message' => __('xorder.messages.ordering_disabled')], 422);
        }

        // The owner's own switch, independent of the plan: they are entitled to
        // take orders but have paused them (kitchen swamped, closing early).
        // Enforced here and not only in the UI — the menu is a SPA and a stale
        // tab would otherwise keep posting into a closed kitchen.
        //
        // Deliberately the same reply as an unentitled menu: a diner does not
        // need to be told which of the two reasons applies, only that ordering
        // is not available. The distinction stays internal.
        if (! $restaurant->accepts_orders) {
            return response()->json(['message' => __('xorder.messages.ordering_disabled')], 422);
        }

        // A WhatsApp restaurant's order is recorded too (live-board-to-pos D6),
        // but as PENDING: it is not a real order until an employee accepts it,
        // so it stays out of the kitchen, the badge, sales and reports.
        $pending = $mode->usesWhatsapp();

        // The restaurant answers a WhatsApp order by messaging the diner
        // (live-board-to-pos D15), so it cannot be taken without a number.
        if ($pending && blank($data['customer_phone'] ?? null)) {
            return response()->json(['message' => __('xorder.messages.whatsapp_order_needs_phone')], 422);
        }

        // Priced here, from the menu, before anything is written (XORD-047).
        // The phone's line_total and total are discarded: they were how a
        // modified request set its own price. An item that cannot be sold
        // throws a 422 now, while there is still nothing to roll back.
        //
        // Before the tenant is pinned below, not inside it: the menu loader
        // pins and then CLEARS the tenant itself, which would leave the
        // directory upsert and the order write unscoped.
        $priced = app(DinerOrderPricing::class)->price(
            $restaurant,
            $data['items'],
            $data['lang'] ?? $restaurant->default_language->value,
        );
        $data['items'] = $priced['items'];
        // Clamped to the total column's capacity (decimal(10,2)) exactly as
        // before: 100 lines of a very expensive item must not be a 500.
        $data['total'] = min((float) $priced['total'], 99999999.99);
        unset($data['lang']);

        // Pin the tenant so the customer directory upsert below is scoped and
        // stamped to this restaurant (public request has no auth context). The
        // override is released in a finally so a thrown exception can never leak
        // the pin into a later request on a reused worker (Octane/queue).
        TenantContext::overrideId($restaurant->id);

        try {

            [$customer, $address, $phoneKnown] = $this->directory->upsert($data);

            // session_token is a lookup key, not a column on the order — it is
            // consumed by bindTableSession below. The email, address and its
            // label belong to the customer directory (upserted just above), not
            // to the order row. Dropping them explicitly rather than leaving mass
            // assignment to discard them: outside production the model is strict
            // and an unknown key is a 500, which turned every menu order that
            // carried the (always present, often null) email field into a
            // silent failure behind the diner's success dialog.
            unset($data['session_token'], $data['customer_email'], $data['customer_address'], $data['address_label']);

            $order = DB::transaction(function () use ($data, $restaurant, $mode, $pending, $customer, $address, $phoneKnown, $request, $key, $hash) {
                // XORD-119 (owner decision b, 2026-12-14): a pending WhatsApp
                // order from a table QR is linked to the table and its visit
                // while it waits, so the till knows it exists and cannot settle
                // the table without it. It never joins the running bill here:
                // staff accepting it does that (Dashboard\OrderController).
                $session = $this->resolveTableSession(
                    $restaurant->id,
                    $request->input('session_token'),
                    $request->ip(),
                );

                $order = null;
                if ($session?->table_visit_id) {
                    // Lock the visit so simultaneous devices at the same table
                    // cannot both create an OPEN order or choose the same round.
                    $session->tableVisit()->lockForUpdate()->firstOrFail();
                    // The till may have moved the party, or seated another one
                    // onto this visit's table, while this waited (XORD-160):
                    // the session says where the phone belongs now.
                    $visitId = $session->table_visit_id;
                    $session->refresh();
                    if ($session->table_visit_id !== $visitId) {
                        $session->tableVisit()->lockForUpdate()->firstOrFail();
                    }
                    if (! $pending) {
                        $order = Order::withoutGlobalScopes()
                            ->where('table_visit_id', $session->table_visit_id)
                            ->where('status', OrderStatus::NEW->value)
                            ->lockForUpdate()
                            ->first();
                    }
                }

                if ($order === null) {
                    $order = new Order($data + [
                        'status' => ($pending ? OrderStatus::PENDING : OrderStatus::NEW)->value,
                        'currency' => $restaurant->currency->value,
                        'source' => $mode->usesWhatsapp() ? 'whatsapp' : 'system',
                    ]);
                    $order->restaurant_id = $restaurant->id;
                    $order->customer_id = $customer?->id;
                    $order->customer_address_id = $address?->id;

                    if ($session !== null) {
                        $order->menu_session_id = $session->id;
                        $order->table_visit_id = $session->table_visit_id;
                        $order->table_id = $session->table_id;
                        $order->dining_area_id = $session->dining_area_id;
                        $order->branch_id = $session->branch_id;
                        $order->order_type = 'dine_in';
                    }

                    // Guest paging (BR-2/BR-3): a counter order the diner will
                    // collect gets its tracking token here, at creation, so the
                    // success screen can open the page at once. Never a round
                    // of a seated table — that is served, not collected.
                    $paging = app(GuestPagingService::class);
                    if (! $pending && $paging->isEligible($restaurant, $order->order_type, $session?->table_visit_id !== null)) {
                        $order->pickup_token = GuestPagingService::generateToken();
                        $order->pickup_status = PickupStatus::PREPARING->value;
                    }
                    $order->save();
                } else {
                    $existingItems = $order->items ?? [];
                    $order->forceFill([
                        'items' => array_merge($existingItems, $data['items']),
                        'total' => min((float) $order->total + (float) $data['total'], 99999999.99),
                        'customer_id' => $order->customer_id ?? $customer?->id,
                        'customer_address_id' => $order->customer_address_id ?? $address?->id,
                        'customer_name' => $order->customer_name ?: ($data['customer_name'] ?? null),
                        'customer_phone' => $order->customer_phone ?: ($data['customer_phone'] ?? null),
                    ])->save();
                }

                // dine-in-order-review-flag: a diner's QR round that may not come
                // from the table is flagged for staff to check — never refused,
                // repriced or held (BR-1). A WhatsApp order already waits for a
                // person to accept it, so it is not flagged (BR-2).
                $reasons = ($session !== null && ! $pending)
                    ? $this->reviewReasons($session, $phoneKnown, $request->ip())
                    : null;
                $this->recordRound($order, $session, $data, $reasons, $key, $hash);
                // XORD-073: the table's check just changed. Bump its version (the
                // visit is locked above) so a till or handheld holding the older
                // check is told CHECK_CHANGED before it takes money for it.
                // A pending order is not on the check yet: accepting it bumps.
                if ($session?->table_visit_id && ! $pending) {
                    TableVisit::withoutGlobalScopes()->whereKey($session->table_visit_id)->increment('check_version');
                }
                if ($session !== null) {
                    $session->forceFill(['last_activity_at' => now()])->save();
                }

                return $order;
            });
        } catch (UniqueConstraintViolationException $e) {
            // The same basket twice at the same moment: the other request won
            // and this one was rolled back whole. Anything else is a real error.
            $repeat = $key === null ? null : $this->answerRepeat($restaurant, $key, $hash);
            if ($repeat === null) {
                throw $e;
            }

            return $repeat;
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
            'data' => $this->receipt($restaurant, $order),
            'message' => __('xorder.messages.order_received'),
        ], 201);
    }

    /** What the menu is told about a recorded order. */
    private function receipt(Restaurant $restaurant, Order $order): array
    {
        $payload = ['id' => $order->id, 'code' => $order->code()];
        if ($order->isPaged()) {
            $payload['pickup_token'] = $order->pickup_token;
            $payload['tracking_url'] = $restaurant->trackingUrl($order->pickup_token);
        }

        return $payload;
    }

    /**
     * XORD-155: the answer for a basket this restaurant already has, or null
     * when the key is new. 200 with the first order for the same basket; 409,
     * with that order named, when the basket was changed after it was sent:
     * neither dropping the change silently nor ordering it all again is right.
     */
    private function answerRepeat(Restaurant $restaurant, string $key, string $hash): ?JsonResponse
    {
        $round = OrderRound::withoutGlobalScopes()
            ->where('restaurant_id', $restaurant->id)
            ->where('client_key', $key)
            ->first();
        $order = $round === null ? null : Order::withoutGlobalScopes()->find($round->order_id);
        if ($order === null) {
            return null;
        }

        $same = hash_equals((string) $round->client_payload_hash, $hash);

        return response()->json([
            'data' => $this->receipt($restaurant, $order),
            'message' => __($same ? 'xorder.messages.order_received' : 'xorder.messages.order_already_received', ['code' => $order->code()]),
        ], $same ? 200 : 409);
    }

    /** What was ordered and where it goes; not names, prices or language, which may differ on a retry. */
    private function payloadHash(array $data): string
    {
        $lines = array_map(fn (array $l) => [
            $l['kind'], (int) ($l['menu_item_id'] ?? 0), (int) ($l['combo_id'] ?? 0),
            array_map('intval', $l['option_ids'] ?? []), (int) $l['qty'], (string) ($l['note'] ?? ''),
        ], array_values($data['items']));

        return hash('sha256', json_encode([
            $lines, $data['order_type'] ?? null, $data['customer_phone'] ?? null,
            $data['customer_address'] ?? null, $data['note'] ?? null,
        ], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE));
    }

    /**
     * XORD-083: what this cart adds to the table's bill — subtotal, service,
     * tax and total — priced by the server the way the till's check prices
     * it (WaiterCheckService::quoteRound), so the diner sees what will be
     * billed. Only for a live table session: a counter, pickup or delivery
     * order carries no tax or service on the platform. Writes nothing.
     */
    public function quote(QuoteOrderRequest $request, string $slug): JsonResponse
    {
        $restaurant = $this->menu->findBySlug($slug);

        if ($restaurant === null || ! $this->menu->isVisible($restaurant)) {
            return response()->json(['message' => __('xorder.messages.restaurant_not_found')], 404);
        }

        $data = $request->validated();
        // Before the tenant is pinned: the menu loader pins and clears it.
        $priced = app(DinerOrderPricing::class)->price(
            $restaurant,
            $data['items'],
            $data['lang'] ?? $restaurant->default_language->value,
        );

        TenantContext::overrideId($restaurant->id);

        try {
            $session = MenuSession::withoutGlobalScopes()
                ->with(['table', 'tableVisit'])
                ->where('restaurant_id', $restaurant->id)
                ->where('session_token', $data['session_token'])
                ->first();

            if ($session === null || $session->table === null || ! $session->isUsable()) {
                return response()->json(['message' => __('xorder.messages.session_expired')], 422);
            }

            $visit = $session->tableVisit?->status->value === 'OPEN' ? $session->tableVisit : null;
            $quote = app(WaiterCheckService::class)->quoteRound($restaurant, $session->table, $visit, $priced['items']);
        } finally {
            TenantContext::clearOverride();
        }

        return response()->json(['data' => $quote + [
            'currency' => $restaurant->currency->value,
            'exponent' => $restaurant->currency->exponent(),
        ]]);
    }

    /**
     * Expose only a guest order's lifecycle status so the menu SPA can decide,
     * on the diner's return, whether the order is closed (COMPLETED) and it's
     * time to invite private feedback. Deliberately minimal: no customer or
     * order detail is returned — status alone is not sensitive, and the lookup
     * is scoped to this restaurant so a foreign id resolves to 404, not a leak.
     */
    public function status(string $slug, int $id): JsonResponse
    {
        $restaurant = $this->menu->findBySlug($slug);

        if ($restaurant === null || ! $this->menu->isVisible($restaurant)) {
            return response()->json(['message' => __('xorder.messages.restaurant_not_found')], 404);
        }

        // Public request carries no auth context, so the tenant global scope
        // can't apply — scope the lookup to this restaurant by hand.
        $order = Order::withoutGlobalScopes()
            ->where('restaurant_id', $restaurant->id)
            ->find($id);

        if ($order === null) {
            return response()->json(['message' => __('xorder.messages.order_not_found')], 404);
        }

        // XORD-119: a WhatsApp table order accepted onto the table's running
        // bill lives on as that bill; the diner follows the bill's status.
        if ($order->isMergedIntoBill()) {
            $order = Order::withoutGlobalScopes()
                ->where('restaurant_id', $restaurant->id)
                ->find($order->mergedIntoOrderId()) ?? $order;
        }

        $data = ['status' => $order->status->value];

        // POS-BE-033: a till turned it down. Only the fact is public: the reason is
        // free text typed by staff and this route is unauthenticated with guessable
        // ids, so it is not exposed here (additive key).
        if ($order->rejected_at !== null) {
            $data['rejected'] = true;
        }

        return response()->json(['data' => $data]);
    }

    /**
     * Stamp the order with its table context from a menu session, if the token
     * resolves to one belonging to this restaurant.
     */
    private function resolveTableSession(int $restaurantId, ?string $token, ?string $clientIp = null): ?MenuSession
    {
        if (empty($token)) {
            return null;
        }

        $session = MenuSession::withoutGlobalScopes()
            ->with(['branch', 'table', 'tableVisit'])
            ->where('restaurant_id', $restaurantId)
            ->where('session_token', $token)
            ->first();

        if ($session === null) {
            return null;
        }

        if ($session->tableVisit === null) {
            app(TableVisitService::class)->attachSession($session);
        }

        if (! $session->isUsable() || $session->tableVisit === null
            || $session->tableVisit->status->value !== 'OPEN') {
            abort(422, __('xorder.messages.session_expired'));
        }

        // Re-check the Wi-Fi requirement at order time for a branch that
        // enforces it. The scan-time check alone would be trivially sidestepped
        // by joining the Wi-Fi to open the session and then switching back to
        // mobile data to order, which is the same order the requirement means
        // to refuse. Unlike a stale token this is not silently downgraded to an
        // untagged order — the whole point is that it must not go through.
        if ($session->branch?->require_branch_wifi
            && app(BranchEgressIpService::class)->matches($session->branch, $clientIp) !== true) {
            abort(422, __('xorder.messages.table_requires_branch_wifi'));
        }

        return $session;
    }

    /**
     * dine-in-order-review-flag BR-1: the flag is advice and never refuses an
     * order. A failure in working it out is reported and the round goes
     * unflagged, rather than taking the diner's order down with it.
     */
    private function reviewReasons(MenuSession $session, ?bool $phoneKnown, ?string $ip): ?array
    {
        try {
            return app(RoundReviewSignals::class)->reasons($session, $phoneKnown, $ip);
        } catch (\Throwable $e) {
            report($e);

            return null;
        }
    }

    /**
     * Persist a kitchen-visible submission round while retaining orders.items for compatibility.
     *
     * @param  ?list<string>  $reviewReasons  dine-in-order-review-flag
     */
    private function recordRound(Order $order, ?MenuSession $session, array $data, ?array $reviewReasons = null, ?string $clientKey = null, ?string $payloadHash = null): void
    {
        $sequence = OrderRound::withoutGlobalScopes()->where('order_id', $order->id)->max('sequence') + 1;
        $round = new OrderRound([
            'order_id' => $order->id,
            'menu_session_id' => $session?->id,
            'sequence' => $sequence,
            'total' => $data['total'],
            'note' => $data['note'] ?? null,
            'submitted_at' => now(),
        ]);
        $round->review_reasons = $reviewReasons;
        $round->client_key = $clientKey;
        $round->client_payload_hash = $payloadHash;
        $round->restaurant_id = $order->restaurant_id;
        $round->save();

        // Minor units of the restaurant's own currency (1000 to the unit for KWD,
        // BHD, OMR and JOD), as the till's check reads them: a fixed 100 billed
        // those tables at one tenth (XORD-199).
        $exp = 10 ** $order->restaurant->currency->exponent();

        foreach ($data['items'] as $line) {
            $quantity = (int) $line['qty'];
            $item = new OrderItem([
                'order_id' => $order->id,
                'order_round_id' => $round->id,
                'name' => $line['name'],
                'quantity' => $quantity,
                'variant' => $line['variant'] ?? null,
                'options' => $line['options'] ?? [],
                'note' => $line['note'] ?? null,
                'unit_price' => $line['unit_price'],
                'line_total' => $line['line_total'],
            ]);
            $item->restaurant_id = $order->restaurant_id;
            // Server-priced (XORD-047): the menu item it was priced from, and
            // the figures in minor units, written beside the decimals the
            // dashboard reads — the columns POS orders already fill.
            $item->forceFill([
                'menu_item_id' => $line['menu_item_id'] ?? null,
                'unit_price_minor' => (int) round((float) $line['unit_price'] * $exp),
                'line_total_minor' => (int) round((float) $line['line_total'] * $exp),
                'price_source' => $line['price_source'] ?? 'server',
            ]);
            $item->save();
        }
    }
}
