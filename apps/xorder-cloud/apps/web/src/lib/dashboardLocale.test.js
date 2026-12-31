import { describe, expect, it } from 'vitest'
import { initialDashboardLocale } from './dashboardLocale.js'
import { pickAlternate, pickLocalized } from '@xorder/ui/localize.js'

describe('initialDashboardLocale (XORD-023)', () => {
    it('keeps an English choice in an Arabic-only restaurant', () => {
        expect(initialDashboardLocale({ bilingual: false, default_language: 'ar' }, 'en')).toBeNull()
    })

    it('keeps an Arabic choice in an English-only restaurant', () => {
        expect(initialDashboardLocale({ bilingual: false, default_language: 'en' }, 'ar')).toBeNull()
    })

    it('keeps the choice in a bilingual restaurant', () => {
        expect(initialDashboardLocale({ bilingual: true, default_language: 'ar' }, 'en')).toBeNull()
    })

    it('seeds a browser with no choice from the restaurant default', () => {
        expect(initialDashboardLocale({ bilingual: false, default_language: 'en' }, null)).toBe('en')
        expect(initialDashboardLocale({ bilingual: true, default_language: 'ar' }, null)).toBe('ar')
        expect(initialDashboardLocale({ bilingual: true }, 'xx')).toBe('ar')
    })

    it('does nothing before the restaurant is known', () => {
        expect(initialDashboardLocale(null, null)).toBeNull()
    })
})

describe('an Arabic-only menu read in English', () => {
    const item = { name_ar: 'برجر', name_en: null }

    it('shows the Arabic name as the name, once', () => {
        expect(pickLocalized(item, 'name', 'en')).toBe('برجر')
        expect(pickAlternate(item, 'name', 'en')).toBe('')
    })

    it('still shows the other language under a bilingual name', () => {
        const both = { name_ar: 'برجر', name_en: 'Burger' }
        expect(pickAlternate(both, 'name', 'en')).toBe('برجر')
        expect(pickAlternate(both, 'name', 'ar')).toBe('Burger')
        expect(pickAlternate({ name_ar: 'برجر', name_en: 'برجر' }, 'name', 'en')).toBe('')
    })
})

describe('the boot fallback is not a saved choice (XORD-023)', () => {
    it('leaves a new browser seedable from the restaurant default', async () => {
        const { setLocale } = await import('@xorder/ui/i18n')
        localStorage.clear()

        // What main.js does on a browser with nothing saved.
        setLocale('ar', { persist: false })
        expect(localStorage.getItem('locale')).toBeNull()
        expect(initialDashboardLocale({ bilingual: false, default_language: 'en' }, localStorage.getItem('locale'))).toBe('en')

        // A person's own toggle is remembered.
        setLocale('en')
        expect(localStorage.getItem('locale')).toBe('en')
        expect(initialDashboardLocale({ bilingual: false, default_language: 'ar' }, localStorage.getItem('locale'))).toBeNull()
        localStorage.clear()
    })
})
