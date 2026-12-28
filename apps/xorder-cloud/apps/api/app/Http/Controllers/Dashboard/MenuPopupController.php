<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\ReorderRequest;
use App\Http\Requests\Dashboard\SaveMenuPopupCardRequest;
use App\Http\Resources\MenuPopupCardResource;
use App\Models\MenuPopupCard;
use App\Models\Restaurant;
use App\Services\MenuPopupService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** The popup that opens with the diner menu: one switch and its cards. */
class MenuPopupController extends Controller
{
    public function __construct(private readonly MenuPopupService $popup) {}

    public function show(Request $request): JsonResponse
    {
        return response()->json(['data' => $this->payload($request->user()->restaurant)]);
    }

    public function update(Request $request): JsonResponse
    {
        $data = $request->validate(['enabled' => ['required', 'boolean']]);

        $restaurant = $request->user()->restaurant;
        $restaurant->menu_popup_enabled = (bool) $data['enabled'];
        $restaurant->save();

        return $this->saved($restaurant);
    }

    public function store(SaveMenuPopupCardRequest $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $this->popup->create($restaurant, $request->validated());

        return $this->saved($restaurant, 201);
    }

    public function updateCard(SaveMenuPopupCardRequest $request, MenuPopupCard $card): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $this->popup->update($restaurant, $card, $request->validated());

        return $this->saved($restaurant);
    }

    public function toggleStatus(Request $request, MenuPopupCard $card): JsonResponse
    {
        $data = $request->validate(['is_active' => ['required', 'boolean']]);

        $restaurant = $request->user()->restaurant;
        $this->popup->setActive($restaurant, $card, (bool) $data['is_active']);

        return $this->saved($restaurant);
    }

    public function reorder(ReorderRequest $request): JsonResponse
    {
        // The shared request has no upper bound, and the next card takes the
        // highest position plus one, which must still fit the column.
        $request->validate(['order.*.display_order' => ['integer', 'max:10000']]);
        $order = collect($request->validated('order'));
        $ids = $order->pluck('id');

        // Only ids that belong to this tenant survive the scoped query.
        if (MenuPopupCard::whereIn('id', $ids)->count() !== $ids->unique()->count()) {
            return response()->json(['message' => __('xorder.messages.menu_popup_cards_not_found')], 422);
        }

        DB::transaction(function () use ($order) {
            foreach ($order as $row) {
                MenuPopupCard::whereKey($row['id'])->update(['sort_order' => $row['display_order']]);
            }
        });

        return $this->saved($request->user()->restaurant);
    }

    public function destroy(Request $request, MenuPopupCard $card): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $this->popup->delete($restaurant, $card);

        return $this->saved($restaurant);
    }

    /** Every write answers with the whole popup, so the page never re-derives order or status. */
    private function saved(Restaurant $restaurant, int $status = 200): JsonResponse
    {
        return response()->json([
            'data' => $this->payload($restaurant),
            'message' => __('xorder.messages.menu_popup_saved'),
        ], $status);
    }

    /** @return array<string, mixed> */
    private function payload(Restaurant $restaurant): array
    {
        return [
            'enabled' => (bool) $restaurant->menu_popup_enabled,
            'timezone' => $restaurant->localTimezone(),
            'max_active' => MenuPopupCard::MAX_ACTIVE,
            'cards' => MenuPopupCardResource::collection($this->popup->cards($restaurant)),
        ];
    }
}
