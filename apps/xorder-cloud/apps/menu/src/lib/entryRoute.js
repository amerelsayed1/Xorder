// Which page a URL opens before the menu app boots (see main.js).

// Guest paging: a receipt QR opens the diner's order-number page. On the
// restaurant's subdomain that is /menu/o/{token}; without MENU_DOMAIN the
// platform prints the path form /r/{slug}/o/{token} (Restaurant::trackingUrl).
// The page needs only the 40-character token, never the slug.
const TRACKING = /^\/(?:menu|r\/[^/]+)\/o\/([A-Za-z0-9]{40})\/?$/

/** @returns {string|null} the tracking token, or null when this is not a tracking URL */
export function trackingToken(pathname) {
    const m = TRACKING.exec(pathname || '')
    return m ? m[1] : null
}

// Guest paging per till (docs/features/guest-paging-per-terminal): each till's own
// counter QR opens /menu/p/{token}, the restaurant's join page plus the till's
// 40-character token. The plain /menu/p (type your number) is not this.
const TILL = /^\/menu\/p\/([A-Za-z0-9]{40})\/?$/

/** @returns {string|null} the till's counter-QR token, or null */
export function tillToken(pathname) {
    const m = TILL.exec(pathname || '')
    return m ? m[1] : null
}
