// The sample slip on Settings › Receipt details (receipt-profile-preview).
//
// MIRRORS the till: `ReceiptDocument.of` in
// apps/xorder-pos/packages/shared_module/lib/features/receipt/receipt_document.dart
// and its labels in shared_module/lib/core/l10n/app_strings.dart. The header
// and footer follow the same order and the same "print only when entered"
// rules; the body is a fixed sample. If the slip changes there, change it here
// (receiptPreview.test.js pins the order).
//
// Pure: no Vue, no API. The page hands in what the form holds right now.

import { currencyLabel } from './currency.js'

// The till's slip labels, copied word for word.
export const SLIP_LABELS = {
    en: {
        taxReg: (n) => `TAX REG ${n}`,
        date: 'Date', time: 'Time', orderNumber: 'Order #', dayOrderNumber: 'Order no.',
        cashier: 'Cashier', till: 'Till', orderType: 'Order type',
        item: 'Item', qty: 'Qty', price: 'Price',
        subtotal: 'Subtotal', vat: (p) => `VAT (${p}%)`, total: 'Total',
        thanks: 'Thank You',
    },
    ar: {
        taxReg: (n) => `TAX REG ${n}`,
        date: 'التاريخ', time: 'الوقت', orderNumber: 'رقم الطلب', dayOrderNumber: 'رقم الطلب اليومي',
        cashier: 'الكاشير', till: 'الجهاز', orderType: 'نوع الطلب',
        item: 'الصنف', qty: 'الكمية', price: 'السعر',
        subtotal: 'المجموع الفرعي', vat: (p) => `ضريبة القيمة المضافة (${p}%)`, total: 'الإجمالي',
        thanks: 'شكراً لزيارتكم',
    },
}

const SAMPLE = {
    en: { cashier: 'CASHIER', till: 'Till 1', orderType: 'Takeaway', items: [['Sample item', 2, 4500], ['Another item', 1, 3000]] },
    ar: { cashier: 'الكاشير', till: 'كاشير ١', orderType: 'تيك أواي', items: [['صنف للتجربة', 2, 4500], ['صنف آخر', 1, 3000]] },
}

const clean = (v) => (v == null ? '' : String(v)).trim()

/** The till's printed address: building, street, city, governate (`BranchAddress.printed`). */
export function printedAddress(p) {
    return [p.building_number, p.street, p.region_city, p.governate].map(clean).filter(Boolean).join(', ')
}

/**
 * An amount as the slip prints it: "120.00 EGP", and in Arabic the figure with
 * ج.م on its left. The page shows amounts in a left-to-right box, so the Arabic
 * one carries its own direction (RLI … PDI, the figure in LRI … PDI).
 */
function money(minor, lang, currency) {
    const amount = (minor / 100).toFixed(2)
    const label = currencyLabel(currency, lang, currency)
    return lang === 'ar' ? `\u2067\u2066${amount}\u2069\u00a0${label}\u2069` : `${amount} ${label}`
}

function pad(n) { return String(n).padStart(2, '0') }

/**
 * The slip as a list of blocks, top to bottom.
 *
 * @param {object} o
 * @param {object} o.profile   the branch form's current values
 * @param {string} o.registrationNumber  the taxpayer's number (restaurant-level)
 * @param {string} o.fallbackName  printed when the trade name is empty
 * @param {string} o.logoUrl   the restaurant's logo, or ''
 * @param {'ar'|'en'} o.language  the restaurant's slip language
 * @param {string} o.currency  ISO code, e.g. EGP
 * @param {Date} [o.now]
 */
export function buildReceiptPreview({ profile = {}, registrationNumber = '', fallbackName = '', logoUrl = '', language = 'en', currency = 'EGP', now = new Date() }) {
    const lang = language === 'ar' ? 'ar' : 'en'
    const L = SLIP_LABELS[lang]
    const S = SAMPLE[lang]
    const blocks = []

    // ── Header: as the till, each line only when somebody entered it.
    if (clean(logoUrl)) blocks.push({ kind: 'logo', src: clean(logoUrl) })
    const name = clean(profile.trade_name) || clean(fallbackName)
    blocks.push({ kind: 'title', text: name.toUpperCase() })
    const phone = clean(profile.phone)
    if (phone) blocks.push({ kind: 'centre', text: phone, glyph: 'phone', numeric: true })
    const address = printedAddress(profile)
    if (address) blocks.push({ kind: 'centre', text: address, glyph: 'pin' })
    const reg = clean(registrationNumber)
    if (reg) blocks.push({ kind: 'small', text: L.taxReg(reg), numeric: true })
    const header = clean(profile.header_note)
    if (header) blocks.push({ kind: 'small', text: header })

    // ── Who, when, which: a sample.
    blocks.push({ kind: 'rule' })
    const d = now
    blocks.push({ kind: 'row', label: L.date, value: `${pad(d.getDate())}/${pad(d.getMonth() + 1)}/${d.getFullYear()}`, numeric: true })
    blocks.push({ kind: 'row', label: L.time, value: `${pad(d.getHours())}:${pad(d.getMinutes())}`, numeric: true })
    blocks.push({ kind: 'row', label: L.orderNumber, value: `MAIN-${d.getFullYear()}-000001`, numeric: true })
    blocks.push({ kind: 'row', label: L.dayOrderNumber, value: '1', numeric: true })
    blocks.push({ kind: 'row', label: L.cashier, value: S.cashier })
    blocks.push({ kind: 'row', label: L.till, value: S.till })
    blocks.push({ kind: 'row', label: L.orderType, value: S.orderType })

    // ── What was sold: a sample, VAT 14% added on top.
    blocks.push({ kind: 'items-head', item: L.item, qty: L.qty, price: L.price })
    let subtotal = 0
    for (const [label, qty, unit] of S.items) {
        const line = qty * unit
        subtotal += line
        blocks.push({ kind: 'item', name: label, qty: String(qty), price: money(line, lang, currency) })
    }
    const vat = Math.round(subtotal * 0.14)
    blocks.push({ kind: 'rule', dashed: true })
    blocks.push({ kind: 'row', label: L.subtotal, value: money(subtotal, lang, currency), numeric: true, amount: true })
    blocks.push({ kind: 'row', label: L.vat('14'), value: money(vat, lang, currency), numeric: true, amount: true })
    blocks.push({ kind: 'total', label: L.total, value: ((subtotal + vat) / 100).toFixed(2), currency: currencyLabel(currency, lang, currency) })

    // ── Footer: the business's own words, then the one thank-you.
    const footer = clean(profile.footer_note)
    if (footer) blocks.push({ kind: 'centre', text: footer })
    blocks.push({ kind: 'strong', text: L.thanks })
    blocks.push({ kind: 'small', text: 'xorder.io' })

    return { rtl: lang === 'ar', blocks }
}
