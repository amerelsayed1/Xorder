import { nextTick, ref } from 'vue'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { fetchMenuPopup } from '../api.js'
import { useMenuPopup } from './useMenuPopup.js'

vi.mock('../api.js', () => ({ fetchMenuPopup: vi.fn() }))

const flush = async () => { for (let i = 0; i < 5; i++) await nextTick() }

function setup(over = {}) {
    const state = {
        slug: 'cafe', payload: ref(null), view: ref('menu'), reviewSettled: ref(true),
        otherOverlay: ref(false), loadComponent: vi.fn(async () => ({})), ...over,
    }
    return { ...state, popup: useMenuPopup(state) }
}

describe('menu popup', () => {
    beforeEach(() => {
        fetchMenuPopup.mockReset()
        fetchMenuPopup.mockResolvedValue([{ id: 1, type: 'deal' }])
    })

    it('asks only after the menu has loaded, then opens', async () => {
        const s = setup()
        await flush()
        expect(fetchMenuPopup).not.toHaveBeenCalled()
        s.payload.value = {}
        await flush()
        expect(fetchMenuPopup).toHaveBeenCalledWith('cafe')
        expect(s.popup.isOpen.value).toBe(true)
    })

    it('does not come back after it is closed, whatever the diner does next', async () => {
        const s = setup({ payload: ref({}) })
        await flush()
        s.popup.close()
        s.view.value = 'branches'
        await flush()
        s.view.value = 'menu'
        s.otherOverlay.value = true
        await flush()
        s.otherOverlay.value = false
        s.payload.value = { reloaded: true }
        await flush()
        expect(s.popup.isOpen.value).toBe(false)
        expect(fetchMenuPopup).toHaveBeenCalledTimes(1)
    })

    it('waits for the review check, and for the invite itself', async () => {
        const s = setup({ payload: ref({}), reviewSettled: ref(false) })
        await flush()
        expect(s.popup.isOpen.value).toBe(false)
        s.otherOverlay.value = true // the invite opened
        s.reviewSettled.value = true
        await flush()
        expect(s.popup.isOpen.value).toBe(false)
        s.otherOverlay.value = false
        await flush()
        expect(s.popup.isOpen.value).toBe(true)
    })

    it('waits while the diner is on the branches page', async () => {
        const s = setup({ payload: ref({}), view: ref('branches') })
        await flush()
        expect(s.popup.isOpen.value).toBe(false)
        s.view.value = 'menu'
        await flush()
        expect(s.popup.isOpen.value).toBe(true)
    })

    it('stays away when there is nothing to show', async () => {
        fetchMenuPopup.mockResolvedValue([])
        const s = setup({ payload: ref({}) })
        await flush()
        expect(s.popup.isOpen.value).toBe(false)
        expect(s.loadComponent).not.toHaveBeenCalled()
    })

    it('stays away, quietly, when the request or the code fails to load', async () => {
        fetchMenuPopup.mockRejectedValueOnce(new Error('timeout'))
        const a = setup({ payload: ref({}) })
        const b = setup({ payload: ref({}), loadComponent: vi.fn().mockRejectedValue(new Error('chunk')) })
        await flush()
        expect(a.popup.isOpen.value).toBe(false)
        expect(b.popup.isOpen.value).toBe(false)
    })
})
