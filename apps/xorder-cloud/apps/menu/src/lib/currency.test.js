import { describe, expect, it } from 'vitest'
import { currencySymbol } from './currency.js'

describe('currencySymbol', () => {
    it('writes the Egyptian pound in the menu language', () => {
        const egypt = { currency: 'EGP', currency_symbol: 'EGP' }
        expect(currencySymbol(egypt, true)).toBe('ج.م')
        expect(currencySymbol(egypt, false)).toBe('EGP')
    })

    it('keeps the API symbol elsewhere, and is empty when there is none', () => {
        expect(currencySymbol({ currency: 'SAR', currency_symbol: 'ر.س' }, false)).toBe('ر.س')
        expect(currencySymbol({ currency: 'SAR' }, true)).toBe('SAR')
        expect(currencySymbol(null, true)).toBe('')
    })
})
