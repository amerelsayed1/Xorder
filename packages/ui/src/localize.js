export function pickLocalized(record, field, locale) {
    if (!record) return ''
    const lang = locale === 'ar' ? 'ar' : 'en'
    const primary = `${field}_${lang}`
    const fallback = `${field}_${lang === 'ar' ? 'en' : 'ar'}`

    return record[primary] || record[fallback] || ''
}

export function localizedInitial(record, field, locale, fallback = '?') {
    return (pickLocalized(record, field, locale) || fallback).trim().charAt(0).toUpperCase()
}

/**
 * Which content languages a restaurant's forms should expose.
 * Bilingual (or unknown) restaurants edit both EN and AR; single-language
 * restaurants only see their default language's fields.
 */
export function contentLangs(restaurant) {
    if (!restaurant || restaurant.bilingual !== false) return { en: true, ar: true }
    const ar = restaurant.default_language === 'ar'
    return { en: !ar, ar }
}
