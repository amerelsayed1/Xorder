import { describe, expect, it } from 'vitest'
import { buildDashboardNav } from './nav.config.js'

// dashboard-pos-orders: till sales and waiter orders have their own page, so the
// Orders entry follows online ordering and POS orders follows the POS plan.
const keys = (opts) => buildDashboardNav(opts).flatMap((n) => (n.children ? n.children.map((c) => c.key) : [n.key]))

describe('orders entries in the dashboard menu', () => {
    it('gives a POS-only plan POS orders and no always-empty Orders page', () => {
        const k = keys({ features: ['pos'] })
        expect(k).toContain('pos-orders')
        expect(k).not.toContain('orders')
    })
    it('gives an online-ordering plan Orders and no POS orders', () => {
        for (const feature of ['system_ordering', 'whatsapp_ordering']) {
            const k = keys({ features: [feature] })
            expect(k).toContain('orders')
            expect(k).not.toContain('pos-orders')
        }
    })
    it('gives a plan with both one entry each', () => {
        const k = keys({ features: ['pos', 'system_ordering'] })
        expect(k).toContain('orders')
        expect(k).toContain('pos-orders')
    })
    it('needs orders.view for both', () => {
        const k = keys({ features: ['pos', 'system_ordering'], can: (cap) => cap !== 'orders.view' })
        expect(k).not.toContain('orders')
        expect(k).not.toContain('pos-orders')
    })
})

describe('orders section in the dashboard menu', () => {
    const section = (opts) => buildDashboardNav(opts).find((n) => n.key === 'orders-group')
    const all = ['pos', 'system_ordering', 'table_management']

    it('holds online orders, POS orders and tables', () => {
        const s = section({ features: all, badges: { orders: 3 } })
        expect(s.section).toBe(true)
        expect(s.children.map((c) => c.key)).toEqual(['orders', 'pos-orders', 'tables'])
        expect(s.children[0].badge).toBe(3)
    })
    it('lists only what the plan includes', () => {
        expect(section({ features: ['pos'] }).children.map((c) => c.key)).toEqual(['pos-orders'])
    })
    it('disappears when nothing in it is available', () => {
        expect(section({ features: [] })).toBeUndefined()
        expect(section({ features: all, can: () => false })).toBeUndefined()
    })
    it('keeps the dashboard home as a plain link above the sections', () => {
        const [first] = buildDashboardNav({ features: all })
        expect(first.key).toBe('home')
        expect(first.children).toBeUndefined()
    })
})

describe('menu popup in the dashboard menu', () => {
    const menu = (opts) => buildDashboardNav(opts).find((n) => n.key === 'menu')

    it('sits in the Menu section on every plan', () => {
        expect(menu({ features: [] }).children.map((c) => c.key)).toEqual(['items', 'categories', 'extras', 'menu-popup'])
    })
    it('needs the right to see the menu', () => {
        expect(menu({ features: [], can: (c) => c !== 'menu.view' })).toBeUndefined()
    })
})
