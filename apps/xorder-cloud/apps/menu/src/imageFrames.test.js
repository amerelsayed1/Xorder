import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { PLACEMENTS, SCREENS } from '../../../packages/ui/src/image/placements.js'

// The dashboard's crop dialog draws each guest frame from placements.js, but the
// frames themselves are set in app.css, MenuPopup.vue and the landing page. If one of these fails, the CSS changed:
// measure the frame again and change placements.js with it.

const clean = (text) => text.replace(/\/\*[\s\S]*?\*\//g, '')
const read = (path) => readFileSync(resolve(import.meta.dirname, path), 'utf8')
const scoped = (path) => clean(read(path).match(/<style scoped>([\s\S]*)<\/style>/)[1])

const css = clean(read('app.css'))
const popupCss = scoped('components/MenuPopup.vue')
const landingCss = scoped('../../landing/src/LandingView.vue')
const themeCss = clean(read('../../../packages/ui/src/theme.css'))

/** The top-level blocks of a piece of CSS, as [selector or @rule, body]. */
function blocks(text) {
    const out = []
    let depth = 0, start = 0, open = 0
    for (let i = 0; i < text.length; i++) {
        if (text[i] === '{' && depth++ === 0) open = i
        if (text[i] === '}' && --depth === 0) {
            out.push([text.slice(start, open).trim().replace(/\s+/g, ' '), text.slice(open + 1, i)])
            start = i + 1
        }
    }
    return out
}

/** The last value of a property for one selector, at top level or in one @media block. */
function value(selector, property, media = null, sheet = css) {
    const all = blocks(sheet)
    const rules = media ? all.filter(([s]) => [`@media (width <= ${media}px)`, `@media (max-width: ${media}px)`].includes(s)).flatMap(([, b]) => blocks(b)) : all
    return rules
        .filter(([s]) => s.split(/,\s*/).includes(selector))
        .flatMap(([, b]) => [...b.matchAll(/([\w-]+)\s*:\s*([^;]+);/g)])
        .filter(([, p]) => p === property)
        .at(-1)?.[2].trim()
}

const frame = (id, device) => PLACEMENTS.item.frames.find((f) => f.id === id && f.device === device)
const ratio = (text) => text.split('/').map(Number).reduce((a, b) => a / b)
const shape = (f) => f.w / f.h
const px = parseFloat

const PHOTO = '.product-image-wrap'
const ONLY = '.product-grid:has(> .product-card:only-child) .product-image-wrap'

describe('guest photo frames match the crop dialog', () => {
    it('product card: desktop, tablet, and a lone product on a tablet', () => {
        expect(ratio(value(PHOTO, 'aspect-ratio'))).toBeCloseTo(shape(frame('card', 'desktop')), 2)
        expect(ratio(value(PHOTO, 'aspect-ratio', 900))).toBeCloseTo(shape(frame('card', 'tablet')), 2)
        expect(ratio(value(ONLY, 'aspect-ratio', 900))).toBeCloseTo(shape(frame('only_card', 'tablet')), 2)
    })

    it('product card on a phone: a square thumbnail, for a lone product too', () => {
        const { w, h, radius } = frame('card', 'phone')
        for (const selector of [PHOTO, ONLY]) {
            expect(value(selector, 'width', 560)).toBe(`${w}px`)
            expect(value(selector, 'aspect-ratio', 560)).toBe(String(w / h))
            expect(value(selector, 'border-radius', 560)).toBe(`${radius}px`)
        }
    })

    it('cart line', () => {
        const { w, h } = frame('cart', 'phone')
        expect([value('.cart-item > img', 'width'), value('.cart-item > img', 'height')]).toEqual([`${w}px`, `${h}px`])
    })

    it('details window heights, which the previews were measured with', () => {
        expect(value('.modal-image-wrap', 'min-height')).toBe('min(610px, 92vh)')
        expect([value('.modal-image-wrap', 'height', 900), value('.modal-image-wrap', 'min-height', 900)]).toEqual(['30vh', '210px'])
        expect([value('.modal-image-wrap', 'height', 560), value('.modal-image-wrap', 'min-height', 560)]).toEqual(['26vh', '180px'])
    })

    it('menu popup: one photo whole, as wide as the window', () => {
        const [phone, desktop] = ['phone', 'desktop'].map((d) => PLACEMENTS.popup.frames.find((f) => f.device === d))
        const only = '.offer__photos img:only-child'
        expect(phone.w).toBe(SCREENS.phone.width - 2 * px(value('.popup-backdrop', 'padding', 640, popupCss)))
        expect(value('.menu-popup', 'width', null, popupCss)).toBe(`min(${desktop.w}px, 100%)`)
        expect(value(only, 'object-fit', null, popupCss)).toBe(desktop.fit)
        expect(value(only, 'max-height', null, popupCss)).toBe('60dvh')
        expect(phone.h).toBe(Math.round(0.6 * SCREENS.phone.height))
        expect(desktop.h).toBe(Math.round(0.6 * SCREENS.desktop.height))
        // Nothing may sit between the window and the photo again (D12).
        for (const selector of ['.menu-popup', '.offer']) expect(value(selector, 'padding', null, popupCss)).toBeUndefined()
        expect(value('.menu-popup__list', 'padding', null, popupCss)).toBe('0')
    })

    it('menu popup: three item photos in one strip on a phone', () => {
        const { w, h } = frame('offer', 'phone')
        const gap = px(value('.offer__photos', 'gap', null, popupCss))
        expect((PLACEMENTS.popup.frames[0].w - 2 * gap) / 3).toBeCloseTo(w, 1)
        expect(value('.offer__photos img:not(:only-child)', 'height', 640, popupCss)).toBe(`${h}px`)
    })

    it('landing page industry tile', () => {
        const [phone, desktop] = ['phone', 'desktop'].map((d) => PLACEMENTS.industry.frames.find((f) => f.device === d))
        const of = (property, media, selector = '.lp-industries') => value(selector, property, media, landingCss)
        const gap = px(of('gap'))
        const gutter = px(value(':root', '--gutter', 640, themeCss))
        expect(of('grid-template-columns', 560)).toBe('repeat(2, minmax(0, 1fr))')
        expect((SCREENS.phone.width - 2 * gutter - gap) / 2).toBe(phone.w)
        expect(of('grid-template-columns')).toBe('repeat(4, minmax(0, 1fr))')
        expect((px(of('max-width')) - 3 * gap) / 4).toBe(desktop.w)
        for (const f of [phone, desktop]) {
            expect(of('min-height', null, '.lp-industry')).toBe(`${f.h}px`)
            expect(of('border-radius', null, '.lp-industry')).toBe(`${f.radius}px`)
        }
        expect(of('background-size', null, '.lp-industry--photo')).toBe('cover')
        // A border, even a transparent one, shows the photo's opposite edge.
        expect(of('border', null, '.lp-industry--photo')).toBe('0')
    })
})
