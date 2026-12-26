<?php

use App\Http\Controllers\Public\DynamicQrRedirectController;
use App\Http\Controllers\Public\MenuShellController;
use App\Http\Controllers\Public\SitemapController;
use Illuminate\Support\Facades\Route;

/*
|--------------------------------------------------------------------------
| Public menu — Vue SPA shell served through Laravel
|--------------------------------------------------------------------------
| The guest menu is the Vue SPA in apps/menu, but its HTML entry is served
| by Laravel (nginx falls back to PHP for non-asset /menu/ URIs) so each
| restaurant's <head> carries real SEO/OG/JSON-LD tags — WhatsApp and other
| link-preview bots never execute JavaScript. Menu data stays on /api/*.
*/

Route::get('/menu/{path?}', [MenuShellController::class, 'show'])
    ->where('path', '.*');

// Dynamic QR codes (docs/features/dynamic-qr, part C): the printed image holds
// only /q/{code}; the destination is looked up on every scan. Reaches PHP via
// the `location ^~ /q/` block in docker/nginx/laravel.conf.
Route::get('/q/{code}', [DynamicQrRedirectController::class, 'show'])
    ->where('code', '[A-Za-z0-9]{4,16}')
    ->middleware('throttle:qr-scan');

// Legacy path-based menu URLs (early printed QR codes point here).
Route::get('/r/{slug}', [MenuShellController::class, 'legacy']);

// XORD-129: the table QR's path form (Restaurant::tableUrl without MENU_DOMAIN).
Route::get('/r/{slug}/t/{token}', [MenuShellController::class, 'legacy'])
    ->where('token', '[A-Za-z0-9]+');

// The order-tracking link's path form (Restaurant::trackingUrl without MENU_DOMAIN).
Route::get('/r/{slug}/o/{token}', [MenuShellController::class, 'legacyTracking'])
    ->where('token', '[A-Za-z0-9]{40}');

// Landing + all visible restaurant menus, for crawlers.
Route::get('/sitemap.xml', [SitemapController::class, 'index']);
