import { ref } from 'vue'

// An unanswered basket keeps its id this long. Past it, the same dishes are
// more likely a new order than another try at the old one.
const KEEP_MS = 30 * 60 * 1000

function newKey() {
    if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID()
    // randomUUID needs https; a menu opened over plain http does not have it.
    const b = globalThis.crypto.getRandomValues(new Uint8Array(16))
    b[6] = (b[6] & 0x0f) | 0x40
    b[8] = (b[8] & 0x3f) | 0x80
    const hex = [...b].map((n) => n.toString(16).padStart(2, '0')).join('')
    return hex.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5')
}

/**
 * Sends a basket and says only what is known (XORD-155, XORD-156):
 *
 *   sending   asked, no answer yet
 *   placed    the restaurant has it
 *   refused   the server said no; nothing was ordered
 *   already   an earlier try did arrive, and the basket was changed after it
 *   unknown   no answer: it may or may not have arrived
 *
 * Every try of a basket carries the same key until the server confirms it, so
 * trying again can never order twice. The key is stored, because a diner whose
 * page hangs reloads it.
 */
export function useOrderSubmission(slug, post) {
    const storageKey = `xorder-order-key:${slug}`
    const state = ref('idle')
    const message = ref('')
    let memory = null

    function keep(value) {
        memory = value
        try {
            if (value) localStorage.setItem(storageKey, JSON.stringify(value))
            else localStorage.removeItem(storageKey)
        } catch {
            /* private mode: the key lives as long as the page */
        }
    }

    function currentKey() {
        let saved = memory
        try {
            saved = JSON.parse(localStorage.getItem(storageKey)) || memory
        } catch {
            /* unreadable: use the one in memory, if any */
        }
        const age = Date.now() - saved?.at
        const key = saved?.key && age >= 0 && age < KEEP_MS ? saved.key : newKey()
        keep({ key, at: Date.now() })
        return key
    }

    /** Resolves to the server's order when it is recorded, else to null. */
    async function send(payload) {
        if (state.value === 'sending') return null
        state.value = 'sending'
        message.value = ''
        try {
            const res = await post(slug, { ...payload, client_key: currentKey() })
            keep(null)
            state.value = 'placed'
            return res?.data || {}
        } catch (err) {
            const status = err?.response?.status || 0
            const order = err?.response?.data?.data
            if (status === 409 && order) {
                keep(null)
                state.value = 'already'
                message.value = err.response.data.message || ''
                return order
            }
            // A refusal is a clear "no". Silence or a server fault is not: the
            // order may have been saved before the answer was lost.
            const refused = status >= 400 && status < 500 && status !== 408
            state.value = refused ? 'refused' : 'unknown'
            message.value = (refused && err.response.data?.message) || ''
            return null
        }
    }

    return { state, message, send }
}
