import axios from 'axios'

const BASE = import.meta.env.VITE_API_URL || ''

export async function fetchMenu(slug) {
    // Owner previews open the live menu with ?preview=1; forward it so the API
    // excludes the owner's own visit from the restaurant's view analytics.
    const isPreview = new URLSearchParams(window.location.search).has('preview')
    const { data } = await axios.get(`${BASE}/api/public/restaurants/${slug}/menu`, {
        headers: { Accept: 'application/json' },
        params: isPreview ? { preview: 1 } : undefined,
    })
    return data
}

/**
 * The cards of the popup shown when the menu opens; [] when there is none.
 * Given up on after 8 seconds: a popup that late is only an interruption.
 */
export async function fetchMenuPopup(slug) {
    const { data } = await axios.get(`${BASE}/api/public/restaurants/${slug}/menu-popup`, {
        headers: { Accept: 'application/json' },
        timeout: 8000,
    })
    return Array.isArray(data?.data) ? data.data : []
}

/**
 * Record the order server-side before the WhatsApp handoff, so the
 * restaurant keeps history even if the customer never sends the message.
 */
export async function postOrder(slug, payload) {
    const { data } = await axios.post(`${BASE}/api/public/restaurants/${slug}/orders`, payload, {
        // The server's reasons are shown to the diner: in the menu's language.
        headers: { Accept: 'application/json', 'X-Locale': payload.lang || 'ar' },
        // After this the diner is told it is not confirmed, and may try again.
        timeout: 20000,
    })
    return data
}

/**
 * XORD-083: price a table diner's cart with the branch's tax and service, the
 * way the till will bill it. The server computes every figure (minor units);
 * the menu only shows them.
 */
export async function quoteOrder(slug, payload) {
    const { data } = await axios.post(`${BASE}/api/public/restaurants/${slug}/orders/quote`, payload, {
        headers: { Accept: 'application/json' },
    })
    return data
}

/**
 * Read a system order's lifecycle status (NEW / COMPLETED / CANCELLED). Used on
 * the diner's return to decide whether their order is closed and it's time to
 * ask for feedback. Status-only — the endpoint exposes nothing else.
 */
export async function getOrderStatus(slug, id) {
    const { data } = await axios.get(`${BASE}/api/public/restaurants/${slug}/orders/${id}/status`, {
        headers: { Accept: 'application/json' },
    })
    return data
}

/** Table context for a scanned QR (tells us whether a presence fence applies). */
export async function getTableContext(token) {
    const { data } = await axios.get(`${BASE}/api/public/tables/${token}`, {
        headers: { Accept: 'application/json' },
    })
    return data
}

/**
 * Open a table menu session from a scanned table QR token. When the branch
 * fences its premises, `coords` ({ latitude, longitude }) must be inside it or
 * the backend refuses the session (presence check).
 */
export async function createTableSession(token, language, coords = null) {
    const payload = { language }
    if (coords) {
        payload.latitude = coords.latitude
        payload.longitude = coords.longitude
        if (coords.accuracy != null) payload.accuracy = coords.accuracy
    }
    const { data } = await axios.post(`${BASE}/api/public/tables/${token}/sessions`, payload, {
        headers: { Accept: 'application/json', 'X-Locale': language || 'ar' },
    })
    return data
}

/** Ask a staff member to bring the bill for the current table session. */
export async function createBillRequest(sessionToken, note) {
    const { data } = await axios.post(
        `${BASE}/api/public/sessions/${sessionToken}/bill-requests`,
        { note: note || undefined },
        { headers: { Accept: 'application/json' } },
    )
    return data
}

/** Poll a bill request's status by its opaque token. */
export async function getBillRequest(token) {
    const { data } = await axios.get(`${BASE}/api/public/bill-requests/${token}`, {
        headers: { Accept: 'application/json' },
    })
    return data
}

/** Cancel a bill request while it is still pending. */
export async function cancelBillRequest(token) {
    const { data } = await axios.patch(`${BASE}/api/public/bill-requests/${token}/cancel`, {}, {
        headers: { Accept: 'application/json' },
    })
    return data
}

/** Leave private feedback (rating + optional comment/contact) for the restaurant. */
export async function createReview(slug, payload, locale = 'ar') {
    const { data } = await axios.post(`${BASE}/api/public/restaurants/${slug}/reviews`, payload, {
        headers: { Accept: 'application/json', 'X-Locale': locale },
    })
    return data
}
