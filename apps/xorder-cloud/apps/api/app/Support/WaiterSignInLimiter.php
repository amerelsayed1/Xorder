<?php

namespace App\Support;

use Illuminate\Support\Facades\Cache;

/**
 * XORD-072 — failure counting for the cloud waiter sign-in, the platform twin
 * of the till's waiter link (XORD-068, `xorder_waiter_link` server.dart).
 *
 * Each key (a device or address, and a username) has its own count. The
 * MAX_FAILURES-th failure shuts that key for a while; each lockout in a row
 * waits twice as long as the one before, from one minute up to 15 (owner
 * decision 2026-12-14: per-username counts with a short cap, because on a
 * public endpoint a per-username lockout is also a way to keep a waiter out).
 * An expired lockout opens the door but keeps the run, so the next one is
 * longer; only clear() — a correct sign-in AS THAT USERNAME, or from that
 * device — starts it again. The run is forgotten after a day without a
 * failure (STATE_TTL).
 *
 * Laravel's RateLimiter has a flat window, so the state lives in the cache
 * directly. Read-modify-write is not atomic: wrong guesses sent in parallel
 * can overwrite each other's count, so a burst of N simultaneous guesses may
 * count as fewer than N. Sequential guessing is counted exactly. Known limit
 * (not locked with Cache::lock because the production store is unverified).
 */
class WaiterSignInLimiter
{
    public const MAX_FAILURES = 5;

    public const FIRST_LOCKOUT = 60;

    public const LONGEST_LOCKOUT = 900;

    private const STATE_TTL = 86400;

    public static function deviceKey(int $restaurantId, string $deviceOrIp): string
    {
        return "waiter-signin:{$restaurantId}:{$deviceOrIp}";
    }

    /** Trimmed and lowercased, and hashed so no username sits in the cache. */
    public static function userKey(int $restaurantId, string $username): string
    {
        return "waiter-signin:{$restaurantId}:u:".hash('sha256', mb_strtolower(trim($username)));
    }

    /** Seconds until the longest of these keys opens again; 0 when all are open. */
    public static function lockedFor(string ...$keys): int
    {
        $now = now()->getTimestamp();
        $wait = 0;

        foreach ($keys as $key) {
            $until = (int) (Cache::get($key)['until'] ?? 0);
            $wait = max($wait, $until - $now);
        }

        return max(0, $wait);
    }

    public static function fail(string $key): void
    {
        $state = Cache::get($key) ?? ['count' => 0, 'lockouts' => 0, 'until' => 0];
        $state['count']++;

        if ($state['count'] >= self::MAX_FAILURES) {
            $state['count'] = 0;
            $state['lockouts']++;
            $wait = min(self::FIRST_LOCKOUT * (2 ** min($state['lockouts'] - 1, 10)), self::LONGEST_LOCKOUT);
            $state['until'] = now()->getTimestamp() + $wait;
        }

        Cache::put($key, $state, self::STATE_TTL);
    }

    public static function clear(string $key): void
    {
        Cache::forget($key);
    }
}
