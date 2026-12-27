<?php

namespace App\Services;

use App\Models\MenuSession;
use App\Support\GeoFence;

/**
 * dine-in-order-review-flag: decides whether a diner's QR round should be
 * flagged "needs a check" and why. A flag never refuses, prices or holds a
 * round (BR-1); it only tells the till and the waiter to look.
 *
 * Codes, strongest first:
 *  - off_site      the branch is fenced (fence not enforced) and the session's
 *                  location was missing, refused or outside the fence
 *  - off_network   the branch knows its Wi-Fi addresses and this request came
 *                  from another one (an unanswerable "none learned" never flags)
 *  - new_customer  the phone was not in this restaurant's directory before
 *  - no_phone      no phone, or the directory upsert failed (D6)
 */
class RoundReviewSignals
{
    public const OFF_SITE = 'off_site';

    public const OFF_NETWORK = 'off_network';

    public const NEW_CUSTOMER = 'new_customer';

    public const NO_PHONE = 'no_phone';

    public function __construct(private readonly BranchEgressIpService $egressIps) {}

    /**
     * @param  ?bool  $phoneKnown  from CustomerDirectory::upsert (true/false/null)
     * @return ?list<string> null when nothing calls for a check
     */
    public function reasons(MenuSession $session, ?bool $phoneKnown, ?string $clientIp): ?array
    {
        $branch = $session->branch;
        $reasons = [];

        if (GeoFence::isSignalFence($branch)
            && ! GeoFence::containsFix(
                $session->latitude !== null ? (float) $session->latitude : null,
                $session->longitude !== null ? (float) $session->longitude : null,
                $session->accuracy_m !== null ? (int) $session->accuracy_m : null,
                $branch->geofence,
            )) {
            $reasons[] = self::OFF_SITE;
        }

        if ($branch !== null && $this->egressIps->matches($branch, $clientIp) === false) {
            $reasons[] = self::OFF_NETWORK;
        }

        if ($phoneKnown === false) {
            $reasons[] = self::NEW_CUSTOMER;
        } elseif ($phoneKnown === null) {
            $reasons[] = self::NO_PHONE;
        }

        return $reasons === [] ? null : $reasons;
    }
}
