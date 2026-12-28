<?php

namespace App\Http\Controllers\Public;

use App\Http\Controllers\Controller;
use App\Http\Resources\Public\MenuPopupCardPublicResource;
use App\Services\MenuPopupService;
use App\Services\PublicMenuService;
use Illuminate\Http\JsonResponse;

/**
 * The cards of the popup a diner sees when the menu opens. Asked for after the
 * menu itself has loaded, so it never slows it, and never counted as a view.
 */
class PublicMenuPopupController extends Controller
{
    public function show(string $slug, PublicMenuService $menu, MenuPopupService $popup): JsonResponse
    {
        $restaurant = $menu->findBySlug($slug);

        if ($restaurant === null) {
            return response()->json(['message' => __('xorder.messages.restaurant_not_found')], 404);
        }

        $cards = $menu->isVisible($restaurant) ? $popup->liveCards($restaurant) : collect();

        return response()->json(['data' => MenuPopupCardPublicResource::collection($cards)]);
    }
}
