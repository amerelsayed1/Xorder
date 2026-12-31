<?php

namespace App\Services;

use App\Enums\OrderStatus;
use App\Models\Order;
use App\Models\PosTerminal;
use App\Models\Restaurant;
use Illuminate\Support\Collection;

/**
 * Guest paging per till (docs/features/guest-paging-per-terminal). Each till has
 * its own counter QR carrying a random token. Scanning it lists that till's
 * paid orders of the last few minutes, newest first; the guest taps theirs and
 * follows it exactly as with the shared QR (PagerLookupService::page).
 *
 * Nothing here trusts an id alone: the till comes from the restaurant AND the
 * token, and an order is only ever linked if it is in that till's list now.
 */
class TerminalPagerService
{
    public function __construct(
        private readonly GuestPagingService $paging,
        private readonly PagerLookupService $lookup,
    ) {}

    /** The restaurant's active till behind a counter-QR token, or null (BR-11, BR-13). */
    public function terminal(Restaurant $restaurant, string $token): ?PosTerminal
    {
        if (strlen($token) !== 40 || ! ctype_alnum($token)) {
            return null;
        }

        return PosTerminal::withoutGlobalScopes()
            ->where('restaurant_id', $restaurant->id)
            ->where('pager_token', $token)
            ->where('state', PosTerminal::STATE_ACTIVE)
            ->first();
    }

    /**
     * BR-2 / D6: paid, paged orders of this till the cloud received in the window,
     * newest first. `received_at`, not the till's own sale time, so a till with a
     * wrong clock still pages.
     *
     * @return Collection<int, Order>
     */
    public function recent(Restaurant $restaurant, PosTerminal $terminal): Collection
    {
        $minutes = max(1, (int) config('platform.guest_paging.terminal_window_minutes', 10));
        $size = max(1, (int) config('platform.guest_paging.terminal_list_size', 3));

        return Order::withoutGlobalScopes()
            ->where('restaurant_id', $restaurant->id)
            ->where('pos_terminal_id', $terminal->id)
            ->where('channel', 'pos')
            ->where('status', OrderStatus::COMPLETED->value)
            ->where('received_at', '>=', now()->subMinutes($minutes))
            ->orderByDesc('received_at')
            ->orderByDesc('id')
            // Over-fetch a little: ineligible order types are dropped below.
            ->limit($size * 4)
            ->get()
            ->filter(fn (Order $o) => $this->paging->isEligible($restaurant, $o->order_type))
            ->take($size)
            ->values();
    }

    /** BR-4: link the phone to one order of the list, or null if it is not in it (any more). */
    public function confirm(Restaurant $restaurant, PosTerminal $terminal, int $orderId): ?Order
    {
        $order = $this->recent($restaurant, $terminal)->firstWhere('id', $orderId);

        return $order === null ? null : $this->lookup->page($order);
    }

    /** The number the guest reads: the stored display ref, else the invoice tail (BR-10). */
    public static function refOf(Order $order): string
    {
        if ($order->pickup_display_ref !== null) {
            return (string) $order->pickup_display_ref;
        }
        $invoice = (string) $order->invoice_number;

        return (string) (PagerLookupService::tailOf($invoice) ?? $invoice);
    }
}
