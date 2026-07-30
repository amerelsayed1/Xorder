<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Super Admin bootstrap credentials
    |--------------------------------------------------------------------------
    | Used by DatabaseSeeder to provision the single platform Super Admin.
    | Set real values in .env for any non-local environment.
    */
    /*
    |--------------------------------------------------------------------------
    | Public menu domain
    |--------------------------------------------------------------------------
    | When set (e.g. "tryorder.net"), each restaurant's public menu lives on
    | its own subdomain: https://{slug}.tryorder.net/menu. Requires a wildcard
    | DNS record (*.tryorder.net) and a wildcard TLS certificate. Leave null
    | for local/dev, where menus are served at /r/{slug} instead.
    */
    'menu_domain' => env('MENU_DOMAIN'),
    'menu_secure' => env('MENU_SECURE', true),
    'menu_port' => env('MENU_PORT'), // e.g. 8080 for local; unset on standard 80/443

    /*
    |--------------------------------------------------------------------------
    | Default phone country
    |--------------------------------------------------------------------------
    | ISO-3166 alpha-2 region used to parse phone numbers written in local
    | format (e.g. Egyptian "01xxxxxxxxx"). Numbers written in international
    | E.164 format ("+9665...") are validated against their own country's
    | rules regardless of this default. Set to the platform's primary market.
    */
    'default_phone_country' => env('PLATFORM_DEFAULT_COUNTRY', 'EG'),

    // Built guest-menu SPA entry (apps/menu). MenuShellService injects the
    // per-restaurant SEO tags into this file when serving /menu. Leave unset
    // to use the Docker/monorepo default locations.
    'menu_shell_path' => env('MENU_SHELL_PATH'),

    // Slugs that would collide with system subdomains — never assignable.
    'reserved_slugs' => [
        'www', 'app', 'api', 'admin', 'dashboard', 'mail', 'ftp', 'cdn',
        'assets', 'static', 'menu', 'qr', 'support', 'help', 'status',
    ],

    /*
    |--------------------------------------------------------------------------
    | Self-serve signup
    |--------------------------------------------------------------------------
    | OFF by default: the platform launches sales-led (landing → leads inbox →
    | manual provisioning). Flip SELF_SERVE_SIGNUP=true to open
    | POST /api/public/signup, which provisions a restaurant + admin with a
    | TRIAL subscription automatically.
    */
    'self_serve_signup' => env('SELF_SERVE_SIGNUP', false),
    'signup_trial_days' => env('SIGNUP_TRIAL_DAYS', 14),

    // How long a table menu session stays valid without activity (FR-SESSION-009).
    'table_session_ttl_minutes' => env('TABLE_SESSION_TTL_MINUTES', 240),

    // Cooldown before the same session can raise another bill request (FR-BILL-009).
    'bill_request_cooldown_seconds' => env('BILL_REQUEST_COOLDOWN_SECONDS', 120),

    // Geofence radius (metres) for the opt-in table-presence check: a diner's
    // device further than this from the branch is treated as off-site. Kept
    // generous to absorb GPS drift — the check only flags for review, never blocks.
    'table_presence_radius_m' => env('TABLE_PRESENCE_RADIUS_M', 300),

    // A private review with a rating at or below this threshold is "low" — it is
    // flagged in the dashboard and counted separately (Phase 3).
    'review_low_rating_threshold' => env('REVIEW_LOW_RATING_THRESHOLD', 3),

    /*
    |--------------------------------------------------------------------------
    | Report day-part periods (Phase 4 — Product Analytics)
    |--------------------------------------------------------------------------
    | Ordered windows used to bucket each order into a "time of day" for the
    | products-by-time report (FR-REPORT-005). Times are local to the
    | restaurant's timezone (restaurant.timezone ?? app.timezone). The last
    | window wraps past midnight (22:00 -> 02:00); orders that fall outside
    | every window land in a synthetic "other" bucket. "afternoon" is folded
    | into lunch to keep the windows contiguous and non-overlapping.
    */
    // Largest date span (in days) a single product-analytics report may query,
    // bounding in-memory aggregation. Requests beyond this are rejected (422).
    'report_max_range_days' => env('REPORT_MAX_RANGE_DAYS', 366),

    'report_periods' => [
        ['key' => 'breakfast', 'from' => '08:00', 'to' => '12:00'],
        ['key' => 'lunch', 'from' => '12:00', 'to' => '17:00'],
        ['key' => 'dinner', 'from' => '17:00', 'to' => '22:00'],
        ['key' => 'late_night', 'from' => '22:00', 'to' => '02:00'],
    ],

    'super_admin' => [
        'name' => env('SUPER_ADMIN_NAME', 'Super Admin'),
        'username' => env('SUPER_ADMIN_USERNAME', 'admin'),
        'email' => env('SUPER_ADMIN_EMAIL', 'admin@qrmenu.test'),
        // No fallback: the seeder fails closed if SUPER_ADMIN_PASSWORD is unset,
        // so production can never provision the platform admin with a default
        // credential. Set a strong value in the environment.
        'password' => env('SUPER_ADMIN_PASSWORD'),
    ],

    /*
    |--------------------------------------------------------------------------
    | Subscription gating
    |--------------------------------------------------------------------------
    | hide_menu_when_expired:
    |   false (default) -> EXPIRED restaurants keep a public menu, but the
    |                      dashboard becomes read-only (writes are blocked).
    |   true            -> EXPIRED behaves like SUSPENDED: the public menu
    |                      shows the "currently unavailable" page.
    |
    | Status-driven public visibility (ACTIVE only) is always enforced; this
    | flag only governs the subscription dimension.
    */
    'subscription' => [
        'hide_menu_when_expired' => env('HIDE_MENU_WHEN_EXPIRED', false),
        'enforce_dashboard_writes' => env('ENFORCE_SUBSCRIPTION_WRITES', true),
    ],

    /*
    |--------------------------------------------------------------------------
    | Image uploads
    |--------------------------------------------------------------------------
    */
    'uploads' => [
        'disk' => env('UPLOAD_DISK', 'public'),
        'max_kb' => 4096,
        'mimes' => ['jpg', 'jpeg', 'png', 'webp', 'avif'],
        'max_dimension' => 2000,
    ],

];
