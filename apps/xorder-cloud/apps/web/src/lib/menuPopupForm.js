// The menu popup card form <-> the API (menu-offers-dialog). Pure functions, so
// the shape the server validates is tested without a screen.

export const CARD_TYPES = ['best_seller', 'deal', 'combo']

/** The line lists each kind of card has, in the order they are sent. */
export const LINE_ROLES = { best_seller: ['item'], deal: ['buy', 'get'], combo: ['item'] }

const TEXT = ['title_ar', 'title_en', 'text_ar', 'text_en', 'benefit_ar', 'benefit_en', 'image_url']

let nextKey = 1

/** `typed`: a name written only for this offer, in place of a menu item. */
export function newLine(role) {
    return { key: nextKey++, role, typed: false, menu_item_id: null, name_ar: '', name_en: '', quantity: 1, gone: null }
}

export function newForm(type) {
    const form = { type, price: '', starts_at: '', ends_at: '', is_active: true, lines: LINE_ROLES[type].map(newLine) }
    for (const f of TEXT) form[f] = ''
    return form
}

/**
 * `langs`: the content languages on screen. A text that exists only in one that
 * is switched off still reaches guests, so it is put in the visible field: the
 * owner sees what guests see, and can change or empty it.
 */
export function formFromCard(card, langs = ['ar', 'en']) {
    const form = { type: card.type, price: card.price ?? '', starts_at: card.starts_at || '', ends_at: card.ends_at || '', is_active: !!card.is_active }
    for (const f of TEXT) form[f] = card[f] || ''
    if (langs.length === 1) {
        const [shown, hidden] = langs[0] === 'ar' ? ['ar', 'en'] : ['en', 'ar']
        for (const f of ['title', 'text', 'benefit']) form[`${f}_${shown}`] ||= form[`${f}_${hidden}`]
    }
    form.lines = (card.lines || []).map((l) => {
        const line = { ...newLine(l.role), quantity: l.quantity }
        // An item deleted from the menu cannot be saved again: empty the line
        // and remember its name, so the owner sees what to replace.
        if (l.is_deleted) return { ...line, gone: { name_ar: l.name_ar, name_en: l.name_en } }
        if (l.menu_item_id != null) return { ...line, menu_item_id: l.menu_item_id }
        return { ...line, typed: true, name_ar: l.name_ar || '', name_en: l.name_en || '' }
    })
    return form
}

export function linesOf(form, role) {
    return form.lines.filter((l) => l.role === role)
}

/** The lines as sent: grouped by role, so an error's index can be traced back. */
export function orderedLines(form) {
    return LINE_ROLES[form.type].flatMap((role) => linesOf(form, role))
}

export function payloadFrom(form) {
    const out = {
        type: form.type,
        is_active: form.is_active,
        // Wall-clock strings, exactly as typed: the server reads them in the
        // restaurant's timezone. Never a Date, which would use this device's.
        starts_at: form.starts_at || null,
        ends_at: form.ends_at || null,
        lines: orderedLines(form).map((l) => (l.typed
            ? { role: l.role, menu_item_id: null, name_ar: l.name_ar || null, name_en: l.name_en || null, quantity: l.quantity || 1 }
            : { role: l.role, menu_item_id: l.menu_item_id, quantity: l.quantity || 1 })),
    }
    if (form.type !== 'best_seller') for (const f of TEXT) out[f] = form[f] || null
    if (form.type === 'combo') out.price = form.price === '' ? null : form.price
    return out
}

/**
 * The server's first message about each line, by the line's own key. Read once,
 * when the answer arrives: positions ("lines.2.name_ar") move as lines are added.
 */
export function lineErrors(errors, form) {
    const out = {}
    orderedLines(form).forEach((line, i) => {
        const key = Object.keys(errors).find((k) => k.startsWith(`lines.${i}.`))
        if (key) out[line.key] = errors[key][0]
    })
    return out
}

/** An item removed from the menu never comes back by itself: the card needs an edit. */
export const hasGoneItem = (card) => card.lines.some((l) => !l.is_available && (l.is_deleted || !(l.name_ar || l.name_en)))

/** Cards are ready for guests, but the popup's own switch hides them all. */
export const hiddenBySwitch = (popup) => !!popup && !popup.enabled && popup.cards.some((c) => c.status === 'live')

/** The order after moving one card up (-1) or down (+1), as the API wants it. */
export function movedOrder(cards, index, step) {
    const ids = cards.map((c) => c.id)
    const [id] = ids.splice(index, 1)
    ids.splice(index + step, 0, id)
    return ids.map((cardId, i) => ({ id: cardId, display_order: i }))
}
