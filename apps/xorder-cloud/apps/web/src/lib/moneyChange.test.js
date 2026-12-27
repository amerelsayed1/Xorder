import { describe, expect, it } from 'vitest'
import { listAfter, sampleTotal, tillGroups } from './moneyChange.js'

const vat = (mode, extra = {}) => ({ id: 1, name: 'VAT', rate_bp: 1400, mode, applies_to: null, ...extra })
const service = { id: 7, name: 'Service', kind: 'percent', rate_bp: 1200, taxable: true, applies_to: { order_types: ['dine_in'] } }

describe('sampleTotal', () => {
    it('adds exclusive VAT and leaves inclusive VAT inside the price', () => {
        expect(sampleTotal({ taxes: [vat('exclusive')], base: 10000 })).toBe(11400)
        expect(sampleTotal({ taxes: [vat('inclusive')], base: 10000 })).toBe(10000)
    })

    it('taxes a taxable service charge, as the platform does', () => {
        // 100.00 + service 12.00, VAT 14% on 112.00 = 15.68 → 127.68
        expect(sampleTotal({ taxes: [vat('exclusive')], charges: [service], base: 10000 })).toBe(12768)
        // Table 10, 2026-12-27: 1,460.00 + 175.20 service, VAT inside → 1,635.20
        expect(sampleTotal({ taxes: [vat('inclusive')], charges: [service], base: 146000 })).toBe(163520)
    })

    it('rounds half-up, once per rule', () => {
        expect(sampleTotal({ taxes: [vat('exclusive', { rate_bp: 1250 })], base: 1004 })).toBe(1130) // 125.5 → 126
    })

    it('leaves out a rule that does not apply to every dine-in dish', () => {
        const takeawayOnly = vat('exclusive', { applies_to: { order_types: ['takeaway'] } })
        const oneBranch = vat('exclusive', { applies_to: { branch_ids: [3] } })
        const oneCategory = vat('exclusive', { applies_to: { category_ids: [9] } })
        expect(sampleTotal({ taxes: [takeawayOnly, oneBranch, oneCategory], base: 10000 })).toBe(10000)
    })

    it('adds a fixed charge as it is', () => {
        expect(sampleTotal({ charges: [{ kind: 'fixed', amount_minor: 500, taxable: false }], base: 10000 })).toBe(10500)
    })
})

describe('listAfter', () => {
    const list = [vat('exclusive'), { ...vat('exclusive'), id: 2, name: 'City' }]

    it('replaces an edited row, adds a new one and drops a deleted one', () => {
        expect(listAfter(list, { id: 1, mode: 'inclusive' })[0].mode).toBe('inclusive')
        expect(listAfter(list, { name: 'New', rate_bp: 100, mode: 'exclusive' })).toHaveLength(3)
        expect(listAfter(list, { id: 2 }, { remove: true }).map((x) => x.id)).toEqual([1])
    })
})

describe('tillGroups', () => {
    const tills = [
        { id: 1, name: 'Till 1', shift_open: true, reason: null },
        { id: 2, name: 'Till 2', shift_open: true, reason: 'older_settings' },
        { id: 3, name: 'Till 3', shift_open: false, reason: null },
        { id: 4, name: 'Old', shift_open: true, reason: 'not_reporting' },
    ]

    it('names open shifts, older builds and the tills still behind', () => {
        const g = tillGroups(tills)
        expect(g.open.map((x) => x.id)).toEqual([1, 2])
        expect(g.older.map((x) => x.id)).toEqual([4])
        expect(g.behind.map((x) => x.id)).toEqual([2])
    })

    it('is empty with no tills', () => {
        expect(tillGroups()).toEqual({ open: [], older: [], behind: [] })
    })
})
