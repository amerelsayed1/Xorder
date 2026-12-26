import { describe, expect, it } from 'vitest'
import { i18n } from './index.js'

// dynamic-qr AC-15: every QR builder string exists in English and Arabic.
const keys = (o, p = '') => Object.entries(o).flatMap(([k, v]) => (v && typeof v === 'object' ? keys(v, `${p}${k}.`) : [`${p}${k}`]))

describe('QR builder strings', () => {
    const en = i18n.global.getLocaleMessage('en')
    const ar = i18n.global.getLocaleMessage('ar')

    it('has the same keys in en and ar', () => {
        expect(keys(ar.qrb).sort()).toEqual(keys(en.qrb).sort())
        expect(keys(en.qrb).length).toBeGreaterThan(50)
    })

    it('has no empty string and a nav label in both languages', () => {
        for (const loc of [en, ar]) {
            for (const k of keys(loc.qrb)) expect(k.split('.').reduce((o, x) => o[x], loc.qrb)).not.toBe('')
            expect(loc.nav.qr_builder).toBeTruthy()
        }
    })

    it('really is Arabic in ar', () => {
        expect(ar.qrb.title).toMatch(/[؀-ۿ]/)
        expect(ar.qrb.dyn_delete_msg).toMatch(/[؀-ۿ]/)
    })
})
