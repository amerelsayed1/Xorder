// What a menu popup card shows (menu-offers-dialog). Pure functions, so the
// choices are tested without a screen.

const MAX_PHOTOS = 3

export const linesOf = (card, role) => (card.lines || []).filter((l) => l.role === role)

/** The owner's own photo; without one, the photos of the items in the offer. */
export function photosOf(card, broken = {}) {
    if (card.image_url && !broken[card.image_url]) return [card.image_url]
    const urls = (card.lines || []).map((l) => l.image_url).filter((url) => url && !broken[url])
    return [...new Set(urls)].slice(0, MAX_PHOTOS)
}

/** The owner's text, unless it only repeats the title above it. */
export function noteOf(card, localize) {
    const text = (localize(card, 'text') || '').trim()
    return text === (localize(card, 'title') || '').trim() ? '' : text
}
