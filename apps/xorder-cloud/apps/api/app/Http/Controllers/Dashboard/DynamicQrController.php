<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Http\Requests\Dashboard\StoreDynamicQrRequest;
use App\Http\Requests\Dashboard\UpdateDynamicQrRequest;
use App\Models\DynamicQr;
use App\Services\DynamicQrService;
use App\Services\QrCodeService;
use App\Support\QrDesign;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

/**
 * The restaurant's dynamic QR codes (docs/features/dynamic-qr, part C).
 *
 * Route model binding goes through the tenant scope, so another restaurant's
 * code is a 404 (AC-9). The restaurant comes from the signed-in user, never
 * from input. Creating, retargeting, disabling and deleting are audited by
 * the model's Auditable trait (BR-9).
 */
class DynamicQrController extends Controller
{
    public function __construct(
        private readonly DynamicQrService $service,
        private readonly QrCodeService $qr,
    ) {}

    public function index(): JsonResponse
    {
        $codes = DynamicQr::query()->with(['diningTable', 'scanDays'])->latest('id')->get();

        return response()->json(['data' => $codes->map(fn (DynamicQr $q) => $this->row($q, false))->values()]);
    }

    public function show(DynamicQr $dynamicQr): JsonResponse
    {
        return response()->json(['data' => $this->row($dynamicQr->load('diningTable'), true)]);
    }

    public function store(StoreDynamicQrRequest $request): JsonResponse
    {
        $qr = new DynamicQr($request->changes());
        $qr->code = DynamicQr::generateCode();
        $qr->restaurant_id = $request->user()->restaurant_id;
        $qr->created_by = $request->user()->id;
        $qr->save();

        return response()->json([
            'data' => $this->row($qr->load('diningTable'), true),
            'message' => __('xorder.messages.dynamic_qr_created'),
        ], 201);
    }

    /** Last write wins; the next scan follows the new destination (AC-4). */
    public function update(UpdateDynamicQrRequest $request, DynamicQr $dynamicQr): JsonResponse
    {
        $dynamicQr->fill($request->changes())->save();

        return response()->json([
            'data' => $this->row($dynamicQr->load('diningTable'), true),
            'message' => __('xorder.messages.dynamic_qr_updated'),
        ]);
    }

    /** Soft delete: printed copies then show "not available", forever (spec §9). */
    public function destroy(DynamicQr $dynamicQr): JsonResponse
    {
        $dynamicQr->delete();

        return response()->json(['message' => __('xorder.messages.dynamic_qr_deleted')]);
    }

    public function download(Request $request, DynamicQr $dynamicQr): Response
    {
        $png = $this->qr->pngForUrl($dynamicQr->shortUrl(), 600, QrDesign::of($request->user()->restaurant));

        return response($png, 200, [
            'Content-Type' => 'image/png',
            'Content-Disposition' => 'attachment; filename="qr-'.$dynamicQr->code.'.png"',
        ]);
    }

    private function row(DynamicQr $qr, bool $withSeries): array
    {
        $restaurant = request()->user()->restaurant;
        $stats = $this->service->stats($qr, $restaurant);
        if (! $withSeries) {
            unset($stats['series']);
        }

        return [
            'id' => $qr->id,
            'code' => $qr->code,
            'label' => $qr->label,
            'url' => $qr->shortUrl(),
            'target_type' => $qr->target_type,
            'dining_table_id' => $qr->dining_table_id,
            'table_label' => $qr->diningTable?->label,
            'destination' => $this->service->resolve($qr, $restaurant),
            'is_active' => $qr->is_active,
            'created_at' => $qr->created_at?->toIso8601String(),
            'svg' => $this->qr->svgForUrl($qr->shortUrl(), 320, QrDesign::of($restaurant)),
            'stats' => $stats,
        ];
    }
}
