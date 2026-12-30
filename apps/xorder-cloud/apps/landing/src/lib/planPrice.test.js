import { describe, expect, it } from 'vitest'
import { planPrice } from './planPrice.js'

const t = (key) => key

describe('planPrice', () => {
    it('keeps the amount and its currency in one part, the period in the other', () => {
        expect(planPrice({ price: 12500, currency: 'EGP' }, 'en', t)).toEqual({ amount: '12,500 EGP', period: 'landing.price_per_month' })
        expect(planPrice({ price: '749', currency: 'EGP' }, 'ar', t)).toEqual({ amount: '749 ج.م', period: 'landing.price_per_month' })
    })

    it('shows the code when Arabic has no symbol for it', () => {
        expect(planPrice({ price: 5, currency: 'TRY' }, 'ar', t).amount).toBe('5 TRY')
    })

    it('has no period for a free or a custom price', () => {
        expect(planPrice({ price: 0 }, 'ar', t)).toEqual({ amount: 'landing.price_free', period: '' })
        for (const price of [null, undefined]) {
            expect(planPrice({ price }, 'en', t)).toEqual({ amount: 'landing.price_custom', period: '' })
        }
    })
})
