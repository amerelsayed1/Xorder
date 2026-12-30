// Localized currency glyphs: the API sends the ISO code; Arabic gets the native
// symbol, other locales fall back to the code.
const AR_CURRENCY = { EGP: 'ج.م', SAR: 'ر.س', AED: 'د.إ', USD: '$', KWD: 'د.ك', QAR: 'ر.ق', BHD: 'د.ب', OMR: 'ر.ع', JOD: 'د.أ', EUR: '€', GBP: '£' }

/**
 * The price on a plan card, in two parts so that a narrow card can put the
 * period on its own line but never splits the amount from its currency.
 */
export function planPrice(plan, locale, t) {
    if (plan.price === null || plan.price === undefined) return { amount: t('landing.price_custom'), period: '' }
    const amount = Number(plan.price)
    if (amount === 0) return { amount: t('landing.price_free'), period: '' }
    const ar = locale === 'ar'
    // Latin digits in Arabic too, like every other amount (owner, 29 Dec 2026).
    const num = new Intl.NumberFormat('en-US').format(amount)
    const currency = ar ? (AR_CURRENCY[plan.currency] || plan.currency) : plan.currency
    return { amount: `${num} ${currency}`, period: t('landing.price_per_month') }
}
