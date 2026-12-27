<script setup>
// dashboard-pos-orders: till sales and waiter orders, read-only. Filters by
// day or month (the restaurant's own calendar, on the server), waiter, waiter
// shift, till shift (or "not paid yet"), till, branch and payment method.
// "View" opens the order on the Orders page's receipt sheet (?order=ID).
import { ref, computed, watch, onMounted } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import api from '@xorder/api-client/api.js'
import { currencyLabel } from '../../lib/currency.js'
import { withMinDuration } from '../../lib/minLoading.js'
import Icon from '@xorder/ui/Icon.vue'
import Skeleton from '@xorder/ui/Skeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import { alert } from '@xorder/ui/alert.js'

const { t, locale } = useI18n()
const router = useRouter()

const badgeClass = { PENDING: 'badge-indigo', NEW: 'badge-amber', COMPLETED: 'badge-green', CANCELLED: 'badge-red' }

const today = () => {
    const d = new Date()
    return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

const periodMode = ref('day') // day | month | any
const day = ref(today())
const month = ref(today().slice(0, 7))
const waiterId = ref('')
const waiterShiftId = ref('')
const shiftId = ref('')
const terminalId = ref('')
const branchId = ref('')
const tenderTypeId = ref('')
const page = ref(1)

const rows = ref([])
const meta = ref(null)
const options = ref(null)
const loading = ref(true)
const failed = ref(null) // 'plan' | 'error' | null
const exporting = ref(false)

function filters() {
    return {
        day: periodMode.value === 'day' && day.value ? day.value : undefined,
        month: periodMode.value === 'month' && month.value ? month.value : undefined,
        waiter_id: waiterId.value || undefined,
        waiter_shift_id: waiterShiftId.value || undefined,
        shift_id: shiftId.value || undefined,
        terminal_id: terminalId.value || undefined,
        branch_id: branchId.value || undefined,
        tender_type_id: tenderTypeId.value || undefined,
    }
}

const periodFilters = () => {
    const f = filters()
    return { day: f.day, month: f.month }
}

const filtersActive = computed(() => !!(waiterId.value || waiterShiftId.value || shiftId.value
    || terminalId.value || branchId.value || tenderTypeId.value))

async function load() {
    loading.value = true
    failed.value = null
    try {
        const { data } = await withMinDuration(api.get('api/dashboard/pos/orders', { params: { ...filters(), page: page.value } }))
        rows.value = data.data
        meta.value = data.meta || null
    } catch (err) {
        failed.value = err?.response?.status === 403 ? 'plan' : 'error'
    } finally {
        loading.value = false
    }
}

// The dropdowns' names and ids; shifts follow the chosen day or month.
async function loadOptions() {
    try {
        const { data } = await api.get('api/dashboard/pos/orders/filters', { params: periodFilters() })
        options.value = data.data
    } catch {
        options.value = options.value || { terminals: [], branches: [], waiters: [], tender_types: [], shifts: [], waiter_shifts: [] }
    }
}

// A new period changes which shifts exist: a shift chosen for another day no
// longer applies, so it is cleared rather than silently returning nothing.
watch([periodMode, day, month], () => {
    shiftId.value = shiftId.value === 'unpaid' ? 'unpaid' : ''
    waiterShiftId.value = ''
    page.value = 1
    loadOptions()
    load()
})
watch([waiterId, waiterShiftId, shiftId, terminalId, branchId, tenderTypeId], () => {
    page.value = 1
    load()
})

function clearFilters() {
    waiterId.value = ''
    waiterShiftId.value = ''
    shiftId.value = ''
    terminalId.value = ''
    branchId.value = ''
    tenderTypeId.value = ''
}

function goPage(n) {
    page.value = n
    load()
}

// Every matching row, not just this page. Fetched as a blob because the API
// needs the auth header a plain link can't carry.
async function exportCsv() {
    if (exporting.value) return
    exporting.value = true
    try {
        const res = await api.get('api/dashboard/pos/orders/export', { params: filters(), responseType: 'blob' })
        const name = /filename="?([^";]+)"?/.exec(res.headers?.['content-disposition'] || '')?.[1] || 'pos-orders.csv'
        const url = URL.createObjectURL(res.data)
        const a = document.createElement('a')
        a.href = url
        a.download = name
        document.body.appendChild(a)
        a.click()
        a.remove()
        setTimeout(() => URL.revokeObjectURL(url), 1000)
    } catch {
        alert(t('pos_orders.export_failed'))
    } finally {
        exporting.value = false
    }
}

const localName = (o) => (o ? (locale.value === 'ar' ? (o.name_ar || o.name_en) : (o.name_en || o.name_ar)) : '')
const fmtDateTime = (iso) => (iso
    ? new Date(iso).toLocaleString(locale.value, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })
    : '')
const shiftLabel = (s) => t('pos_orders.shift_label', { till: s.terminal_name || '—', time: fmtDateTime(s.opened_at) })
const waiterShiftLabel = (s) => t('pos_orders.waiter_shift_label', { name: s.waiter_name || '—', time: fmtDateTime(s.started_at) })
const waiterCell = (o) => o.waiter_name || (o.source === 'waiter' ? t('pos_orders.waiter_unknown') : '—')
const paymentLabel = (o) => (o.payment_methods?.length ? o.payment_methods.join(' + ') : '—')

function view(order) {
    router.push({ name: 'dashboard.orders', query: { order: order.id } })
}

onMounted(() => {
    loadOptions()
    load()
})
</script>

<template>
    <div class="space-y-5">
        <div class="flex flex-wrap items-end justify-between gap-4">
            <div class="min-w-0">
                <h1 class="page-title">{{ t('pos_orders.title') }}</h1>
                <p class="page-sub" style="color:var(--body)">{{ t('pos_orders.subtitle') }}</p>
            </div>
            <div class="flex items-center gap-2 flex-wrap">
                <button class="btn btn-ghost touch" :disabled="loading" @click="load()">
                    <Icon name="refresh" :size="16" />{{ t('orders.refresh') }}
                </button>
                <button type="button" class="btn btn-ghost touch" :disabled="exporting || failed === 'plan'" @click="exportCsv">
                    <Icon name="download" :size="16" />{{ exporting ? t('pos_orders.exporting') : t('pos_orders.export_csv') }}
                </button>
            </div>
        </div>

        <!-- Filters -->
        <section class="card filters" :aria-label="t('pos_orders.title')">
            <div class="period">
                <div class="segmented tabs" role="group" :aria-label="t('pos_orders.period')">
                    <button type="button" :class="{ active: periodMode === 'day' }" :aria-pressed="periodMode === 'day'" @click="periodMode = 'day'">{{ t('pos_orders.day') }}</button>
                    <button type="button" :class="{ active: periodMode === 'month' }" :aria-pressed="periodMode === 'month'" @click="periodMode = 'month'">{{ t('pos_orders.month') }}</button>
                    <button type="button" :class="{ active: periodMode === 'any' }" :aria-pressed="periodMode === 'any'" @click="periodMode = 'any'">{{ t('pos_orders.any_time') }}</button>
                </div>
                <input v-if="periodMode === 'day'" v-model="day" type="date" class="input period-input" :aria-label="t('pos_orders.day')" />
                <input v-else-if="periodMode === 'month'" v-model="month" type="month" class="input period-input" :aria-label="t('pos_orders.month')" />
            </div>

            <div class="filter-grid">
                <label class="filter">
                    <span>{{ t('pos_orders.shift') }}</span>
                    <select v-model="shiftId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option value="unpaid">{{ t('pos_orders.unpaid') }}</option>
                        <option v-for="s in options?.shifts || []" :key="s.id" :value="String(s.id)">{{ shiftLabel(s) }}</option>
                    </select>
                </label>
                <label class="filter">
                    <span>{{ t('pos_orders.waiter') }}</span>
                    <select v-model="waiterId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option v-for="w in options?.waiters || []" :key="w.id" :value="String(w.id)">{{ w.name }}</option>
                    </select>
                </label>
                <label class="filter">
                    <span>{{ t('pos_orders.waiter_shift') }}</span>
                    <select v-model="waiterShiftId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option v-for="s in options?.waiter_shifts || []" :key="s.id" :value="String(s.id)">{{ waiterShiftLabel(s) }}</option>
                    </select>
                </label>
                <label class="filter">
                    <span>{{ t('pos_orders.till') }}</span>
                    <select v-model="terminalId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option v-for="x in options?.terminals || []" :key="x.id" :value="String(x.id)">{{ x.name }}</option>
                    </select>
                </label>
                <label class="filter">
                    <span>{{ t('pos_orders.branch') }}</span>
                    <select v-model="branchId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option v-for="b in options?.branches || []" :key="b.id" :value="String(b.id)">{{ localName(b) }}</option>
                    </select>
                </label>
                <label class="filter">
                    <span>{{ t('pos_orders.payment') }}</span>
                    <select v-model="tenderTypeId" class="input">
                        <option value="">{{ t('pos_orders.all') }}</option>
                        <option v-for="p in options?.tender_types || []" :key="p.id" :value="String(p.id)">{{ p.name }}</option>
                    </select>
                </label>
            </div>
            <div v-if="filtersActive" class="flex justify-end">
                <button type="button" class="btn btn-ghost btn-sm" @click="clearFilters">{{ t('pos_orders.clear') }}</button>
            </div>
        </section>

        <ErrorState v-if="failed === 'error'" :message="t('pos_orders.error')" @retry="load()" />
        <div v-else-if="failed === 'plan'" class="card p-6 text-center" style="color:var(--body)">{{ t('pos_orders.plan') }}</div>

        <div v-else class="card overflow-hidden">
            <div class="overflow-x-auto">
                <table class="w-full text-sm pos-table">
                    <thead>
                        <tr class="pos-head">
                            <th class="text-start">{{ t('pos_orders.order') }}</th>
                            <th class="text-start">{{ t('pos_orders.time') }}</th>
                            <th class="text-start">{{ t('pos_orders.source') }}</th>
                            <th class="text-start">{{ t('pos_orders.till') }}</th>
                            <th class="text-start">{{ t('pos_orders.cashier') }}</th>
                            <th class="text-start">{{ t('pos_orders.waiter') }}</th>
                            <th class="text-start">{{ t('pos_orders.payment') }}</th>
                            <th class="text-start">{{ t('pos_orders.total') }}</th>
                            <th class="text-start">{{ t('pos_orders.status') }}</th>
                            <th class="text-end"><span class="sr-only">{{ t('pos_orders.view') }}</span></th>
                        </tr>
                    </thead>
                    <tbody>
                        <template v-if="loading">
                            <tr v-for="n in 6" :key="'sk' + n" class="pos-row">
                                <td v-for="c in 10" :key="c"><Skeleton h="16px" w="80%" /></td>
                            </tr>
                        </template>
                        <template v-else-if="rows.length">
                            <tr v-for="o in rows" :key="o.id" class="pos-row">
                                <td class="whitespace-nowrap">
                                    <div class="cell-code">{{ o.invoice_number || o.code }}</div>
                                    <div class="cell-sub">{{ [localName(o.branch), o.table_label].filter(Boolean).join(' · ') }}</div>
                                </td>
                                <td class="whitespace-nowrap tabular">{{ fmtDateTime(o.created_at) }}</td>
                                <td class="whitespace-nowrap">{{ t('order_source.' + o.source) }}</td>
                                <td class="whitespace-nowrap">{{ o.terminal?.name || '—' }}</td>
                                <td class="whitespace-nowrap">{{ o.cashier_name || '—' }}</td>
                                <td class="whitespace-nowrap">{{ waiterCell(o) }}</td>
                                <td>
                                    <div>{{ paymentLabel(o) }}</div>
                                    <div class="cell-sub">{{ t('pos_orders.payment_status.' + o.payment_status) }}</div>
                                </td>
                                <td class="whitespace-nowrap cell-total">
                                    <bdi>{{ o.total }}</bdi> <span class="cell-cur">{{ currencyLabel(o.currency, locale) }}</span>
                                </td>
                                <td class="whitespace-nowrap">
                                    <span class="badge" :class="badgeClass[o.status]">{{ t('orders.status.' + o.status) }}</span>
                                </td>
                                <td class="text-end">
                                    <button type="button" class="btn btn-ghost btn-sm" @click="view(o)">{{ t('pos_orders.view') }}</button>
                                </td>
                            </tr>
                        </template>
                        <tr v-else>
                            <td colspan="10" class="empty">{{ filtersActive || periodMode !== 'any' ? t('pos_orders.empty') : t('pos_orders.empty_all') }}</td>
                        </tr>
                    </tbody>
                </table>
            </div>

            <div v-if="meta && meta.last_page > 1" class="pager">
                <span class="cell-sub">{{ t('pos_orders.total_n', { n: meta.total }) }} · {{ t('pos_orders.page_of', { page: meta.current_page, last: meta.last_page }) }}</span>
                <div class="flex gap-2">
                    <button type="button" class="btn btn-ghost btn-sm" :disabled="loading || meta.current_page <= 1" @click="goPage(meta.current_page - 1)">{{ t('pos_orders.prev') }}</button>
                    <button type="button" class="btn btn-ghost btn-sm" :disabled="loading || meta.current_page >= meta.last_page" @click="goPage(meta.current_page + 1)">{{ t('pos_orders.next') }}</button>
                </div>
            </div>
        </div>
    </div>
</template>

<style scoped>
.filters { padding: 16px 20px; display: flex; flex-direction: column; gap: 14px; }
.period { display: flex; flex-wrap: wrap; align-items: center; gap: 10px; }
.period-input { margin-top: 0; width: auto; min-height: 40px; }
.filter-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 12px; }
.filter { display: flex; flex-direction: column; gap: 4px; font-size: 13px; color: var(--body); }
.filter .input { margin-top: 0; min-height: 40px; }

.pos-table { min-width: 1000px; border-collapse: collapse; }
.pos-table th, .pos-table td { padding: 12px; }
.pos-table th:first-child, .pos-table td:first-child { padding-inline-start: 20px; }
.pos-table th:last-child, .pos-table td:last-child { padding-inline-end: 20px; }
.pos-head th { font-size: 12.5px; font-weight: 600; color: var(--body); background: var(--page); border-bottom: 1px solid var(--line); }
.pos-row { border-top: 1px solid var(--line); vertical-align: top; }
.pos-row:first-child { border-top: 0; }
.pos-row:hover { background: var(--page); }
.cell-code { font-weight: 700; color: var(--ink); font-variant-numeric: tabular-nums; }
.cell-sub { font-size: 13px; color: var(--body); margin-top: 2px; }
.cell-total { font-weight: 700; color: var(--ink); font-variant-numeric: tabular-nums; }
.cell-cur { font-weight: 500; color: var(--body); font-size: 13px; }
.tabular { font-variant-numeric: tabular-nums; }
.empty { padding: 40px 20px; text-align: center; color: var(--body); }
.pager { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px;
    padding: 12px 20px; border-top: 1px solid var(--line); }
</style>
