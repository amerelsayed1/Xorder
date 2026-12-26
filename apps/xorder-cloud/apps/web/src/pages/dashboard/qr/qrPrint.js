// Print templates for the QR code builder (docs/features/dynamic-qr, part B).
// Pure functions, no Vue: they turn the server's template data into printed
// pages, so the layout rules (sizes, how many per page, which languages) are
// testable without a browser. The page itself only draws what these return.

// Physical sizes in millimetres (BR-16). `perPage` cards share one sheet; a
// card is the cut-out unit (one tent, one sticker, one poster).
export const TEMPLATES = {
    // One upright card per table, nothing printed upside down (D13). The `fold`
    // option (front + upside-down back) is no longer used by any template.
    tent_a6: { key: 'tent_a6', kind: 'table', page: { w: 105, h: 148 }, card: { w: 105, h: 148 }, perPage: 1 },
    tent_10x15: { key: 'tent_10x15', kind: 'table', page: { w: 100, h: 150 }, card: { w: 100, h: 150 }, perPage: 1 },
    sticker_8: { key: 'sticker_8', kind: 'any', page: { w: 210, h: 297 }, card: { w: 80, h: 80 }, perPage: 6 },
    sticker_5: { key: 'sticker_5', kind: 'any', page: { w: 210, h: 297 }, card: { w: 50, h: 50 }, perPage: 15 },
    sheet_a4: { key: 'sheet_a4', kind: 'table', page: { w: 210, h: 297 }, card: { w: 95, h: 88 }, perPage: 6 },
    poster_a4: { key: 'poster_a4', kind: 'single', page: { w: 210, h: 297 }, card: { w: 210, h: 297 }, perPage: 1 },
    poster_a5: { key: 'poster_a5', kind: 'single', page: { w: 148, h: 210 }, card: { w: 148, h: 210 }, perPage: 1 },
}

// The source a template can print: the menu code, the counter code, or tables.
export const SOURCES = ['menu', 'counter', 'tables']

export function sourcesFor(templateKey, data) {
    const tpl = TEMPLATES[templateKey]
    if (!tpl) return []
    const out = []
    if (tpl.kind !== 'table') {
        out.push('menu')
        if (data?.counter) out.push('counter')
    }
    if (tpl.kind !== 'single' && (data?.tables?.length ?? 0) > 0) out.push('tables')
    return out
}

// Text in the menu's languages only (BR-18): Arabic-only, English-only or both,
// primary first.
export function texts(data, design) {
    const langs = data?.languages?.length ? data.languages : ['en']
    return langs.map((lang) => ({
        lang,
        dir: lang === 'ar' ? 'rtl' : 'ltr',
        name: lang === 'ar' ? data.restaurant?.name_ar : data.restaurant?.name_en,
        cta: lang === 'ar' ? design?.cta_ar : design?.cta_en,
        tagline: (lang === 'ar' ? design?.tagline_ar : design?.tagline_en) || '',
    }))
}

// The one print layout, Brand hero (BR-20, D9): large logo on top (the names
// when there is no logo), tagline, two thin rules, code, call to action,
// footer. Print-only: the code image never changes. Returns which parts a
// card of this template draws, so small cards keep the code large.
export function partsFor(design, templateKey, { hasLogo = false } = {}) {
    const tpl = TEMPLATES[templateKey]
    const w = tpl?.card.w ?? 0
    const none = { heroLogo: false, heroNames: false, tagline: false, rules: false, cta: false, footer: false }
    // Under 6 cm only the table and the code fit (BR-24).
    if (!tpl || w < 60) return none
    // A folded tent face is only ~7 cm tall: tagline, rules and footer would
    // take the millimetres the code needs (AC-25), so tents never draw them.
    const fold = !!tpl.fold
    // Tagline and rules only where there is height to spare (the posters):
    // on the 8.8 cm sheet card they took the hero code under 30 mm.
    const roomy = !fold && tpl.card.h >= 120
    const hasTagline = !!(design?.tagline_en || design?.tagline_ar)
    return {
        // The logo is the header; the names stand in when there is none.
        heroLogo: hasLogo,
        heroNames: !hasLogo,
        tagline: roomy && hasTagline,
        rules: roomy,
        // A frame already carries the call to action inside the code (Q1).
        cta: !design?.frame && w >= 80,
        // D10: the footer is always printed where there is room; no switch.
        footer: !fold && w >= 80,
    }
}

// One card per code. Tables carry their label and area; the menu and counter
// codes carry none.
export function cardsFor(source, data, { tableIds = null, tillIds = null } = {}) {
    if (source === 'menu' && data?.menu) return [{ id: 'menu', svg: data.menu.svg, url: data.menu.url, label: null }]
    // Guest paging per till (guest-paging-per-terminal): one counter code per
    // till, its name at the bottom so each sign goes to the right till.
    if (source === 'counter' && tillIds) {
        const wanted = new Set(tillIds.map(Number))
        return (data?.tills || [])
            .filter((t) => wanted.has(Number(t.id)))
            .map((t) => ({ id: `till${t.id}`, svg: t.svg, url: t.url, label: t.name }))
    }
    if (source === 'counter' && data?.counter) return [{ id: 'counter', svg: data.counter.svg, url: data.counter.url, label: null }]
    if (source === 'tables') {
        const wanted = tableIds ? new Set(tableIds.map(Number)) : null
        return (data?.tables || [])
            .filter((t) => !wanted || wanted.has(Number(t.id)))
            .map((t) => ({ id: `t${t.id}`, svg: t.svg, url: t.url, label: t.label, area_ar: t.area_ar, area_en: t.area_en }))
    }
    return []
}

// Split the cards into sheets of `perPage` (the A4 sheet of 120 tables is 20
// pages of 6). `copies` repeats a single code to fill a sticker sheet.
export function paginate(cards, templateKey, { copies = 1 } = {}) {
    const tpl = TEMPLATES[templateKey]
    if (!tpl || !cards.length) return []
    const many = []
    for (const card of cards) {
        for (let i = 0; i < Math.max(1, copies); i++) many.push({ ...card, key: `${card.id}-${i}` })
    }
    const pages = []
    for (let i = 0; i < many.length; i += tpl.perPage) pages.push(many.slice(i, i + tpl.perPage))
    return pages
}

// The CSS @page rule for a template: exact paper size, no browser margins.
export function pageCss(templateKey) {
    const tpl = TEMPLATES[templateKey]
    if (!tpl) return ''
    return `@page { size: ${tpl.page.w}mm ${tpl.page.h}mm; margin: 0; }`
}

/**
 * A folded tent draws the same SVG twice (front and the upside-down back).
 * The server makes gradient ids unique per render ("qr<hex>-g1"); give the
 * second copy its own ids so no id repeats on the page.
 */
export function withIdSuffix(svg, suffix) {
    if (!svg || !suffix) return svg
    return svg.replace(/(\bid="|url\(#)(qr[0-9a-f]+-[A-Za-z0-9_-]+)/g, `$1$2-${suffix}`)
}
