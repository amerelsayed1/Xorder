import { describe, expect, it } from 'vitest'
import { money } from './format.js'

describe('money on the purchasing pages (H-15)', () => {
    it('groups thousands and keeps the currency on the line of the number', () => {
        expect(money(123456789, 2, 'EGP', 'ar')).toBe('\u20661,234,567.89\u2069\u00a0ج.م')
        expect(money(-59125, 2, 'EGP', 'ar')).toBe('\u2066-591.25\u2069\u00a0ج.م')
    })
    it('groups the whole part only', () => {
        expect(money(1234567, 3, 'KWD', 'en')).toContain('1,234.567')
        expect(money(null, 2, 'EGP', 'en')).toContain('0.00')
    })
})
