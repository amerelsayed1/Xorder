import { describe, expect, it } from 'vitest'
import { sendButtonDisabled } from './sendButton.js'

// XORD-053: the Send order button is pale only when pressing it does nothing.
describe('sendButtonDisabled', () => {
    it('is enabled, so full colour, when the order can be sent', () => {
        expect(sendButtonDisabled({ canOrder: true, isSubmitting: false })).toBe(false)
    })
    it('stays enabled while a field is still invalid: the press shows the field message (XORD-090)', () => {
        // Field validity is not an input: an enabled button never looks disabled.
        expect(sendButtonDisabled({ canOrder: true, isSubmitting: false, phoneInvalid: true })).toBe(false)
    })
    it('is disabled while the order is being sent', () => {
        expect(sendButtonDisabled({ canOrder: true, isSubmitting: true })).toBe(true)
    })
    it('is disabled when nothing can be ordered (empty cart, no order type, no WhatsApp number)', () => {
        expect(sendButtonDisabled({ canOrder: false, isSubmitting: false })).toBe(true)
    })
})
