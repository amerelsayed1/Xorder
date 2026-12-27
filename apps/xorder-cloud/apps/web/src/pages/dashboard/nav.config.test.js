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
