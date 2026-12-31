import { describe, expect, it } from 'vitest'
import { formFromCard, hasGoneItem, hiddenBySwitch, lineErrors, linesOf, movedOrder, newForm, newLine, payloadFrom } from './menuPopupForm.js'

describe('menu popup form', () => {
    it('starts each kind of card with the lines it needs', () => {
        expect(newForm('best_seller').lines.map((l) => l.role)).toEqual(['item'])
        expect(newForm('deal').lines.map((l) => l.role)).toEqual(['buy', 'get'])
        expect(newForm('combo').lines.map((l) => l.role)).toEqual(['item'])
    })

    it('sends a best seller as one item and nothing written', () => {
        const form = newForm('best_seller')
        form.lines[0].menu_item_id = 7
        form.title_en = 'left over'
        const p = payloadFrom(form)
        expect(p.lines).toEqual([{ role: 'item', menu_item_id: 7, quantity: 1 }])
        expect(p).not.toHaveProperty('title_en')
        expect(p).not.toHaveProperty('price')
    })

    it('sends dates as typed, never shifted to this device\'s timezone', () => {
        const p = payloadFrom({ ...newForm('deal'), starts_at: '2027-01-05T09:00' })
        expect(p.starts_at).toBe('2027-01-05T09:00')
        expect(p.ends_at).toBeNull()
    })

    it('groups buy before get, and finds a line\'s error by its sent position', () => {
        const form = newForm('deal')
        const extraBuy = { ...newLine('buy'), typed: true, name_en: 'Tea' }
        form.lines.push(extraBuy) // added after the "get" line on screen
        expect(payloadFrom(form).lines.map((l) => l.role)).toEqual(['buy', 'buy', 'get'])
        expect(lineErrors({ 'lines.1.name_ar': ['needed'] }, form)).toEqual({ [extraBuy.key]: 'needed' })
    })

    it('keeps an error on its own line when another line is added', () => {
        const form = newForm('deal')
        const get = linesOf(form, 'get')[0]
        const found = lineErrors({ 'lines.1.name_ar': ['needed'] }, form)
        form.lines.push(newLine('buy'))
        expect(found[get.key]).toBe('needed')
        expect(Object.keys(found)).toHaveLength(1)
    })

    it('tells a removed item from one that is only unavailable', () => {
        const line = { name_en: 'Cake', is_available: false, is_deleted: false }
        expect(hasGoneItem({ lines: [line] })).toBe(false)
        expect(hasGoneItem({ lines: [{ ...line, is_deleted: true }] })).toBe(true)
        expect(hasGoneItem({ lines: [{ ...line, name_en: null }] })).toBe(true)
    })

    it('loads a saved card back to the same request', () => {
        const card = {
            type: 'combo', price: '90.00', is_active: true, starts_at: null, ends_at: '2027-01-07T18:00',
            title_ar: 'صباح', title_en: 'Morning', text_ar: null, text_en: null, benefit_ar: null, benefit_en: null, image_url: null,
            lines: [
                { role: 'item', menu_item_id: 3, name_en: 'Latte', quantity: 2, is_deleted: false },
                { role: 'item', menu_item_id: null, name_ar: 'كيك', name_en: null, quantity: 1, is_deleted: false },
            ],
        }
        const p = payloadFrom(formFromCard(card))
        expect(p.price).toBe('90.00')
        expect(p.ends_at).toBe('2027-01-07T18:00')
        expect(p.lines).toEqual([
            { role: 'item', menu_item_id: 3, quantity: 2 },
            { role: 'item', menu_item_id: null, name_ar: 'كيك', name_en: null, quantity: 1 },
        ])
    })

    it('empties a line whose item was deleted, and keeps its name to show', () => {
        const form = formFromCard({ type: 'best_seller', lines: [{ role: 'item', menu_item_id: 9, name_en: 'Old', quantity: 1, is_deleted: true }] })
        expect(form.lines[0].menu_item_id).toBeNull()
        expect(form.lines[0].gone.name_en).toBe('Old')
    })

    it('shows a text kept only in a switched-off language, because guests see it', () => {
        const card = { type: 'deal', benefit_ar: null, benefit_en: 'Half price', text_ar: 'مرة', text_en: 'Once', lines: [] }
        expect(formFromCard(card, ['ar'])).toMatchObject({ benefit_ar: 'Half price', text_ar: 'مرة' })
        expect(formFromCard(card, ['ar', 'en']).benefit_ar).toBe('')
    })

    it('warns that the popup is off only when a card would otherwise show', () => {
        const live = { status: 'live' }
        expect(hiddenBySwitch({ enabled: false, cards: [{ status: 'off' }, live] })).toBe(true)
        expect(hiddenBySwitch({ enabled: true, cards: [live] })).toBe(false)
        expect(hiddenBySwitch({ enabled: false, cards: [] })).toBe(false)
        expect(hiddenBySwitch({ enabled: false, cards: ['off', 'scheduled', 'ended', 'item_unavailable'].map((status) => ({ status })) })).toBe(false)
        expect(hiddenBySwitch(null)).toBe(false)
    })

    it('moves a card and numbers the whole list', () => {
        const cards = [{ id: 5 }, { id: 6 }, { id: 7 }]
        expect(movedOrder(cards, 2, -1).map((o) => o.id)).toEqual([5, 7, 6])
        expect(movedOrder(cards, 0, 1)).toEqual([{ id: 6, display_order: 0 }, { id: 5, display_order: 1 }, { id: 7, display_order: 2 }])
    })
})
