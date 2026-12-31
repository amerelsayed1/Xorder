<?php

namespace App\Http\Controllers\Public;

use App\Http\Controllers\Controller;
use App\Models\DynamicQr;
use App\Models\Restaurant;
use App\Services\DynamicQrService;
use App\Support\MenuViewGate;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Symfony\Component\HttpFoundation\Response as BaseResponse;

/**
 * GET /q/{code} — a scan of a dynamic QR code (docs/features/dynamic-qr,
 * BR-3 to BR-8). Public, no login.
 *
 * The one intended tenant-scope bypass: the code is looked up across every
 * restaurant (there is no tenant yet), and everything after that is checked
 * against the restaurant that owns it. Unknown, deleted, disabled and
 * unresolvable codes all get the same page and status, so a scan never
 * reveals whether a code exists or whose it is (BR-6, AC-6).
 */
class DynamicQrRedirectController extends Controller
{
    public function show(Request $request, string $code, DynamicQrService $service): BaseResponse
    {
        $qr = DynamicQr::withoutGlobalScopes()->where('code', strtoupper($code))->first();
        $restaurant = $qr ? Restaurant::query()->find($qr->restaurant_id) : null;
        $target = ($qr && $restaurant) ? $service->resolve($qr, $restaurant) : null;

        if ($target === null) {
            return $this->unavailable();
        }

        // Crawlers and link previewers follow the redirect but are not counted
        // (BR-7); nothing about the person scanning is stored (BR-8).
        if (MenuViewGate::shouldCount($request)) {
            $service->recordScan($qr, $restaurant);
        }

        // no-store: a retarget must take effect on the very next scan (BR-3).
        return redirect()->away($target, 302)->withHeaders([
            'Cache-Control' => 'no-store, max-age=0',
        ]);
    }

    private function unavailable(): Response
    {
        return response()->view('qr.unavailable', [], 404)->withHeaders([
            'Cache-Control' => 'no-store, max-age=0',
            'X-Robots-Tag' => 'noindex',
        ]);
    }
}
