<?php

namespace App\Http\Controllers\Public;

use App\Http\Controllers\Controller;
use App\Services\MenuShellService;
use App\Services\PublicMenuService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

class MenuShellController extends Controller
{
    public function __construct(
        private readonly PublicMenuService $menu,
        private readonly MenuShellService $shell,
    ) {}

    /**
     * {slug}.domain/menu — the guest-menu SPA shell with per-restaurant SEO
     * meta injected server-side. nginx falls back here for any /menu/ URI
     * that is not a static asset.
     */
    public function show(Request $request): Response
    {
        // Same resolution the SPA uses client-side: first hostname label.
        $slug = strtolower(strtok($request->getHost(), '.'));
        $restaurant = $this->menu->findBySlug($slug);
        $visible = $restaurant !== null && $this->menu->isVisible($restaurant);

        $html = $this->shell->render($restaurant, $visible);
        abort_if($html === null, 503, 'Menu app is not built.');

        // Unknown slug → 404 so crawlers drop the URL; the body still carries
        // the SPA, which renders its own "unavailable" screen.
        $response = response($html, $restaurant === null ? 404 : 200)
            ->header('Content-Type', 'text/html; charset=utf-8')
            ->header('Cache-Control', 'no-cache');

        // Order-tracking links (/menu/o/{token}) belong to one diner, and the
        // join page (/menu/p) is the same code page for everyone: neither is
        // for a search index. Crawlers do not run the page's JavaScript, so say
        // it here.
        if ($request->is('menu/o/*', 'menu/p', 'menu/p/*')) {
            $response->header('X-Robots-Tag', 'noindex, nofollow');
        }

        return $response;
    }

    /**
     * Legacy /r/{slug} links (early printed QR codes, README fallback).
     * With MENU_DOMAIN configured the canonical menu lives on the subdomain,
     * so redirect; without it (path-based dev) serve the shell directly.
     */
    public function legacy(Request $request, string $slug, ?string $token = null): Response|RedirectResponse
    {
        $restaurant = $this->menu->findBySlug($slug);
        abort_if($restaurant === null, 404);

        // XORD-129: /r/{slug}/t/{token} is the table QR Restaurant::tableUrl()
        // prints when MENU_DOMAIN is unset; it had no route. The menu reads
        // the table token from the /t/{token} path, as it does on /menu/t/….
        if (config('platform.menu_domain')) {
            return redirect()->away($token === null ? $restaurant->publicUrl() : $restaurant->tableUrl($token), 302);
        }

        $html = $this->shell->render($restaurant, $this->menu->isVisible($restaurant));
        abort_if($html === null, 503, 'Menu app is not built.');

        return response($html)
            ->header('Content-Type', 'text/html; charset=utf-8')
            ->header('Cache-Control', 'no-cache');
    }

    /**
     * /r/{slug}/o/{token}: the order-tracking link Restaurant::trackingUrl()
     * prints when MENU_DOMAIN is unset; like the /t/ form (XORD-129) it had no
     * route. Redirects to /menu/o/{token} on the subdomain when there is one.
     * The page belongs to one diner, so it is kept out of the index, as
     * /menu/o/… is in show().
     */
    public function legacyTracking(Request $request, string $slug, string $token): Response|RedirectResponse
    {
        $restaurant = $this->menu->findBySlug($slug);
        abort_if($restaurant === null, 404);

        if (config('platform.menu_domain')) {
            return redirect()->away($restaurant->trackingUrl($token), 302);
        }

        $response = $this->legacy($request, $slug);

        return $response->header('X-Robots-Tag', 'noindex, nofollow');
    }
}
