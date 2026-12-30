import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

// Dialogs and toasts are teleported to <body>, so the direction they inherit is
// whatever setLocale() puts on <html>. No reload: only the attributes and the
// reactive locale change.
describe('setLocale', () => {
    let mod
    let html
    let store

    beforeEach(async () => {
        store = {}
        html = { lang: '', dir: '' }
        vi.resetModules()
        vi.stubGlobal('localStorage', { getItem: (k) => store[k] ?? null, setItem: (k, v) => { store[k] = v } })
        vi.stubGlobal('document', { documentElement: html, createElement: () => ({}) })
        mod = await import('./index.js')
    })
    afterEach(() => vi.unstubAllGlobals())

    it('turns the whole document right-to-left in Arabic and back in English', () => {
        mod.setLocale('ar')
        expect(html).toEqual({ lang: 'ar', dir: 'rtl' })
        expect(mod.i18n.global.t('auth.login')).toBe('تسجيل الدخول')
        mod.setLocale('en')
        expect(html).toEqual({ lang: 'en', dir: 'ltr' })
        expect(mod.i18n.global.t('auth.login')).toBe('Log in')
    })

    it('saves the choice only when asked to', () => {
        mod.setLocale('en', { persist: false })
        expect(store.locale).toBeUndefined()
        mod.setLocale('en')
        expect(store.locale).toBe('en')
    })
})

describe('one Arabic word per idea', () => {
    it('calls the guest bill الحساب and the subscription الخطة', async () => {
        vi.resetModules()
        vi.stubGlobal('localStorage', { getItem: () => null, setItem: () => {} })
        const { i18n } = await import('./index.js')
        vi.unstubAllGlobals()
        const ar = i18n.global.getLocaleMessage('ar')
        for (const text of [ar.feature.bill_requests, ar.rep.bill_requests, ar.req.title, ar.nav.requests, ar.orders.joined_bill]) {
            expect(text).toContain('حساب')
            expect(text).not.toContain('فاتورة')
        }
        for (const text of [ar.orders.not_in_plan, ar.tbl.not_in_plan, ar.pos_orders.plan]) {
            expect(text).not.toContain('باقت')
        }
    })
})
