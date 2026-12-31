<?php

namespace App\Http\Controllers\Dashboard;

use App\Http\Controllers\Controller;
use App\Models\PosTerminal;
use App\Services\PosMoneyRevisions;
use App\Support\TenantContext;
use Illuminate\Http\JsonResponse;

/**
 * tax-change-safety (BR-2b): every active till and which tax and fee settings
 * it sells with. A till takes new settings when its next shift opens, so the
 * Taxes & Fees page names, before a save, the tills with a shift open, and
 * after it, each till still `behind`: a shift open on an older revision
 * (`older_settings`), or no revision reported at all, a build from before
 * this feature that switches at its next sync (`not_reporting`). Read-only;
 * RestaurantScope limits it to this restaurant's tills. What a till reports
 * comes from its last heartbeat, so it can be a few minutes old.
 */
class PosMoneyStatusController extends Controller
{
    public function __invoke(PosMoneyRevisions $revisions): JsonResponse
    {
        $restaurantId = TenantContext::restaurantId();
        abort_if($restaurantId === null, 404);
        $current = $revisions->current($restaurantId);

        $tills = PosTerminal::with('branch:id,name_en,name_ar')
            ->where('state', PosTerminal::STATE_ACTIVE)
            ->whereNull('revoked_at')
            ->orderBy('name')->orderBy('id')
            ->get()
            ->map(function (PosTerminal $t) use ($current) {
                $reason = match (true) {
                    $t->money_revision === null => 'not_reporting',
                    $t->shift_open && (int) $t->money_revision < $current->revision => 'older_settings',
                    default => null,
                };

                return [
                    'id' => $t->id,
                    'name' => $t->name,
                    'branch' => $t->branch ? ['id' => $t->branch->id, 'name_en' => $t->branch->name_en, 'name_ar' => $t->branch->name_ar] : null,
                    'reason' => $reason,
                    'money_revision' => $t->money_revision === null ? null : (int) $t->money_revision,
                    'shift_open' => (bool) $t->shift_open,
                    'app_version' => $t->app_version,
                    'last_seen_at' => $t->last_seen_at?->toIso8601String(),
                ];
            })
            ->values();

        return response()->json(['data' => [
            'current_revision' => $current->revision,
            'tills' => $tills,
        ]]);
    }
}
