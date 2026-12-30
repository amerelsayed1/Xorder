import { describe, expect, it } from 'vitest'
import { useLocale } from '../composables/useLocale.js'
import { emptyMenuState } from './emptyMenu.js'

describe('emptyMenuState', () => {
    it('says the menu is not ready when nobody searched', () => {
        for (const search of ['', '   ', null, undefined]) expect(emptyMenuState(search).title).toBe('menu_empty_title')
    })

    it('says there are no results after a search', () => {
        expect(emptyMenuState(' بيتزا ')).toMatchObject({ title: 'no_results_title', hint: 'no_results_hint' })
    })

    it('has its words in both languages', () => {
        for (const lang of ['ar', 'en']) {
            const { t } = useLocale(lang)
            for (const search of ['', 'x']) {
                const { title, hint } = emptyMenuState(search)
                expect(t(title)).not.toBe(title)
                expect(t(hint)).not.toBe(hint)
            }
        }
    })
})
