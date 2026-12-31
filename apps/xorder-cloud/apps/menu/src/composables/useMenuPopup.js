import { ref, watch } from 'vue'
import { fetchMenuPopup } from '../api.js'

/**
 * May the popup open now? It waits for the menu to be on screen, for the review
 * invite to have had its turn, and for whatever window the diner opened first;
 * and it opens once per page load (menu-offers-dialog BR-2, BR-5, BR-6, BR-7).
 */
export function mayOpen({ shown, cards, view, reviewSettled, otherOverlay }) {
    return !shown && cards.length > 0 && view === 'menu' && reviewSettled && !otherOverlay
}

/**
 * The popup of best sellers, deals and combos shown when the menu opens. View
 * only. It is a bonus on top of the menu, so any failure means no popup and no
 * message: `loadComponent` is awaited too, because opening on a chunk that never
 * arrived would lock the page behind nothing.
 */
export function useMenuPopup({ slug, payload, view, reviewSettled, otherOverlay, loadComponent }) {
    const cards = ref([])
    const isOpen = ref(false)
    let asked = false
    let shown = false

    // Asked for only once the menu itself has loaded, so it never slows it.
    watch(payload, async (loaded) => {
        if (!loaded || asked) return
        asked = true
        try {
            const live = await fetchMenuPopup(slug)
            if (!live.length) return
            await loadComponent()
            cards.value = live
        } catch {
            /* no popup */
        }
    }, { immediate: true })

    watch([cards, view, reviewSettled, otherOverlay], () => {
        if (!mayOpen({
            shown, cards: cards.value, view: view.value,
            reviewSettled: reviewSettled.value, otherOverlay: otherOverlay.value,
        })) return
        shown = true
        isOpen.value = true
    })

    return { cards, isOpen, close: () => { isOpen.value = false } }
}
