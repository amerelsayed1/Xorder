import { describe, expect, it } from 'vitest'
import { i18n } from '../i18n/index.js'
import { safeArea } from './geometry.js'
import { PLACEMENTS, SCREENS, devicesOf, framesOn, placementKey } from './placements.js'

const frame = (key, id, device) => PLACEMENTS[key].frames.find((f) => f.id === id && f.device === device)

describe('frame table', () => {
    it('holds the measured product frames', () => {
        expect(frame('item', 'card', 'phone')).toMatchObject({ w: 88, h: 88, radius: 12 })
        expect(frame('item', 'card', 'tablet').w / frame('item', 'card', 'tablet').h).toBeCloseTo(3 / 2, 2)
        expect(frame('item', 'only_card', 'tablet').w / frame('item', 'only_card', 'tablet').h).toBeCloseTo(16 / 9, 2)
        expect(frame('item', 'card', 'desktop').w / frame('item', 'card', 'desktop').h).toBeCloseTo(16 / 10, 2)
    })

    it('covers the item details window from its tallest to its widest', () => {
        // Measured: 390 x 994 with 20 options on a 1080-high screen, 560 x 180 on a short one.
        expect(frame('item', 'details', 'phone').ratios[1]).toBeGreaterThanOrEqual(560 / 180)
        expect(frame('item', 'details', 'tablet').ratios).toEqual([1.85, 2.86])
        expect(frame('item', 'details', 'desktop').ratios[0]).toBeLessThanOrEqual(390 / 994)
        expect(frame('item', 'details_short', 'phone')).toMatchObject({ w: 560, h: 180, rare: true })
        expect(frame('item', 'details_many', 'desktop')).toMatchObject({ w: 390, h: 994, rare: true })
        const safe = safeArea(4 / 3, PLACEMENTS.item.frames)
        expect(safe.w).toBeCloseTo(0.29, 2)
        expect(safe.h).toBeCloseTo(0.43, 2)
    })

    it('shows the popup photo whole and never cuts it', () => {
        expect(PLACEMENTS.popup.mode).toBe('whole')
        expect(PLACEMENTS.popup.frames.every((f) => f.fit === 'contain')).toBe(true)
    })

    it('promises nothing for pictures no guest sees', () => {
        expect(PLACEMENTS.category.frames).toEqual([])
        expect(PLACEMENTS.feature.frames).toEqual([])
        expect(framesOn(PLACEMENTS.cover, 'phone')).toEqual([])
    })

    it('every frame has a size, a known screen, and a shape inside its own range', () => {
        for (const p of Object.values(PLACEMENTS)) for (const f of p.frames) {
            expect(f.w > 0 && f.h > 0).toBe(true)
            expect(SCREENS[f.device]).toBeTruthy()
            if (f.ratios) {
                expect(f.w / f.h).toBeGreaterThanOrEqual(f.ratios[0] - 0.01)
                expect(f.w / f.h).toBeLessThanOrEqual(f.ratios[1] + 0.01)
            }
        }
    })

    it('takes the page\'s placement, else the folder\'s, else promises nothing', () => {
        expect(placementKey('popup', 'items')).toBe('popup')
        expect(placementKey('', 'items')).toBe('item')
        expect(placementKey(undefined, 'covers')).toBe('cover')
        expect(placementKey('', 'uploads')).toBe('other')
        expect(devicesOf(PLACEMENTS.item)).toEqual(['phone', 'tablet', 'desktop'])
    })

    for (const locale of ['en', 'ar']) {
        it(`names every place, screen and frame in ${locale}`, () => {
            const words = i18n.global.getLocaleMessage(locale).image_editor
            for (const [key, p] of Object.entries(PLACEMENTS)) {
                expect(words.place[key], key).toBeTruthy()
                for (const f of p.frames) {
                    expect(words.frame[f.id], f.id).toBeTruthy()
                    expect(words.device[f.device], f.device).toBeTruthy()
                }
            }
        })
    }

    it('has the same words in both languages', () => {
        const keys = (o, at = '') => Object.entries(o).flatMap(([k, v]) => (typeof v === 'object' ? keys(v, `${at}${k}.`) : [at + k])).sort()
        const [en, ar] = ['en', 'ar'].map((l) => keys(i18n.global.getLocaleMessage(l).image_editor))
        expect(ar).toEqual(en)
    })
})
