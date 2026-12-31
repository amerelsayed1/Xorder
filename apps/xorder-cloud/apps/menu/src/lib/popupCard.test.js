import { describe, expect, it } from 'vitest'
import { linesOf, noteOf, photosOf } from './popupCard.js'

const localize = (record, field) => record[`${field}_en`]

describe('menu popup card', () => {
    it("shows the owner's photo alone, and the items' photos without one", () => {
        const lines = [{ image_url: '/a.jpg' }, { image_url: null }, { image_url: '/b.jpg' }, { image_url: '/a.jpg' }]
        expect(photosOf({ image_url: '/own.jpg', lines })).toEqual(['/own.jpg'])
        expect(photosOf({ image_url: null, lines })).toEqual(['/a.jpg', '/b.jpg'])
    })

    it('shows three photos at most', () => {
        expect(photosOf({ lines: ['/1', '/2', '/3', '/4'].map((image_url) => ({ image_url })) })).toEqual(['/1', '/2', '/3'])
    })

    it('leaves out photos that failed, and copes with none', () => {
        const card = { image_url: '/own.jpg', lines: [{ image_url: '/a.jpg' }, { image_url: '/b.jpg' }] }
        expect(photosOf(card, { '/own.jpg': true, '/a.jpg': true })).toEqual(['/b.jpg'])
        expect(photosOf({ image_url: null })).toEqual([])
        // An older server sends lines without photos.
        expect(photosOf({ image_url: null, lines: [{ name_en: 'Latte' }] })).toEqual([])
    })

    it('hides a text that only repeats the title', () => {
        expect(noteOf({ title_en: 'Breakfast', text_en: ' Breakfast ' }, localize)).toBe('')
        expect(noteOf({ title_en: 'Breakfast', text_en: 'Until 11' }, localize)).toBe('Until 11')
        expect(noteOf({ title_en: 'Breakfast', text_en: null }, localize)).toBe('')
    })

    it('splits the lines by what they are for', () => {
        const card = { lines: [{ role: 'buy' }, { role: 'get' }, { role: 'buy' }] }
        expect(linesOf(card, 'buy')).toHaveLength(2)
        expect(linesOf({}, 'buy')).toEqual([])
    })
})
