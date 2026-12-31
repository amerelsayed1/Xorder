// A save sends back the ids the item was loaded with: a till and an open guest
// cart name a size by its id, so a save must not give the sizes new ones.
import { afterEach, expect, it, vi } from 'vitest'
import { box, component, flush, start } from './mountPage.testing.js'

afterEach(() => { document.body.innerHTML = '' })

async function open(groups) {
    const item = { id: 14, name_en: 'Kofta', name_ar: 'كفتة', category_id: 1, price: '260.00', is_available: true, option_groups: groups }
    const get = async (url) => ({ data: { data: url.endsWith('items/14') ? item : url.endsWith('categories') ? [{ id: 1, name_en: 'Grill', name_ar: 'مشويات' }] : [] } })
    const put = vi.fn(async () => ({ data: {} }))
    const router = { useRoute: () => ({ params: { id: '14' }, query: {} }), useRouter: () => ({ push() {}, replace() {} }), RouterLink: box('RouterLink') }
    const el = start(await component('dashboard/ItemForm.vue', { get, put, extra: { 'vue-router': router } }))
    await flush()
    return { el, save: async () => {
        el.querySelector('form').dispatchEvent(new Event('submit', { cancelable: true }))
        await flush()
        return put.mock.calls[0][1]
    } }
}

const size = (id, name_en, price, is_available = true) => ({ id, name_en, name_ar: '', price, discounted_price: null, is_available })
const sizes = (...options) => [{ id: 3, is_global: false, name_en: 'Size', name_ar: 'الوزن', is_required: true, is_variant: true, max_select: 1, options }]

it('sends every size and its group with the id it was loaded with', async () => {
    const page = await open(sizes(size(8, 'Quarter', '260.00'), size(9, 'Half', '500.00')))
    const [group] = (await page.save()).option_groups
    expect(group.id).toBe(3)
    expect(group.options.map((o) => [o.id, o.name_en, o.price])).toEqual([[8, 'Quarter', 260], [9, 'Half', 500]])
})

it('sends a size added in the form without an id', async () => {
    const page = await open(sizes(size(8, 'Quarter', '260.00')))
    ;[...page.el.querySelectorAll('.grp button')].find((b) => b.textContent.includes('item.add_option')).click()
    await flush()
    const [group] = (await page.save()).option_groups
    expect(group.options.map((o) => o.id)).toEqual([8, undefined])
})

it('shows the price of the first size on sale, as the server stores it', async () => {
    const page = await open(sizes(size(8, 'Quarter', '260.00', false), size(9, 'Half', '500.00')))
    expect((await page.save()).price).toBe('500.00')
})
