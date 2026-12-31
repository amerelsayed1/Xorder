import { ref, onMounted, onBeforeUnmount } from 'vue'

// Guest paging per till (docs/features/guest-paging-per-terminal): the page behind
// one till's own counter QR. It lists that till's paid orders of the last few
// minutes, newest first; the client taps theirs and the phone moves to its
// order-number page (/menu/o/{token}). No account, nothing stored.
const BASE = import.meta.env.VITE_API_URL || ''
const NET_RETRY_MS = 3000
// A sale can still be on its way to the cloud: look again for about a minute.
const EMPTY_RETRY_MS = 5000
const EMPTY_RETRIES = 12

// Same rule as the menu and the type-your-number page: the subdomain names the
// restaurant; on a bare host (localhost / IP) ?r=<slug> does.
function restaurantSlug() {
    const sub = window.location.hostname.split('.')[0]
    const bareHost = sub === 'localhost' || /^\d+$/.test(sub)
    return (bareHost && new URLSearchParams(window.location.search).get('r')) || sub
}

export function useTillPager(token) {
    const base = `${BASE}/api/public/restaurants/${restaurantSlug()}/pager/${token}`
    const headers = { Accept: 'application/json' }

    // loading | ready | found (redirecting) | inactive | unavailable
    const phase = ref('loading')
    const restaurant = ref(null)
    const tillName = ref('')
    const orders = ref([])
    // '' | gone | busy | error
    const problem = ref('')
    const busy = ref(false)
    const checking = ref(false)
    const stale = ref(false)

    let timer = null
    let emptyLeft = EMPTY_RETRIES
    let stopped = false

    async function load({ auto = false } = {}) {
        clearTimeout(timer)
        if (!auto) emptyLeft = EMPTY_RETRIES
        checking.value = true
        try {
            const res = await fetch(base, { headers, cache: 'no-store' })
            if (res.status === 404) { phase.value = 'inactive'; return }
            if (res.status === 403) { phase.value = 'unavailable'; return }
            if (!res.ok) throw new Error(`http ${res.status}`)
            const data = (await res.json()).data
            restaurant.value = data.restaurant
            tillName.value = data.terminal?.name || ''
            orders.value = data.orders || []
            stale.value = false
            phase.value = 'ready'
            if (orders.value.length === 0 && emptyLeft-- > 0 && !stopped) {
                timer = setTimeout(() => load({ auto: true }), EMPTY_RETRY_MS)
            }
        } catch {
            stale.value = true
            if (!stopped) timer = setTimeout(() => load({ auto: true }), NET_RETRY_MS)
        } finally {
            checking.value = false
        }
    }

    async function choose(orderId) {
        if (busy.value) return
        busy.value = true
        problem.value = ''
        try {
            const res = await fetch(`${base}/confirm`, {
                method: 'POST',
                headers: { ...headers, 'Content-Type': 'application/json' },
                body: JSON.stringify({ order_id: orderId }),
                cache: 'no-store',
            })
            const body = await res.json().catch(() => null)
            if (res.ok && body?.data?.tracking_token) {
                phase.value = 'found'
                stopped = true
                clearTimeout(timer)
                window.location.replace(`/menu/o/${body.data.tracking_token}`)
                return
            }
            if (res.status === 404) {
                // Fell out of the window, or the till's QR was revoked meanwhile.
                problem.value = 'gone'
                await load()
            } else if (res.status === 429) {
                problem.value = 'busy'
            } else if (res.status === 403) {
                phase.value = 'unavailable'
            } else {
                problem.value = 'error'
            }
        } catch {
            problem.value = 'error'
        } finally {
            busy.value = false
        }
    }

    onMounted(() => load())
    onBeforeUnmount(() => {
        stopped = true
        clearTimeout(timer)
    })

    return { phase, restaurant, tillName, orders, problem, busy, checking, stale, load, choose }
}
