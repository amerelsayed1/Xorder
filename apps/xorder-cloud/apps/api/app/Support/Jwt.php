<?php

namespace App\Support;

use App\Models\User;
use Firebase\JWT\BeforeValidException;
use Firebase\JWT\ExpiredException;
use Firebase\JWT\JWT as FirebaseJwt;
use Firebase\JWT\Key;
use Firebase\JWT\SignatureInvalidException;

/**
 * Mint and verify stateless API access tokens (JWT / HS256).
 *
 * Tokens are self-contained: they carry the user id and the tenant the token
 * was minted for, so an authenticated request needs a single lookup (to confirm
 * the account is still active) rather than a session store.
 */
class Jwt
{
    /** Issue a signed access token for the given user. */
    public static function issue(User $user): string
    {
        $now = time();

        $payload = [
            // XORD-086: which stack minted it and which stack it is for. `iss`
            // keeps the exact value earlier tokens carried (APP_URL).
            'iss' => self::issuer(),
            'aud' => self::audience(),
            'sub' => $user->getKey(),
            'iat' => $now,
            'nbf' => $now,
            'exp' => $now + (int) config('jwt.ttl') * 60,
            // Bind the token to the restaurant it was issued for so a stale
            // token can't outlive a tenant reassignment.
            'rid' => $user->restaurant_id,
        ];

        return FirebaseJwt::encode($payload, self::secret(), (string) config('jwt.algo'));
    }

    /**
     * Verify a token and return its claims, or null if it is missing,
     * malformed, expired, the signature does not match, or it was minted by
     * or for another stack (XORD-086).
     *
     * @return array<string, mixed>|null
     */
    public static function parse(string $token): ?array
    {
        try {
            $claims = (array) FirebaseJwt::decode($token, new Key(self::secret(), (string) config('jwt.algo')));
        } catch (ExpiredException|SignatureInvalidException|BeforeValidException|\UnexpectedValueException|\DomainException) {
            return null;
        }

        return self::boundHere($claims) ? $claims : null;
    }

    /**
     * XORD-086: `iss` must name this stack and `aud` must include it. A claim
     * that is present and names another stack is always refused; a missing
     * one is tolerated only during the `jwt.accept_unbound_tokens` window
     * (tokens minted before this change carry `iss` but no `aud`).
     *
     * @param  array<string, mixed>  $claims
     */
    private static function boundHere(array $claims): bool
    {
        $iss = $claims['iss'] ?? null;
        $aud = $claims['aud'] ?? null;

        if (($iss === null || $aud === null) && ! config('jwt.accept_unbound_tokens')) {
            return false;
        }

        if ($iss !== null && (! is_string($iss) || self::normalise($iss) !== self::normalise(self::issuer()))) {
            return false;
        }

        if ($aud !== null) {
            $audiences = is_array($aud) ? $aud : [$aud];
            $here = self::normalise(self::audience());

            if (! collect($audiences)->contains(fn ($a) => is_string($a) && self::normalise($a) === $here)) {
                return false;
            }
        }

        return true;
    }

    private static function issuer(): string
    {
        return (string) (config('jwt.issuer') ?: config('app.url'));
    }

    private static function audience(): string
    {
        return self::normalise((string) (config('jwt.audience') ?: config('app.url')));
    }

    private static function normalise(string $value): string
    {
        return rtrim(trim($value), '/');
    }

    private static function secret(): string
    {
        $secret = (string) config('jwt.secret');

        if ($secret === '') {
            throw new \RuntimeException('JWT_SECRET is not set. Run `php artisan key:generate` equivalent for JWT or set JWT_SECRET in the environment.');
        }

        return $secret;
    }
}
