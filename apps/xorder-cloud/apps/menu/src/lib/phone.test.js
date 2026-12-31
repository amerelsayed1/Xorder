import { describe, expect, it } from 'vitest'
import { showPhoneError } from './phone.js'

describe('showPhoneError (XORD-090)', () => {
    it('explains a short number once the diner leaves the field', () => {
        expect(showPhoneError({ value: '0101234', touched: true })).toBe(true)
    })

    it('says nothing while the diner is still typing', () => {
        expect(showPhoneError({ value: '0101234' })).toBe(false)
    })

    it('says nothing for an empty field nobody tried to send yet', () => {
        expect(showPhoneError({ value: '', touched: true })).toBe(false)
    })

    it('always explains after a press of the send button', () => {
        expect(showPhoneError({ value: '', attempted: true })).toBe(true)
        expect(showPhoneError({ value: '0101234', attempted: true })).toBe(true)
    })

    it('never flags a valid number, Arabic digits included', () => {
        expect(showPhoneError({ value: '01012345678', attempted: true, touched: true })).toBe(false)
        expect(showPhoneError({ value: '٠١٠١٢٣٤٥٦٧٨', attempted: true, touched: true })).toBe(false)
    })
})
