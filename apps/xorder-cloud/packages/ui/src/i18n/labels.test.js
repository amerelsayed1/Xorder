import { describe, expect, it } from 'vitest'
import { i18n } from './index.js'

const msg = (locale) => i18n.global.getLocaleMessage(locale)

// Every audit category the platform writes: the snake_case name of each model
// that uses the Auditable trait, plus each prefix passed to
// AuditLogger::record('<prefix>.…') (apps/api, checked 2026-12-14).
const AUDIT_CATEGORIES = [
    // Auditable models
    'branch', 'category', 'charge', 'dining_area', 'dining_table', 'financial_account', 'menu_item', 'menu_popup_card',
    'order', 'pos_cash_movement', 'pos_refund', 'pos_shift', 'pos_terminal', 'receipt_profile',
    'restaurant', 'role', 'stock_item', 'supplier', 'tax_rule', 'tender_account_default',
    'tender_type', 'unit', 'user',
    // AuditLogger::record prefixes
    'auth', 'platform_user', 'pos_licence', 'pos_order', 'pos_table', 'purchase_order', 'staff',
    'stock_movement', 'supplier_invoice', 'supplier_payment',
]

describe('audit log categories (XORD-091)', () => {
    for (const locale of ['en', 'ar']) {
        it(`names every category in ${locale}`, () => {
            const cats = msg(locale).audit.cat
            const missing = AUDIT_CATEGORIES.filter((c) => typeof cats[c] !== 'string' || cats[c] === '' || cats[c] === c)
            expect(missing).toEqual([])
        })
    }
})

describe('confirm buttons say what they do (XORD-100)', () => {
    it('the revoke-device confirm is not labelled like its cancel button', () => {
        for (const locale of ['en', 'ar']) {
            expect(msg(locale).pos_terminals.revoke).not.toBe(msg(locale).common.cancel)
        }
    })
})

describe('destructive confirm buttons differ from Cancel (XORD-100, XORD-140)', () => {
    for (const locale of ['en', 'ar']) {
        it(`${locale}: revoke buttons do not read the same as Cancel`, () => {
            const m = msg(locale)
            expect(m.licence.revoke).not.toBe(m.common.cancel)
            expect(m.pos_terminals.revoke).not.toBe(m.common.cancel)
        })
    }
})
