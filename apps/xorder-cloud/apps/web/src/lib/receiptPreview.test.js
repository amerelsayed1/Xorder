import { describe, expect, it } from 'vitest'
import { buildReceiptPreview, printedAddress } from './receiptPreview.js'

const full = {
    trade_name: 'Elmenzlawy Restaurant',
    phone: '+201000000000',
    building_number: '1', street: 'Test Street', region_city: 'Nasr City', governate: 'Cairo',
    header_note: 'Welcome', footer_note: 'Wifi: guest',
}
const now = new Date(2026, 11, 27, 5, 26)
const kinds = (r) => r.blocks.map((b) => b.kind)
const texts = (r) => r.blocks.map((b) => b.text).filter(Boolean)

describe('buildReceiptPreview', () => {
    it('keeps the till order: logo, name, phone, address, TAX REG, header note … footer, thanks, xorder.io', () => {
        const r = buildReceiptPreview({ profile: full, registrationNumber: '999999999', logoUrl: '/logo.png', now })
        expect(kinds(r).slice(0, 6)).toEqual(['logo', 'title', 'centre', 'centre', 'small', 'small'])
        expect(texts(r).slice(0, 5)).toEqual([
            'ELMENZLAWY RESTAURANT', '+201000000000', '1, Test Street, Nasr City, Cairo', 'TAX REG 999999999', 'Welcome',
        ])
        expect(texts(r).slice(-3)).toEqual(['Wifi: guest', 'Thank You', 'xorder.io'])
    })

    it('leaves off every line nobody entered, as the till does', () => {
        const r = buildReceiptPreview({ profile: { trade_name: 'Cafe' }, now })
        expect(kinds(r).slice(0, 2)).toEqual(['title', 'rule'])
        expect(texts(r)).not.toContain('TAX REG ')
        expect(r.blocks.some((b) => b.kind === 'logo')).toBe(false)
    })

    it('prints the restaurant name when the trade name is empty', () => {
        const r = buildReceiptPreview({ profile: { trade_name: '  ' }, fallbackName: 'Menzlawy', now })
        expect(r.blocks[0]).toEqual({ kind: 'title', text: 'MENZLAWY' })
    })

    it('reads right to left with the till\'s Arabic labels', () => {
        const r = buildReceiptPreview({ profile: full, registrationNumber: '1', language: 'ar', now })
        expect(r.rtl).toBe(true)
        const labels = r.blocks.filter((b) => b.label).map((b) => b.label)
        expect(labels).toEqual(['التاريخ', 'الوقت', 'رقم الطلب', 'رقم الطلب اليومي', 'الكاشير', 'الجهاز', 'نوع الطلب',
            'المجموع الفرعي', 'ضريبة القيمة المضافة (14%)', 'الإجمالي'])
        expect(texts(r)).toContain('شكراً لزيارتكم')
    })

    it('adds the sample up: 2 × 45.00 + 30.00, VAT 14%', () => {
        const r = buildReceiptPreview({ profile: full, currency: 'EGP', now })
        const total = r.blocks.find((b) => b.kind === 'total')
        expect(total.value).toBe('136.80')
        expect(r.blocks.find((b) => b.label === 'Subtotal').value).toBe('120.00 EGP')
    })

    it('prints ج.م after the figure on an Arabic slip, as the till does (owner, 29 Dec 2026)', () => {
        const r = buildReceiptPreview({ profile: full, language: 'ar', currency: 'EGP', now })
        expect(r.blocks.find((b) => b.label === 'المجموع الفرعي').value).toBe('\u2067\u2066120.00\u2069\u00a0ج.م\u2069')
        expect(r.blocks.find((b) => b.kind === 'total')).toMatchObject({ value: '136.80', currency: 'ج.م' })
        expect(JSON.stringify(r.blocks)).not.toContain('EGP')
    })

    it('keeps the code of another currency on an Arabic slip', () => {
        const r = buildReceiptPreview({ profile: full, language: 'ar', currency: 'SAR', now })
        expect(r.blocks.find((b) => b.kind === 'total').currency).toBe('SAR')
    })
})

describe('printedAddress', () => {
    it('joins building, street, city and governate, skipping blanks', () => {
        expect(printedAddress({ street: 'X', governate: 'Cairo', floor: '3' })).toBe('X, Cairo')
        expect(printedAddress({})).toBe('')
    })
})
