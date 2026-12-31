import { isValidPhoneNumber } from 'libphonenumber-js'

// Arabic-Indic (٠-٩) and Persian (۰-۹) digits → Latin (0-9), so a customer
// typing "٠١٠..." is treated the same as "010...".
export function toLatinDigits(s) {
    return (s || '')
        .replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d))
        .replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d))
}

// Validate a phone number against its country's own rules (its "max count").
// International "+CC..." input is honored regardless of `country`; local input
// ("01xxxxxxxxx") is parsed against `country` (default Egypt).
export function isValidMobile(value, country = 'EG') {
    const v = toLatinDigits(String(value ?? '')).trim()
    if (!v) return false
    try {
        return isValidPhoneNumber(v, country)
    } catch {
        return false
    }
}

// XORD-090: when the checkout shows "enter a valid phone number". After a press
// of the send button (`attempted`), always; before it, as soon as the diner has
// left the field (`touched`) with something typed that is not a valid number,
// so a faded send button never goes unexplained. An untouched empty field says
// nothing until the diner tries to send.
export function showPhoneError({ value, attempted = false, touched = false }, country = 'EG') {
    if (isValidMobile(value, country)) return false
    if (attempted) return true
    return touched && toLatinDigits(String(value ?? '')).trim() !== ''
}
