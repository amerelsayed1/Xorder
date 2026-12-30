// Which order figures a restaurant's dashboard shows.

/**
 * A restaurant that only takes orders over WhatsApp: a menu that collects
 * orders and hands them to a chat. Payment happens outside the platform, so it
 * is shown order counts and never a sales figure.
 */
export function isWhatsappOnly(features = []) {
    return features.includes('whatsapp_ordering')
        && !features.includes('system_ordering')
        && !features.includes('pos')
}

/**
 * Orders staff still have to act on: new ones plus WhatsApp orders waiting for
 * Accept / Reject.
 */
export function waitingOrders(figures) {
    return (figures?.new_orders ?? 0) + (figures?.pending_orders ?? 0)
}

/**
 * How many orders arrived between two pulses, for the new-order sound. Accepting
 * a WhatsApp order moves it from pending to new; that is not an arrival, so a
 * rise in new orders is offset by a drop in pending ones. A count that is null
 * (not in the plan) or has no earlier value never counts as an arrival.
 */
export function orderArrivals(previous, current) {
    const change = (key) => (previous?.[key] == null || current?.[key] == null ? 0 : current[key] - previous[key])
    const pending = change('pending_orders')
    return Math.max(0, pending) + Math.max(0, change('new_orders') + Math.min(0, pending))
}
