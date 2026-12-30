// XORD-159: the Orders page keeps up with colleagues, and never undoes one.
import * as Vue from 'vue'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { component, flush, start } from '../mountPage.testing.js'

const order = (id, status, more = {}) => ({ id, code: `ORD-${id}`, status, items: [], total: '50.00', currency: 'EGP', created_at: '2026-12-29T10:00:00Z', ...more })
const answer = (rows, meta = {}) => ({ data: { data: rows, meta: { current_page: 1, last_page: 1, total: rows.length, ...meta }, summary: { counts: {}, metrics: {} } } })
const later = () => { let ok, no; const p = new Promise((a, b) => { ok = a; no = b }); return { p, ok, no } }

let tick, alert, list, patch, whileAsked
async function open() {
    const page = await component('dashboard/OrdersView.vue', {
        get: (url, opts) => list(opts?.params || {}),
        put: (...a) => patch(...a),
        extra: {
            'vue-router': { useRoute: () => ({ query: {} }), useRouter: () => ({ push() {} }) },
            '../../stores/realtime.js': { useRealtime: () => ({ onTick: (fn) => { tick = fn; return () => {} } }) },
            '../../lib/minLoading.js': { withMinDuration: (p) => p },
            '@xorder/ui/alert.js': { alert },
            '@xorder/ui/toast.js': { toast() {} },
            '@xorder/ui/confirm.js': { confirmWithInput: async () => { await whileAsked?.(); return 'late' } },
        },
    })
    const el = start(page)
    await flush()
    const button = (text) => [...el.querySelectorAll('button')].find((b) => (b.getAttribute('aria-label') || b.textContent).trim().startsWith(text))
    return {
        el, button,
        rows: () => [...el.querySelectorAll('tr.orders-row')].map((r) => `${r.querySelector('.c-code bdi').textContent} ${r.querySelector('.c-status .badge').textContent}`),
        foot: () => el.querySelector('.orders-foot').textContent,
        poll: async () => { tick(); await flush() },
    }
}

beforeEach(() => { whileAsked = null; alert = vi.fn(); patch = vi.fn(async () => ({ data: { data: order(1, 'COMPLETED') } })) })
afterEach(() => { document.body.innerHTML = '' })

describe('XORD-159: the Orders page and a colleague', () => {
    it('shows what a colleague did, and takes the buttons away', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        expect(page.button('orders.complete')).toBeTruthy()
        list = async () => answer([order(2, 'NEW'), order(1, 'CANCELLED')])
        await page.poll()
        expect(page.rows()).toEqual(['ORD-2 orders.status.NEW', 'ORD-1 orders.status.CANCELLED'])
        expect(page.el.querySelectorAll('tr.order-row-new')).toHaveLength(1)

        list = async () => answer([order(2, 'NEW')])
        await page.poll()
        expect(page.rows()).toEqual(['ORD-2 orders.status.NEW'])
    })

    it('tells the server what it was showing, and when refused says who was first and reads again', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        patch = vi.fn(async () => { throw { response: { status: 409, data: { message: 'Mona already changed this order.' } } } })
        list = async () => answer([order(1, 'CANCELLED')])
        page.button('orders.complete').click()
        await flush()
        expect(patch).toHaveBeenCalledWith('api/dashboard/orders/1/status', { status: 'COMPLETED', expected_status: 'NEW' })
        expect(alert).toHaveBeenCalledWith('Mona already changed this order.')
        expect(page.rows()).toEqual(['ORD-1 orders.status.CANCELLED'])
    })

    it('sends the status seen when Cancel was pressed, not one that arrived behind the question', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        whileAsked = async () => {
            list = async () => answer([order(1, 'COMPLETED')])
            await page.poll()
            expect(page.rows()).toEqual(['ORD-1 orders.status.COMPLETED'])
        }
        page.button('orders.cancel_order').click()
        await flush()
        expect(patch).toHaveBeenCalledWith('api/dashboard/orders/1/status', { status: 'CANCELLED', expected_status: 'NEW', reason: 'late' })
    })

    it('ignores a slow answer to the filter before', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        const slow = later()
        list = (p) => (p.status === 'NEW' ? slow.p : Promise.resolve(answer([order(2, 'COMPLETED')])))
        page.button('orders.status.NEW').click()
        await flush()
        page.button('orders.status.COMPLETED').click()
        await flush()
        slow.ok(answer([order(1, 'NEW')]))
        await flush()
        expect(page.rows()).toEqual(['ORD-2 orders.status.COMPLETED'])
    })

    it('a filter that cannot be loaded shows the error, not the filter before', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        list = () => Promise.reject(new Error('offline'))
        page.button('orders.status.COMPLETED').click()
        await flush()
        expect(page.rows()).toEqual([])
        expect(page.el.querySelector('[data-stub=ErrorState]')).not.toBe(null)
    })

    it('ignores a refresh that was read before the status change', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        const slow = later()
        list = () => slow.p
        tick()
        list = async () => answer([order(1, 'COMPLETED')])
        page.button('orders.complete').click()
        await flush()
        slow.ok(answer([order(1, 'NEW')]))
        await flush()
        expect(page.rows()).toEqual(['ORD-1 orders.status.COMPLETED'])
    })

    it('says so when it cannot refresh, keeps the rows, and recovers', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        list = () => Promise.reject(new Error('offline'))
        await page.poll()
        expect(page.foot()).toContain('orders.not_updated_since')
        expect(page.rows()).toHaveLength(1)
        list = async () => answer([order(1, 'COMPLETED')])
        await page.poll()
        expect(page.foot()).toContain('orders.updated_at')
        expect(page.rows()).toEqual(['ORD-1 orders.status.COMPLETED'])
    })

    it('comes back by itself after a first load that failed, but not from a plan refusal', async () => {
        list = () => Promise.reject(new Error('offline'))
        const page = await open()
        expect(page.el.querySelector('[data-stub=ErrorState]')).not.toBe(null)
        list = async () => answer([order(1, 'NEW')])
        await page.poll()
        expect(page.rows()).toHaveLength(1)
        expect(page.el.querySelectorAll('tr.order-row-new')).toHaveLength(0)

        list = vi.fn(() => Promise.reject({ response: { status: 403 } }))
        await page.poll()
        await page.poll()
        expect(list).toHaveBeenCalledOnce()
        expect(page.el.textContent).toContain('orders.not_in_plan')
    })

    it('keeps the rows when Refresh is pressed offline', async () => {
        list = async () => answer([order(1, 'NEW')])
        const page = await open()
        list = () => Promise.reject(new Error('offline'))
        page.button('orders.refresh').click()
        await flush()
        expect(page.rows()).toHaveLength(1)
        expect(page.foot()).toContain('orders.not_updated_since')
    })

    it('a later page follows the server too, and is left when it empties', async () => {
        list = async ({ page }) => answer(page === 2 ? [order(5, 'NEW'), order(4, 'NEW')] : [order(9, 'NEW')], { current_page: page, last_page: 2 })
        const page = await open()
        page.button('common.next').click()
        await flush()
        list = async () => answer([order(6, 'NEW'), order(5, 'CANCELLED')], { current_page: 2, last_page: 2 })
        await page.poll()
        expect(page.rows()).toEqual(['ORD-6 orders.status.NEW', 'ORD-5 orders.status.CANCELLED'])
        expect(page.el.querySelectorAll('tr.order-row-new')).toHaveLength(0)

        list = async ({ page }) => answer(page === 1 ? [order(9, 'NEW')] : [], { current_page: page, last_page: 1 })
        await page.poll()
        expect(page.rows()).toEqual(['ORD-9 orders.status.NEW'])
    })
})
