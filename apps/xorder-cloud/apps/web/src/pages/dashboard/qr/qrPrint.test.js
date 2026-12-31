import { describe, expect, it } from 'vitest'
import { TEMPLATES, cardsFor, pageCss, paginate, partsFor, sourcesFor, texts, withIdSuffix } from './qrPrint.js'

// dynamic-qr AC-20 / AC-21 (data side): which codes a template prints, how
// they paginate, and which languages the text uses. The printed look and a
// real scan are checked by a person.
const table = (id, label, active = true) => ({ id, label, area_ar: 'داخلي', area_en: 'Indoor', is_active: active, url: `https://x/menu/t/T${id}`, svg: `<svg id="${id}"/>` })
const data = (over = {}) => ({
    languages: ['ar', 'en'],
    restaurant: { name_ar: 'مطعم', name_en: 'Bistro' },
    menu: { url: 'https://bistro.x/menu/', svg: '<svg id="menu"/>' },
    counter: { url: 'https://bistro.x/menu/pager', svg: '<svg id="counter"/>' },
    tables: Array.from({ length: 10 }, (_, i) => table(i + 1, `T${i + 1}`)),
    ...over,
})

describe('qr print templates', () => {
    it('gives one tent per table, each with its own name and url', () => {
        const cards = cardsFor('tables', data())
        const pages = paginate(cards, 'tent_a6')
        expect(pages).toHaveLength(10)
        expect(pages[3][0]).toMatchObject({ label: 'T4', url: 'https://x/menu/t/T4' })
    })

    it('puts 120 tables on 20 A4 sheets of 6', () => {
        const many = data({ tables: Array.from({ length: 120 }, (_, i) => table(i + 1, `T${i + 1}`)) })
        const pages = paginate(cardsFor('tables', many), 'sheet_a4')
        expect(pages).toHaveLength(20)
        expect(pages.every((p) => p.length === 6)).toBe(true)
    })

    it('prints only the chosen tables', () => {
        expect(cardsFor('tables', data(), { tableIds: ['2', 5] }).map((c) => c.label)).toEqual(['T2', 'T5'])
    })

    it('fills a sticker sheet with copies of one code', () => {
        const pages = paginate(cardsFor('menu', data()), 'sticker_5', { copies: 20 })
        expect(pages.map((p) => p.length)).toEqual([15, 5])
    })

    it('offers tables only to table templates and posters only single codes', () => {
        expect(sourcesFor('tent_a6', data())).toEqual(['tables'])
        expect(sourcesFor('poster_a4', data())).toEqual(['menu', 'counter'])
        expect(sourcesFor('sticker_8', data())).toEqual(['menu', 'counter', 'tables'])
        expect(sourcesFor('sticker_8', data({ counter: null, tables: [] }))).toEqual(['menu'])
    })

    it('writes text in the menu languages only, Arabic right to left', () => {
        const design = { cta_ar: 'امسح للطلب', cta_en: 'Scan to order', tagline_ar: 'مكان للراحة' }
        expect(texts(data({ languages: ['ar'] }), design)).toEqual([{ lang: 'ar', dir: 'rtl', name: 'مطعم', cta: 'امسح للطلب', tagline: 'مكان للراحة' }])
        expect(texts(data({ languages: ['en'] }), design)[0].tagline).toBe('')
        expect(texts(data(), design).map((x) => x.lang)).toEqual(['ar', 'en'])
    })

    it('sets the exact paper size with no margins', () => {
        expect(pageCss('tent_10x15')).toBe('@page { size: 100mm 150mm; margin: 0; }')
        expect(Object.keys(TEMPLATES)).toHaveLength(7)
    })
})

describe('withIdSuffix', () => {
    it('renames gradient ids and their references so a tent back face repeats no id', () => {
        const svg = '<svg><defs><linearGradient id="qr1a2b3c4d-g1"/></defs><rect fill="url(#qr1a2b3c4d-g1)"/><g data-qr-logo="1"/></svg>'
        const back = withIdSuffix(svg, 'b')
        expect(back).toContain('id="qr1a2b3c4d-g1-b"')
        expect(back).toContain('url(#qr1a2b3c4d-g1-b)')
        expect(back).not.toContain('"qr1a2b3c4d-g1"')
        expect(withIdSuffix('<svg/>', 'b')).toBe('<svg/>')
        expect(withIdSuffix(null, 'b')).toBe(null)
    })
})

describe('partsFor (Brand hero, the one print layout: BR-20 to BR-24, D9)', () => {
    it('a poster has the logo on top, tagline, two rules, call to action and footer', () => {
        expect(partsFor({ tagline_en: 'Place to recharge' }, 'poster_a4', { hasLogo: true }))
            .toEqual({ heroLogo: true, heroNames: false, tagline: true, rules: true, cta: true, footer: true })
    })
    it('the names stand in for a missing logo', () => {
        expect(partsFor({}, 'poster_a4', { hasLogo: false })).toMatchObject({ heroLogo: false, heroNames: true })
    })
    it('an old design with a layout key prints the same Brand hero', () => {
        expect(partsFor({ layout: 'block', tagline_en: 'x' }, 'poster_a5', { hasLogo: true }))
            .toEqual(partsFor({ tagline_en: 'x' }, 'poster_a5', { hasLogo: true }))
    })
    it('no tagline set: no tagline line, rules stay', () => {
        expect(partsFor({}, 'poster_a4', { hasLogo: true })).toMatchObject({ tagline: false, rules: true })
    })
    it('the 5 cm sticker keeps only the table and the code', () => {
        expect(partsFor({ tagline_en: 'x' }, 'sticker_5', { hasLogo: true }))
            .toEqual({ heroLogo: false, heroNames: false, tagline: false, rules: false, cta: false, footer: false })
    })
    it('no template prints a flipped (upside-down) face (D13)', () => {
        expect(Object.values(TEMPLATES).filter((t) => t.fold)).toEqual([])
    })
    it('tagline and rules only on cards at least 12 cm tall', () => {
        expect(partsFor({ tagline_en: 'x' }, 'sheet_a4', { hasLogo: true })).toMatchObject({ heroLogo: true, tagline: false, rules: false, footer: true })
    })
    it('the footer is always printed, even if an old design switched it off (D10), and a framed code has no separate call to action', () => {
        expect(partsFor({ powered_by: false }, 'sheet_a4').footer).toBe(true)
        expect(partsFor({ frame: true }, 'sheet_a4').cta).toBe(false)
    })
    it('the A6 and 10 × 15 table cards are one upright face with the full Brand hero (D13)', () => {
        expect(partsFor({ tagline_en: 'x' }, 'tent_10x15', { hasLogo: true })).toEqual(partsFor({ tagline_en: 'x' }, 'tent_a6', { hasLogo: true }))
        expect(partsFor({ tagline_en: 'x' }, 'tent_a6', { hasLogo: true }))
            .toEqual({ heroLogo: true, heroNames: false, tagline: true, rules: true, cta: true, footer: true })
    })
})

describe('counter codes per till (guest-paging-per-terminal)', () => {
    const withTills = () => ({
        menu: { svg: '<svg/>', url: 'm' },
        counter: { svg: '<svg/>', url: 'c' },
        tills: [
            { id: 3, name: 'Till 1', svg: '<svg id="a"/>', url: 'https://demo.x/menu/p/A' },
            { id: 4, name: 'Till 2', svg: '<svg id="b"/>', url: 'https://demo.x/menu/p/B' },
        ],
    })

    it('prints one card per chosen till, named at the bottom', () => {
        const cards = cardsFor('counter', withTills(), { tillIds: ['4', 3] })
        expect(cards.map((c) => c.label)).toEqual(['Till 1', 'Till 2'])
        expect(cards.map((c) => c.url)).toEqual(['https://demo.x/menu/p/A', 'https://demo.x/menu/p/B'])
        expect(cardsFor('counter', withTills(), { tillIds: ['4'] }).map((c) => c.id)).toEqual(['till4'])
    })

    it('without tills chosen, the restaurant-wide counter code is printed as before', () => {
        expect(cardsFor('counter', withTills())).toEqual([{ id: 'counter', svg: '<svg/>', url: 'c', label: null }])
    })
})
