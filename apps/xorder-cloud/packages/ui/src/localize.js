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
 * The record's name in the OTHER language, as a secondary line under
 * `pickLocalized`: '' when it is missing or is the very text already shown.
 * XORD-023: the interface language no longer follows the content language, so
 * an Arabic-only menu read in English shows its Arabic name once, not twice.
 */
export function pickAlternate(record, field, locale) {
    if (!record) return ''
    const other = record[`${field}_${locale === 'ar' ? 'en' : 'ar'}`] || ''
    return other && other !== pickLocalized(record, field, locale) ? other : ''
}
