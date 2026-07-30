<?php

namespace App\Support;

class Geo
{
    /**
     * Great-circle distance between two lat/lng points, in metres (Haversine).
     * Accurate to well within the tolerance of a table-presence geofence.
     */
    public static function haversineMeters(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $earth = 6_371_000.0; // metres

        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);

        $a = sin($dLat / 2) ** 2
            + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;

        return $earth * 2 * asin(min(1.0, sqrt($a)));
    }
}
