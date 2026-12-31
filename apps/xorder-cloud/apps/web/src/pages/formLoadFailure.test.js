// H-11: when its record cannot be loaded, an edit form must not appear. The old
// pages opened it blank with Save active, and that Save writes over what is
// stored. The forms are really mounted: compiled here, with children stubbed
// (vitest.config.js has no Vue plugin).
import * as Vue from 'vue'
import * as VueRouter from 'vue-router'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { box, component, flush, start } from './mountPage.testing.js'

async function mount(file, { get, id = '7', readOnly = false }) {
    const put = vi.fn(async () => ({ data: {} }))
    const router = { useRoute: () => ({ params: id ? { id } : {}, query: {} }), useRouter: () => ({ push() {}, replace() {} }), RouterLink: box('RouterLink') }
    const el = start(await component(file, { get, put, readOnly, extra: { 'vue-router': router } }))
    await flush()
    return { el, put, saves: () => [...el.querySelectorAll('button[type=submit]')].filter((b) => !b.disabled), error: () => el.querySelector('[data-stub=ErrorState]') }
}

afterEach(() => { document.body.innerHTML = '' })
const refuse = () => Promise.reject(new Error('offline'))

const FORMS = ['admin/UserForm.vue', 'admin/PlanForm.vue', 'admin/RestaurantForm.vue',
    'dashboard/ItemForm.vue', 'dashboard/StaffForm.vue', 'dashboard/RoleForm.vue', 'dashboard/BranchForm.vue']

describe('an edit form whose record did not load', () => {
    it.each(FORMS)('%s shows the error, no form and no Save', async (file) => {
        const page = await mount(file, { get: refuse })
        expect(page.error()).not.toBe(null)
        expect(page.el.querySelector('form')).toBe(null)
        expect(page.saves()).toEqual([])
        expect(page.put).not.toHaveBeenCalled()
    })

    it('offers no Save while the record is still on its way', async () => {
        const page = await mount('admin/PlanForm.vue', { get: () => new Promise(() => {}) })
        expect(page.saves()).toEqual([])
        expect(page.error()).toBe(null)
    })

    it('opens filled in after a retry that works', async () => {
        const get = vi.fn().mockImplementationOnce(refuse).mockResolvedValue({ data: { data: { name: 'Mona', username: 'mona', email: 'mona@example.test', role: 'SALES', status: 'ACTIVE' } } })
        const page = await mount('admin/UserForm.vue', { get })
        page.error().click()
        await flush()
        expect(page.error()).toBe(null)
        expect(page.el.querySelector('form input').value).toBe('Mona')
        expect(page.saves()).toHaveLength(1)
    })
})

describe('H-18: an expired restaurant', () => {
    const get = async (url) => ({ data: { data: url.includes('lookups') ? { branches: [], suppliers: [], units: [], stock_items: [], exponent: 2, currency: 'EGP' } : [] } })
    it.each(['dashboard/StaffForm.vue', 'dashboard/RoleForm.vue', 'dashboard/purchasing/PurchaseOrderForm.vue',
        'dashboard/purchasing/SupplierInvoiceForm.vue', 'dashboard/purchasing/SupplierPaymentForm.vue'])('%s has no active Save', async (file) => {
        const page = await mount(file, { get, id: null, readOnly: true })
        await vi.waitFor(() => expect(page.el.querySelector('form')).not.toBe(null))
        expect(page.saves()).toEqual([])
    })
})

describe('from one record straight to another', () => {
    const layout = (file) => component(file, { extra: {
        'vue-router': VueRouter,
        'primevue/button': { default: box('Button') },
        'primevue/avatar': { default: box('Avatar') },
        './i18n': { setLocale() {} },
        './settings.config.js': { buildSettingsNav: () => [] },
    } })
    const sakai = async () => {
        const Layout = await layout('../../../../packages/ui/src/SakaiLayout.vue')
        return { render: () => Vue.h(Layout, { title: 'T', role: 'r', nav: [] }) }
    }
    async function visit(children, first) {
        const router = VueRouter.createRouter({ history: VueRouter.createMemoryHistory(), routes: [{ path: '/admin', component: await sakai(), children }] })
        await router.push(first)
        const el = start({ render: () => Vue.h(VueRouter.RouterView) }, router)
        await flush()
        return { router, el, go: async (to) => { await router.push(to); await flush() } }
    }
    const counted = (name) => {
        const made = vi.fn()
        return { made, page: { setup() { made(); return () => Vue.h('i', { 'data-page': name }) } } }
    }

    it('item 1 to item 2 shows item 2, and Save sends item 2 to item 2', async () => {
        const item = (id) => ({ id, name_en: `Dish ${id}`, name_ar: `Dish ${id}`, category_id: 1, price: id * 10, option_groups: [] })
        const get = async (url) => {
            const id = url.match(/items\/(\d+)$/)?.[1]
            return { data: { data: id ? item(Number(id)) : [{ id: 1, name_en: 'Cat', name_ar: 'Cat' }] } }
        }
        const put = vi.fn(async () => ({ data: {} }))
        const Form = await component('dashboard/ItemForm.vue', { get, put, extra: { 'vue-router': VueRouter } })
        const { el, go } = await visit([{ path: 'items/:id/edit', component: Form }, { path: 'items', name: 'dashboard.items', component: box('list') }, { path: 'extras', name: 'dashboard.extras', component: box('extras') }], '/admin/items/1/edit')
        const shown = () => [...el.querySelectorAll('form input')].map((i) => i.value)
        expect(shown()).toContain('10') // the price; names sit in a stubbed field

        await go('/admin/items/2/edit')
        expect(shown()).toContain('20')
        expect(shown()).not.toContain('10')
        el.querySelector('form').dispatchEvent(new Event('submit', { cancelable: true }))
        await flush()
        expect(put).toHaveBeenCalledTimes(1)
        expect(put.mock.calls[0][0]).toBe('api/dashboard/items/2')
        expect(JSON.stringify(put.mock.calls[0][1])).toContain('Dish 2')
        expect(JSON.stringify(put.mock.calls[0][1])).not.toContain('Dish 1')
    })

    it('a filter, tab or page number in the address does not reload the page', async () => {
        const list = counted('list')
        const { el, go } = await visit([{ path: 'orders', component: list.page }], '/admin/orders')
        await go('/admin/orders?page=2&tab=new')
        expect(el.querySelector('[data-page=list]')).not.toBe(null)
        expect(list.made).toHaveBeenCalledTimes(1)
    })

    it.each(['SettingsLayout', 'TeamLayout'])('%s stays while the record inside it changes', async (name) => {
        const Shell = await layout(`dashboard/settings/${name}.vue`)
        const shellMade = vi.fn()
        const shell = { setup() { shellMade(); return () => Vue.h(Shell) } }
        const form = counted('form'), other = counted('other')
        const { el, go } = await visit([{ path: 'shell', component: shell, children: [
            { path: 'things/create', component: form.page }, { path: 'things/:id/edit', component: form.page }, { path: 'other', component: other.page },
        ] }], '/admin/shell/other')
        await go('/admin/shell/things/create')
        await go('/admin/shell/things/1/edit')
        await go('/admin/shell/things/2/edit')
        expect(el.querySelector('[data-page=form]')).not.toBe(null)
        expect(form.made).toHaveBeenCalledTimes(3)
        expect(shellMade).toHaveBeenCalledTimes(1)
    })
})

// H-26: the renewal window used to stay open and say nothing.
describe('a licence renewal that fails', () => {
    const renew = async (refusal) => {
        const said = vi.fn()
        const licence = { id: 7, state: 'active', status: 'ACTIVE', edition: 'cloud', features: [], modes: ['cloud'], terminals: [], fingerprints: [], history: [], issued_at: '2026-01-01', expires_at: '2027-01-01' }
        const get = vi.fn(async (url) => ({ data: { data: url.includes('licences') ? licence : [], claims: {} } }))
        const router = { useRoute: () => ({ params: { id: '7' }, query: {} }), useRouter: () => ({ push() {}, replace() {} }), RouterLink: box('RouterLink') }
        const el = start(await component('admin/pos/LicenceDetails.vue', {
            get, put: vi.fn(async () => { throw refusal }),
            extra: { 'vue-router': router, '@xorder/ui/alert.js': { alert: said }, '@xorder/ui/confirm.js': { confirm: async () => true } },
        }))
        await flush()
        await new Promise((r) => setTimeout(r, 700)) // the skeleton's minimum time
        el.querySelector('.actions .btn-accent').click() // Renew
        await flush()
        el.querySelector('form').dispatchEvent(new Event('submit', { cancelable: true }))
        await flush()
        return said
    }

    it('says so when the server gives no field to fix', async () => {
        expect((await renew({ response: { status: 500, data: {} } })).mock.calls).toEqual([['common.error']])
    })

    it('leaves a field error to its field', async () => {
        expect(await renew({ response: { status: 422, data: { errors: { expires_at: ['x'] } } } })).not.toHaveBeenCalled()
    })
})
