<?php

return [

    /*
    |--------------------------------------------------------------------------
    | JWT signing secret
    |--------------------------------------------------------------------------
    |
    | Symmetric key used to sign and verify API access tokens (HS256). Keep it
    | out of source control — set JWT_SECRET in the environment. Rotating it
    | invalidates every issued token at once.
    |
    */

    'secret' => env('JWT_SECRET'),

    /*
    |--------------------------------------------------------------------------
    | Token lifetime (minutes)
    |--------------------------------------------------------------------------
    |
    | How long an access token stays valid after it is issued. Tokens are
    | stateless, so this TTL is the only bound on a leaked token's usefulness —
    | keep it modest. Defaults to 7 days.
    |
    */

    'ttl' => (int) env('JWT_TTL', 60 * 24 * 7),

    /*
    |--------------------------------------------------------------------------
    | Signing algorithm
    |--------------------------------------------------------------------------
    */

    'algo' => env('JWT_ALGO', 'HS256'),

    /*
    |--------------------------------------------------------------------------
    | Issuer and audience (XORD-086)
    |--------------------------------------------------------------------------
    |
    | Every token names the stack that minted it (`iss`) and the stack it is
    | for (`aud`); both default to APP_URL. A token whose `iss` or `aud` names
    | another stack is refused even when its signature is valid, so a token
    | minted by a local or staging stack that shares the signing secret is not
    | accepted here. Compared with any trailing slash removed.
    |
    */

    'issuer' => env('JWT_ISSUER'),

    'audience' => env('JWT_AUDIENCE'),

    /*
    |--------------------------------------------------------------------------
    | Grace window for tokens minted before XORD-086
    |--------------------------------------------------------------------------
    |
    | Tokens issued before this change carry `iss` but no `aud` (and very old
    | ones may carry neither). While this is true such tokens are accepted if
    | what they do carry matches; set JWT_ACCEPT_UNBOUND_TOKENS=false once
    | every such token has expired (JWT_TTL after the deploy, 7 days by
    | default). A WRONG `iss` or `aud` is refused either way.
    |
    | While it is true, anyone who holds the signing secret can still mint a
    | token with no `iss`/`aud` that this stack accepts: the binding is only
    | complete once the window is closed.
    |
    */

    'accept_unbound_tokens' => (bool) env('JWT_ACCEPT_UNBOUND_TOKENS', true),

];
