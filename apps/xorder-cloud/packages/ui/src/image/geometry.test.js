import { describe, expect, it } from 'vitest'
import {
    MAX_ZOOM, advisedSize, clampState, cropRect, fitBox, minZoom, outputSize, placeInFrame, safeArea, sharpness, startState, visiblePart, wholeZoom,
} from './geometry.js'
import { PLACEMENTS, SCREENS } from './placements.js'

const PHOTOS = { landscape: { w: 3000, h: 2000 }, portrait: { w: 2000, h: 3000 }, square: { w: 1500, h: 1500 }, strip: { w: 4000, h: 500 } }

describe('crop', () => {
    it('opens on the largest centred crop of the wanted shape', () => {
        expect(cropRect(PHOTOS.landscape, 4 / 3, startState(PHOTOS.landscape, 4 / 3, 'crop'))).toMatchObject({ y: 0, h: 2000 })
        const p = cropRect(PHOTOS.portrait, 4 / 3, startState(PHOTOS.portrait, 4 / 3, 'crop'))
        expect(p).toMatchObject({ x: 0, w: 2000, h: 1500, y: 750 })
    })

    for (const [name, src] of Object.entries(PHOTOS)) {
        it(`never leaves a ${name} photo, however far it is pushed`, () => {
            for (const zoom of [0.1, 1, 1.7, 99]) for (const cx of [-5, 0.2, 5]) for (const cy of [-5, 0.9, 5]) {
                const s = clampState(src, 4 / 3, 'crop', { zoom, cx, cy })
                const c = cropRect(src, 4 / 3, s)
                expect(s.zoom).toBeGreaterThanOrEqual(1)
                expect(s.zoom).toBeLessThanOrEqual(MAX_ZOOM)
                expect(c.x).toBeGreaterThanOrEqual(-1e-6)
                expect(c.y).toBeGreaterThanOrEqual(-1e-6)
                expect(c.x + c.w).toBeLessThanOrEqual(src.w + 1e-6)
                expect(c.y + c.h).toBeLessThanOrEqual(src.h + 1e-6)
            }
        })

        it(`a logo from a ${name} picture opens whole, and stays whole when zoomed out`, () => {
            const start = startState(src, 1, 'pad')
            for (const zoom of [start.zoom, 0]) for (const cx of [-5, 0.5, 5]) {
                const c = cropRect(src, 1, clampState(src, 1, 'pad', { zoom, cx, cy: cx }))
                expect(c.x).toBeLessThanOrEqual(1e-6)
                expect(c.y).toBeLessThanOrEqual(1e-6)
                expect(c.x + c.w).toBeGreaterThanOrEqual(src.w - 1e-6)
                expect(c.y + c.h).toBeGreaterThanOrEqual(src.h - 1e-6)
            }
        })

        it(`a ${name} logo zoomed right out fits inside the round frame`, () => {
            const c = cropRect(src, 1, { zoom: minZoom(src, 1, 'pad'), cx: 0.5, cy: 0.5 })
            expect(Math.hypot(src.w, src.h)).toBeCloseTo(c.w, 6)
            expect(wholeZoom(src, 1)).toBeGreaterThanOrEqual(minZoom(src, 1, 'pad'))
        })
    }
})

describe('what a frame shows', () => {
    it('cover fills the frame and contain stays inside it, both centred', () => {
        expect(fitBox(400, 300, { w: 88, h: 88 })).toEqual({ left: (88 - 88 * (4 / 3)) / 2, top: 0, width: 88 * (4 / 3), height: 88 })
        expect(fitBox(400, 200, { w: 100, h: 100 }, 'contain')).toEqual({ left: 0, top: 25, width: 100, height: 50 })
    })

    it('puts the same photo point in the same place as cutting first and fitting after', () => {
        const src = { w: 1200, h: 900 }
        const crop = { x: 300, y: 150, w: 400, h: 300 }
        const { box, photo } = placeInFrame(src, crop, { w: 160, h: 100 })
        // Photo point (500, 300) is the middle of the crop: the middle of the frame.
        const scale = photo.width / src.w
        expect(box.left + photo.left + 500 * scale).toBeCloseTo(80)
        expect(box.top + photo.top + 300 * scale).toBeCloseTo(50)
        // The crop's own left edge is the frame's left edge (the frame is wider in shape).
        expect(box.left + photo.left + 300 * scale).toBeCloseTo(0)
    })

    it('knows the part each shape keeps', () => {
        expect(visiblePart(4 / 3, 4 / 3)).toEqual({ x: 0, y: 0, w: 1, h: 1 })
        expect(visiblePart(4 / 3, 1).w).toBeCloseTo(0.75)
        expect(visiblePart(3, 6).h).toBeCloseTo(0.5)
    })

    it('the safe area is inside what every cover frame keeps', () => {
        for (const { aspect, frames } of Object.values(PLACEMENTS)) {
            const safe = safeArea(aspect, frames)
            if (!safe) continue
            for (const f of frames.filter((x) => x.fit !== 'contain')) for (const r of f.ratios || [f.w / f.h]) {
                const part = visiblePart(aspect, r)
                expect(safe.w).toBeLessThanOrEqual(part.w + 1e-9)
                expect(safe.h).toBeLessThanOrEqual(part.h + 1e-9)
            }
        }
    })
})

describe('sizes', () => {
    const { aspect, frames } = PLACEMENTS.item
    const advised = advisedSize(aspect, frames, SCREENS, 2000)

    it('advises what the hungriest frame needs, no more than the server keeps', () => {
        // The tall details window: 610 high at 4:3 is 813.3 wide, twice for a sharp screen.
        expect(advised).toEqual({ w: 1627, h: 1220 })
        expect(advisedSize(3, PLACEMENTS.cover.frames, SCREENS, 2000)).toEqual({ w: 2000, h: 667 })
        expect(advisedSize(1, [], SCREENS, 2000)).toBeNull()
    })

    it('warns when a frame would stretch the photo, and says less when it is only soft', () => {
        expect(sharpness(500, aspect, frames, advised)).toBe('low')
        expect(sharpness(1000, aspect, frames, advised)).toBe('soft')
        expect(sharpness(1627, aspect, frames, advised)).toBe('good')
        expect(sharpness(10, 1, [], null)).toBe('good')
    })

    it('never enlarges, and keeps the long side within the limit', () => {
        expect(outputSize({ w: 300, h: 225 }, 2000)).toEqual({ w: 300, h: 225 })
        expect(outputSize({ w: 4000, h: 3000 }, 2000)).toEqual({ w: 2000, h: 1500 })
    })
})
