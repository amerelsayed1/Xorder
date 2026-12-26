<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\PreviewQrDesignRequest;
use App\Http\Requests\Dashboard\UpdateQrDesignRequest;
use App\Models\DiningTable;
use App\Models\Restaurant;
use App\Services\QrCodeService;
use App\Support\ContentLanguages;
use App\Support\QrDesign;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * QR code builder (docs/features/dynamic-qr): the restaurant's one QR design
 * (part A) and the data the print templates are drawn from (part B).
 *
 * Always the signed-in user's restaurant, never an id from the request. The
 * design changes only the picture of each code, never what it encodes
 * (BR-13). Writing it goes through Restaurant's Auditable trait, so every
 * change is recorded with the actor (BR-9).
 */
class QrDesignController extends Controller
{
    public function __construct(private readonly QrCodeService $qr) {}

    public function show(Request $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;

        return response()->json(['data' => $this->payload($restaurant)]);
    }

    public function update(UpdateQrDesignRequest $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $restaurant->qr_design = $request->design()->toArray();
        $restaurant->save();

        return response()->json([
            'data' => $this->payload($restaurant->refresh()),
            'message' => __('xorder.messages.qr_design_saved'),
        ]);
    }

    /** Back to today's plain black-and-white code (AC-24). */
    public function destroy(Request $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $restaurant->qr_design = null;
        $restaurant->save();

        return response()->json([
            'data' => $this->payload($restaurant->refresh()),
            'message' => __('xorder.messages.qr_design_reset'),
        ]);
    }

    /** The server's real rendering of an unsaved design, for the live preview. */
    public function preview(PreviewQrDesignRequest $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $design = $request->design();

        return response()->json(['data' => [
            'svg' => $this->qr->svgForUrl($restaurant->publicUrl(), 320, $design),
            'problem' => ($p = $design->scannabilityProblem()) ? __($p) : null,
            'logo_ok' => $this->qr->logoUsable($design),
        ]]);
    }

    /**
     * Everything a print template needs (part B, BR-16 to BR-19): names in the
     * menu languages, the design, and vector codes for the restaurant, the
     * counter and each active table, encoding their current URLs.
     */
    public function templates(Request $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $design = QrDesign::of($restaurant);
        $languages = ContentLanguages::of($restaurant)->enabled();
        $includeInactive = $request->boolean('include_inactive');

        $tables = [];
        if ($restaurant->hasFeature('table_management')) {
            $tables = DiningTable::query()
                ->with('diningArea')
                ->when(! $includeInactive, fn ($q) => $q->where('is_active', true))
                ->orderBy('dining_area_id')->orderBy('label')
                ->get()
                // publicUrl() reaches the restaurant: hand it the one we hold.
                ->each(fn (DiningTable $t) => $t->setRelation('restaurant', $restaurant))
                ->map(fn (DiningTable $t) => [
                    'id' => $t->id,
                    'label' => $t->label,
                    'area_ar' => $t->diningArea?->name_ar,
                    'area_en' => $t->diningArea?->name_en,
                    'is_active' => (bool) $t->is_active,
                    'url' => $url = $t->publicUrl(),
                    'svg' => $this->qr->svgForUrl($url, 320, $design),
                ])->all();
        }

        $counter = null;
        if ($restaurant->hasFeature('guest_paging')) {
            $url = $restaurant->pagerJoinUrl();
            $counter = ['url' => $url, 'svg' => $this->qr->svgForUrl($url, 320, $design)];
        }

        return response()->json(['data' => [
            'languages' => $languages,
            'restaurant' => [
                'name_ar' => $restaurant->name_ar ?: $restaurant->name,
                'name_en' => $restaurant->name_en ?: $restaurant->name,
                'logo_url' => $restaurant->logo_url,
                'brand_color' => $restaurant->brand_color,
            ],
            'design' => ($design ?? QrDesign::fromArray([]))->toArray(),
            'menu' => [
                'url' => $restaurant->publicUrl(),
                'svg' => $this->qr->svgForUrl($restaurant->publicUrl(), 320, $design),
            ],
            'counter' => $counter,
            'tables' => $tables,
        ]]);
    }

    private function payload(Restaurant $restaurant): array
    {
        $design = QrDesign::of($restaurant);
        $effective = $design ?? QrDesign::fromArray([], $restaurant);

        return [
            'design' => $design?->toArray(),
            'effective' => $effective->toArray(),
            'defaults' => QrDesign::defaults(),
            'is_default' => $design === null,
            'logo_ok' => $this->qr->logoUsable($effective),
            'restaurant_logo_url' => $restaurant->logo_url,
            // For the builder's live layout preview (additive, D8).
            'restaurant_name' => [
                'ar' => $restaurant->name_ar ?: $restaurant->name,
                'en' => $restaurant->name_en ?: $restaurant->name,
            ],
            'brand_color' => $restaurant->brand_color,
            'languages' => ContentLanguages::of($restaurant)->enabled(),
            'svg' => $this->qr->svgForUrl($restaurant->publicUrl(), 320, $design),
        ];
    }
}
