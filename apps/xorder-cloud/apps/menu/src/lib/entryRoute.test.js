import { describe, expect, it } from 'vitest'
import { tillToken, trackingToken } from './entryRoute.js'

const TOKEN = 'Ab1'.repeat(13) + 'X' // 40 characters

describe('trackingToken', () => {
    it('reads the token from the subdomain form /menu/o/{token}', () => {
        expect(trackingToken(`/menu/o/${TOKEN}`)).toBe(TOKEN)
        expect(trackingToken(`/menu/o/${TOKEN}/`)).toBe(TOKEN)
    })

    it('reads the token from the path form /r/{slug}/o/{token} (no MENU_DOMAIN)', () => {
        expect(trackingToken(`/r/demo/o/${TOKEN}`)).toBe(TOKEN)
        expect(trackingToken(`/r/demo-cafe/o/${TOKEN}/`)).toBe(TOKEN)
    })

    it('is null for the menu, a table link and a malformed token', () => {
        expect(trackingToken('/menu/')).toBeNull()
        expect(trackingToken('/r/demo')).toBeNull()
        expect(trackingToken(`/r/demo/t/${TOKEN}`)).toBeNull()
        expect(trackingToken('/menu/o/short')).toBeNull()
        expect(trackingToken(`/r/demo/x/o/${TOKEN}`)).toBeNull()
    })
})

describe('tillToken', () => {
    it('reads a till token from /menu/p/{token}', () => {
        expect(tillToken(`/menu/p/${TOKEN}`)).toBe(TOKEN)
        expect(tillToken(`/menu/p/${TOKEN}/`)).toBe(TOKEN)
    })

    it('is null for the type-your-number page, a tracking link and a malformed token', () => {
        expect(tillToken('/menu/p')).toBeNull()
        expect(tillToken('/menu/p/')).toBeNull()
        expect(tillToken(`/menu/o/${TOKEN}`)).toBeNull()
        expect(tillToken('/menu/p/short')).toBeNull()
        expect(tillToken(`/menu/p/${TOKEN}x`)).toBeNull()
    })
})
