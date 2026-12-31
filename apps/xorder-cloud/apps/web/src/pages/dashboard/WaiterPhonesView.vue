<script setup>
// Waiter phones (POS-BE-033, XORD-203): the phones waiters signed in on, the
// branch each one works in, and revoking one. A phone registers itself on its
// first sign-in, so there is no "add" here. The server gates it with
// feature:table_management + can:tables.view (tables.update to change); the
// route guard mirrors the capability and the sidebar entry carries the feature.
import { ref, computed, onMounted } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@xorder/api-client/api.js'
import { withMinDuration } from '../../lib/minLoading.js'
import { useCaps } from '../../lib/useCaps.js'
import { pickLocalized } from '@xorder/ui/localize.js'
import { confirm } from '@xorder/ui/confirm.js'
import { alert } from '@xorder/ui/alert.js'
import ErrorState from '@xorder/ui/ErrorState.vue'
import SettingsHeader from './settings/SettingsHeader.vue'

const { t, locale } = useI18n()
const { canUpdate } = useCaps('tables')

const rows = ref([])
const branches = ref([])
const loading = ref(true)
const failed = ref(false)
const busy = ref(null) // id of the phone being changed

async function load() {
    loading.value = true
    failed.value = false
    try {
        const { data } = await withMinDuration(api.get('api/dashboard/waiter-devices'))
        rows.value = data.data
        branches.value = data.branches
    } catch (err) {
        failed.value = true
    } finally {
        loading.value = false
    }
}
onMounted(load)

const nameOf = (b) => pickLocalized(b, 'name', locale.value)

// 'choose' is not an answer: it is what the picker shows while the phone has
// no usable branch (new, or its branch was closed).
function selected(r) {
    if (r.branch_closed || r.branch_scope === 'waiting') return 'choose'
    return r.branch_scope === 'all' ? 'all' : String(r.branch.id)
}

function state(r) {
    if (r.revoked_at) return { cls: 'set-chip-red', key: 'revoked' }
    if (r.branch_closed) return { cls: 'set-chip-red', key: 'closed' }
    if (r.branch_scope === 'waiting') return { cls: 'set-chip-amber', key: 'waiting' }
    return { cls: 'set-chip-green', key: 'ready' }
}

const needBranch = computed(() => rows.value.filter((r) => !r.revoked_at && selected(r) === 'choose').length)

function branchText(r) {
    if (r.branch) return nameOf(r.branch)
    return r.branch_scope === 'all' ? t('waiter_phones.all_branches') : '—'
}

async function setBranch(r, event) {
    const value = event.target.value
    busy.value = r.id
    try {
        const { data } = await api.patch(`api/dashboard/waiter-devices/${r.id}/branch`, {
            branch_id: value === 'all' ? null : Number(value),
        })
        rows.value = rows.value.map((x) => (x.id === r.id ? data.data : x))
    } catch (err) {
        // The browser already moved the picker; put back what is saved.
        event.target.value = selected(r)
        alert(err.response?.data?.message || t('common.error'))
    } finally {
        busy.value = null
    }
}

async function revoke(r) {
    const ok = await confirm({
        title: t('waiter_phones.revoke_title'),
        message: t('waiter_phones.revoke_message'),
        confirmText: t('waiter_phones.revoke'),
        cancelText: t('common.cancel'),
        danger: true,
    })
    if (!ok) return
    busy.value = r.id
    try {
        const { data } = await api.post(`api/dashboard/waiter-devices/${r.id}/revoke`)
        rows.value = rows.value.map((x) => (x.id === r.id ? data.data : x))
    } catch (err) {
        alert(err.response?.data?.message || t('common.error'))
    } finally {
        busy.value = null
    }
}

const fmt = computed(() => new Intl.DateTimeFormat(locale.value, { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' }))
const fmtTime = (iso) => (iso ? fmt.value.format(new Date(iso)) : '—')
</script>

<template>
    <SettingsHeader :title="t('nav.waiter_phones')" :desc="t('waiter_phones.subtitle')" />

    <ErrorState v-if="failed" :message="t('common.error')" @retry="load" />

    <div v-else-if="loading" class="set-stack">
        <div v-for="n in 3" :key="n" class="set-skel" style="height: 72px"></div>
    </div>

    <div v-else-if="!rows.length" class="set-card">
        <div class="set-empty">
            <span class="set-empty-title">{{ t('waiter_phones.none') }}</span>
            <span class="set-empty-hint">{{ t('waiter_phones.none_hint') }}</span>
        </div>
    </div>

    <template v-else>
        <div v-if="needBranch" class="set-banner" role="status">
            <span class="pi pi-exclamation-triangle" aria-hidden="true"></span>
            <span>{{ t('waiter_phones.need_branch', { n: needBranch }, needBranch) }}</span>
        </div>

        <div class="set-stack">
            <div v-for="r in rows" :key="r.id" class="set-row">
                <div class="set-row-id" style="min-width: 170px">
                    <div class="set-row-name">
                        <strong>{{ r.name }}</strong>
                        <span class="set-chip" :class="state(r).cls"><span class="dot"></span>{{ t('waiter_phones.state.' + state(r).key) }}</span>
                    </div>
                </div>

                <div class="set-facts">
                    <div class="set-fact">
                        <span class="set-fact-label">{{ t('waiter_phones.last_seen') }}</span>
                        <span class="set-fact-value">{{ fmtTime(r.last_seen_at) }}</span>
                    </div>
                    <label v-if="canUpdate && !r.revoked_at" class="set-fact wp-branch">
                        <span class="set-fact-label">{{ t('waiter_phones.branch') }}</span>
                        <select class="input" :value="selected(r)" :disabled="busy === r.id" @change="setBranch(r, $event)">
                            <option v-if="selected(r) === 'choose'" value="choose" disabled>{{ t('waiter_phones.choose') }}</option>
                            <option v-for="b in branches" :key="b.id" :value="String(b.id)">{{ nameOf(b) }}</option>
                            <option value="all">{{ t('waiter_phones.all_branches') }}</option>
                        </select>
                    </label>
                    <div v-else class="set-fact">
                        <span class="set-fact-label">{{ t('waiter_phones.branch') }}</span>
                        <span class="set-fact-value">{{ branchText(r) }}</span>
                    </div>
                </div>

                <button v-if="canUpdate && !r.revoked_at" type="button" class="set-btn set-btn-sm set-btn-danger" :disabled="busy === r.id" @click="revoke(r)">
                    {{ t('waiter_phones.revoke') }}
                </button>
            </div>
        </div>
    </template>
</template>

<style scoped>
.wp-branch { min-width: 200px; }
</style>
