<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Models\PosTerminal;
use App\Services\QrCodeService;
use App\Support\QrDesign;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

/**
 * Guest paging, shared QR (docs/features/guest-paging-shared-qr): the restaurant's
 * one standing "counter" QR. Printed once; every client scans it and types the
 * number on their slip. Always the signed-in user's own restaurant, never an id
 * from the request.
 */
class PagerQrController extends Controller
{
    public function __construct(private readonly QrCodeService $qr) {}

    public function show(Request $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $url = $restaurant->pagerJoinUrl();

        return response()->json([
            'data' => ['join_url' => $url, 'svg' => $this->qr->svgForUrl($url, 320, QrDesign::of($restaurant))],
        ]);
    }

    /**
     * Guest paging per till (docs/features/guest-paging-per-terminal, AC-9): every
     * active till of the signed-in user's restaurant with its own counter QR, in
     * the restaurant's QR design. Tenant-scoped through PosTerminal's scope.
     */
    public function terminals(Request $request): JsonResponse
    {
        $restaurant = $request->user()->restaurant;
        $design = QrDesign::of($restaurant);

        $rows = PosTerminal::query()
            ->with('branch:id,name_en,name_ar')
            ->where('state', PosTerminal::STATE_ACTIVE)
            ->whereNotNull('pager_token')
            ->orderBy('branch_id')->orderBy('name')->orderBy('id')
            ->get()
            ->map(function (PosTerminal $terminal) use ($restaurant, $design) {
                $url = $restaurant->pagerTerminalUrl($terminal);

                return [
                    'id' => $terminal->id,
                    'name' => $terminal->name,
                    'branch' => $terminal->branch ? [
                        'id' => $terminal->branch->id,
                        'name_en' => $terminal->branch->name_en,
                        'name_ar' => $terminal->branch->name_ar,
                    ] : null,
                    'join_url' => $url,
                    'svg' => $this->qr->svgForUrl($url, 320, $design),
                ];
            })->all();

        return response()->json(['data' => $rows]);
    }

    public function terminalDownload(Request $request, int $terminal): Response
    {
        $restaurant = $request->user()->restaurant;
        $till = PosTerminal::query()
            ->where('state', PosTerminal::STATE_ACTIVE)
            ->whereNotNull('pager_token')
            ->findOrFail($terminal);

        return response($this->qr->pngForUrl($restaurant->pagerTerminalUrl($till), 600, QrDesign::of($restaurant)), 200, [
            'Content-Type' => 'image/png',
            'Content-Disposition' => 'attachment; filename="qr-counter-'.$restaurant->slug.'-till-'.$till->id.'.png"',
        ]);
    }

    public function download(Request $request): Response
    {
        $restaurant = $request->user()->restaurant;

        return response($this->qr->pngForUrl($restaurant->pagerJoinUrl(), 600, QrDesign::of($restaurant)), 200, [
            'Content-Type' => 'image/png',
            'Content-Disposition' => 'attachment; filename="qr-counter-'.$restaurant->slug.'.png"',
        ]);
    }
}
