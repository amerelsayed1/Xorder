// Agent G, 2026-12-29. Asserts TODAY'S behaviour: passes while the finding exists.
// Runs the real function text cut out of the .vue file with stubs around it
// (no Vue plugin is set up in vitest.config.js, so the component is not mounted).
import { readFileSync } from 'node:fs'
import { describe, expect, it, vi } from 'vitest'

const ref = (value) => ({ value })
const cut = (file, from, to) => {
    const s = readFileSync(file, 'utf8')
    const a = s.indexOf(from)
    const b = s.indexOf(to, a)
    if (a < 0 || b < 0) throw new Error(`cannot find ${from} in ${file}`)
    return s.slice(a, b)
}
const deferred = () => { let ok, no; const p = new Promise((a, b) => { ok = a; no = b }); return { p, ok, no } }
const flush = () => new Promise((r) => setTimeout(r, 0))

function diner({ whatsapp, system, pending = false, post }) {
    const c = {
        submittingOrder: ref(false), canOrder: ref(true), editForm: {}, saveUserInfo() {}, customer: {},
        buildOrderData: () => ({}), cart: ref([{ uid: 1, kind: 'item', ref: { id: 7 }, qty: 1, price: 50 }]),
        restaurant: ref({}), cartCount: ref(1), cartTotal: ref(50), money: String, localize: () => 'Latte',
        getLineOptions: () => [], getLineOptionIds: () => [], getLineVariant: () => null, getLineExtras: () => [],
        orderTypeLabel: ref(''), lastOrderCode: ref(''), lastOrderId: ref(null), orderType: ref('pickup'),
        sessionToken: ref(''), locale: ref('en'), orderError: ref(''), usesSystem: ref(system),
        pendingOrder: ref(pending), usesWhatsapp: ref(whatsapp), postOrder: post, slug: 'cafe',
        rememberPendingReview() {}, t: (k) => k, sendToWhatsApp: vi.fn(), waDigits: ref('20'), track: vi.fn(),
        cartDrawer: ref(true), clearCart: () => { c.cart.value = [] }, orderSuccess: ref(false),
    }
    const src = cut('apps/menu/src/App.vue', 'function submitOrder(', 'function updateUserField(')
    c.submit = new Function(...Object.keys(c), `${src}; return submitOrder`)(...Object.values(c))
    return c
}

describe('G-02 diner order (App.vue submitOrder)', () => {
    it('shows success, empties the cart and counts analytics before the server answers', () => {
        const d = diner({ system: true, whatsapp: false, post: () => deferred().p })
        d.submit({ name: 'A' })
        expect([d.orderSuccess.value, d.cart.value.length, d.track.mock.calls.length]).toEqual([true, 0, 1])
        expect(d.submittingOrder.value).toBe(false) // the button is live again while the request is in flight
    })

    it('a refusal after the diner closed the dialog reopens nothing, and replaces a new basket', async () => {
        const net = deferred()
        const d = diner({ system: true, whatsapp: false, post: () => net.p })
        d.submit({})
        d.orderSuccess.value = false // Close
        d.cart.value = [{ uid: 2, ref: { id: 9 }, qty: 1, price: 10 }]
        net.no({ response: { data: { message: 'gone' } } })
        await flush()
        expect(d.orderSuccess.value).toBe(false)
        expect(d.cart.value.map((l) => l.uid)).toEqual([1])
    })

    it('a time-out invites a retry with nothing that ties it to the first try', async () => {
        const sent = []
        const d = diner({ system: true, whatsapp: false, post: (_s, b) => { sent.push(b); return Promise.reject(new Error('timeout')) } })
        d.submit({})
        await flush()
        expect(d.orderError.value).toBe('order_not_placed_hint')
        d.submit({})
        await flush()
        expect(sent).toHaveLength(2)
        expect(sent[1]).toEqual(sent[0])
        expect(Object.keys(sent[0]).filter((k) => /key|uuid|client|transaction/.test(k))).toEqual([])
    })

    it('combined mode: a refused record says nothing', async () => {
        const d = diner({ system: true, whatsapp: true, post: () => Promise.reject({ response: { data: { message: 'gone' } } }) })
        d.submit({})
        await flush()
        expect(d.sendToWhatsApp).toHaveBeenCalledOnce()
        expect([d.orderError.value, d.orderSuccess.value, d.cart.value.length]).toEqual(['', true, 0])
    })
})

function orders(get) {
    const c = {
        loading: ref(false), failed: ref(null), page: ref(1), document: { hidden: false }, api: { get },
        summary: ref(null), rows: ref([]), meta: ref(null), readAt: ref(null), newIds: ref(new Set()),
        statusFilter: ref(''), typeFilter: ref(''), query: ref(''), dateFrom: ref(''), dateTo: ref(''),
        withMinDuration: (p) => p,
    }
    const file = 'apps/web/src/pages/dashboard/OrdersView.vue'
    const src = cut(file, 'function params()', '// A range typed') + cut(file, 'async function load(', 'onMounted(')
    return Object.assign(c, new Function(...Object.keys(c), `${src}; return { load, pollNew }`)(...Object.values(c)))
}
const answer = (data) => ({ data: { data, meta: {}, summary: {} } })

describe('G-05 dashboard orders list (OrdersView.vue)', () => {
    it('polling never refreshes an order already on screen', async () => {
        const o = orders(async () => answer([{ id: 1, status: 'CANCELLED', total: '80.00' }]))
        o.rows.value = [{ id: 1, status: 'NEW', total: '50.00' }]
        await o.pollNew()
        expect(o.rows.value).toEqual([{ id: 1, status: 'NEW', total: '50.00' }])
        expect(o.readAt.value).toBe(null)
    })

    it('a slow answer to the old filter replaces the new filter\'s rows', async () => {
        const slow = deferred()
        const o = orders((_u, { params }) => (params.status === 'NEW' ? slow.p : Promise.resolve(answer([{ id: 2, status: 'COMPLETED' }]))))
        o.statusFilter.value = 'NEW'
        const first = o.load()
        o.statusFilter.value = 'COMPLETED'
        await o.load()
        slow.ok(answer([{ id: 1, status: 'NEW' }]))
        await first
        expect(o.statusFilter.value).toBe('COMPLETED')
        expect(o.rows.value.map((r) => r.status)).toEqual(['NEW'])
    })

    it('polling that fails tells nobody', async () => {
        const o = orders(() => Promise.reject(new Error('offline')))
        await o.pollNew()
        expect(o.failed.value).toBe(null)
    })
})
