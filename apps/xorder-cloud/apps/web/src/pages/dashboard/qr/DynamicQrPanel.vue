<script setup>
// Dynamic QR codes (docs/features/dynamic-qr, part C): codes holding a short
// /q/ link whose destination (the menu or a table) can change without
// reprinting, with daily scan counts. Writes need settings.update; the server
// enforces it, these hidden buttons only keep the screen honest.
import { computed, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@xorder/api-client/api.js'
import { useAuth } from '@xorder/api-client/auth.js'
import ListSkeleton from '@xorder/ui/ListSkeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import Modal from '@xorder/ui/Modal.vue'
import { confirm } from '@xorder/ui/confirm.js'
import { toast } from '@xorder/ui/toast.js'
import { useCaps } from '../../../lib/useCaps.js'

const { t } = useI18n()
const auth = useAuth()
const { canUpdate } = useCaps('settings')
const hasTables = computed(() => auth.hasFeature('table_management') && auth.can('tables.view'))

const loading = ref(true)
const failed = ref(false)
const codes = ref([])
const tables = ref([])

const editing = ref(null) // null = closed, {} = new, row = edit
const form = reactive({ label: '', target_type: 'menu', dining_table_id: '' })
const errors = ref({})
const saving = ref(false)

async function load() {
    loading.value = true
    failed.value = false
    try {
        const { data } = await api.get('api/dashboard/dynamic-qrs')
        codes.value = data.data
    } catch {
        failed.value = true
    } finally {
        loading.value = false
    }
}

async function loadTables() {
    if (!hasTables.value || tables.value.length) return
    try {
        const { data } = await api.get('api/dashboard/tables')
        tables.value = (data.data || data).filter((tb) => tb.is_active !== false)
    } catch {
        tables.value = []
    }
}

function open(row = null) {
    errors.value = {}
    editing.value = row || {}
    Object.assign(form, {
        label: row?.label || '',
        target_type: row?.target_type || 'menu',
        dining_table_id: row?.dining_table_id ? String(row.dining_table_id) : '',
    })
    loadTables()
}

async function submit() {
    saving.value = true
    errors.value = {}
    const body = {
        label: form.label,
        target_type: form.target_type,
        dining_table_id: form.target_type === 'table' && form.dining_table_id ? Number(form.dining_table_id) : null,
    }
    try {
        const res = editing.value?.id
            ? await api.patch(`api/dashboard/dynamic-qrs/${editing.value.id}`, body)
            : await api.post('api/dashboard/dynamic-qrs', body)
        toast(res.data.message)
        editing.value = null
        await load()
    } catch (e) {
        errors.value = e.response?.data?.errors || {}
    } finally {
        saving.value = false
    }
}

function failToast(e) {
    toast({ message: e?.response?.data?.message || t('qrb.save_failed'), variant: 'error' })
}

async function toggle(row) {
    try {
        const { data } = await api.patch(`api/dashboard/dynamic-qrs/${row.id}`, { is_active: !row.is_active })
        toast(data.message)
        await load()
    } catch (e) {
        failToast(e)
    }
}

async function remove(row) {
    const ok = await confirm({ title: t('qrb.dyn_delete_title'), message: t('qrb.dyn_delete_msg'), danger: true })
    if (!ok) return
    try {
        const { data } = await api.delete(`api/dashboard/dynamic-qrs/${row.id}`)
        toast(data.message)
        await load()
    } catch (e) {
        failToast(e)
    }
}

async function download(row) {
    try {
        const res = await api.get(`api/dashboard/dynamic-qrs/${row.id}/download`, { responseType: 'blob' })
        const url = URL.createObjectURL(res.data)
        const a = document.createElement('a')
        a.href = url
        a.download = `qr-${row.code}.png`
        a.click()
        URL.revokeObjectURL(url)
    } catch (e) {
        failToast(e)
    }
}

function downloadSvg(row) {
    const url = URL.createObjectURL(new Blob([row.svg], { type: 'image/svg+xml' }))
    const a = document.createElement('a')
    a.href = url
    a.download = `qr-${row.code}.svg`
    a.click()
    URL.revokeObjectURL(url)
}

const leadsTo = (row) => {
    if (!row.destination) return t('qrb.dyn_nowhere')
    return row.target_type === 'table' ? `${t('qrb.dyn_target_table')}: ${row.table_label}` : t('qrb.dyn_target_menu')
}

onMounted(load)
</script>

<template>
    <div class="set-card">
        <div class="set-card-head">
            <div class="set-card-head-text">
                <span class="set-card-desc">{{ t('qrb.dyn_intro') }}</span>
            </div>
            <button v-if="canUpdate" type="button" class="btn btn-dark" @click="open()">{{ t('qrb.dyn_new') }}</button>
        </div>

        <ListSkeleton v-if="loading" :rows="3" />
        <ErrorState v-else-if="failed" @retry="load" />
        <div v-else-if="!codes.length" class="set-empty">
            <span class="set-empty-title">{{ t('qrb.dyn_empty') }}</span>
        </div>

        <ul v-else class="dq-list">
            <li v-for="row in codes" :key="row.id" class="dq-row" :class="{ off: !row.is_active }">
                <div class="dq-code" v-html="row.svg"></div>
                <div class="dq-main">
                    <div class="dq-title">
                        <strong>{{ row.label }}</strong>
                        <span class="dq-pill">{{ row.is_active ? t('qrb.dyn_active') : t('qrb.dyn_disabled') }}</span>
                    </div>
                    <div class="set-help">{{ t('qrb.dyn_leads_to') }}: {{ leadsTo(row) }}</div>
                    <div class="set-help">{{ t('qrb.dyn_link') }}: <bdi dir="ltr">{{ row.url }}</bdi></div>
                    <dl class="dq-stats">
                        <div><dt>{{ t('qrb.dyn_today') }}</dt><dd>{{ row.stats.today }}</dd></div>
                        <div><dt>{{ t('qrb.dyn_7') }}</dt><dd>{{ row.stats.last_7 }}</dd></div>
                        <div><dt>{{ t('qrb.dyn_30') }}</dt><dd>{{ row.stats.last_30 }}</dd></div>
                        <div><dt>{{ t('qrb.dyn_total') }}</dt><dd>{{ row.stats.total }}</dd></div>
                    </dl>
                    <div class="dq-actions">
                        <button type="button" class="btn btn-ghost dq-sm" @click="download(row)">{{ t('qrb.dl_png') }}</button>
                        <button type="button" class="btn btn-ghost dq-sm" @click="downloadSvg(row)">{{ t('qrb.dl_svg') }}</button>
                        <template v-if="canUpdate">
                            <button type="button" class="btn btn-ghost dq-sm" @click="open(row)">{{ t('qrb.dyn_edit') }}</button>
                            <button type="button" class="btn btn-ghost dq-sm" @click="toggle(row)">{{ row.is_active ? t('qrb.dyn_disable') : t('qrb.dyn_enable') }}</button>
                            <button type="button" class="btn btn-ghost dq-sm dq-danger" @click="remove(row)">{{ t('qrb.dyn_delete') }}</button>
                        </template>
                    </div>
                </div>
            </li>
        </ul>
        <p v-if="codes.length" class="set-help dq-note">{{ t('qrb.dyn_counts_note') }}</p>
    </div>

    <Modal v-if="editing" :title="editing.id ? t('qrb.dyn_edit') : t('qrb.dyn_new')" @close="editing = null">
        <form class="dq-form" @submit.prevent="submit">
            <label class="set-field"><span class="label">{{ t('qrb.dyn_label') }}</span>
                <input v-model="form.label" class="input" maxlength="120" required :placeholder="t('qrb.dyn_label_ph')" />
                <span v-if="errors.label" class="dq-err">{{ errors.label[0] }}</span>
            </label>
            <fieldset class="dq-seg">
                <legend class="label">{{ t('qrb.dyn_target') }}</legend>
                <label><input v-model="form.target_type" type="radio" value="menu" /> {{ t('qrb.dyn_target_menu') }}</label>
                <label v-if="hasTables"><input v-model="form.target_type" type="radio" value="table" /> {{ t('qrb.dyn_target_table') }}</label>
            </fieldset>
            <label v-if="form.target_type === 'table'" class="set-field"><span class="label">{{ t('qrb.dyn_table') }}</span>
                <select v-model="form.dining_table_id" class="input">
                    <option value="" disabled>—</option>
                    <option v-for="tb in tables" :key="tb.id" :value="String(tb.id)">{{ tb.label }}</option>
                </select>
            </label>
            <span v-if="errors.dining_table_id" class="dq-err" role="alert">{{ errors.dining_table_id[0] }}</span>
            <div class="dq-actions">
                <button type="submit" class="btn btn-dark" :disabled="saving">{{ editing?.id ? t('common.save') : t('common.create') }}</button>
            </div>
        </form>
    </Modal>
</template>

<style scoped>
.dq-list { list-style: none; margin: 0; padding: 0; }
.dq-row { display: grid; grid-template-columns: 7rem minmax(0, 1fr); gap: 16px; padding: 16px 18px; border-block-start: 1px solid var(--line); }
.dq-row.off { opacity: .65; }
.dq-code { background: #fff; border: 1px solid var(--line); border-radius: 10px; padding: 4px; aspect-ratio: 1; }
.dq-code > :deep(svg) { width: 100%; height: 100%; display: block; }
.dq-main { display: grid; gap: 6px; min-width: 0; }
.dq-title { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
.dq-pill { font-size: 12px; padding: 2px 8px; border-radius: 999px; border: 1px solid var(--line); color: var(--body); }
.dq-stats { display: flex; flex-wrap: wrap; gap: 18px; margin: 4px 0; }
.dq-stats div { display: grid; }
.dq-stats dt { font-size: 12px; color: var(--muted); }
.dq-stats dd { margin: 0; font-weight: 700; font-size: 16px; color: var(--ink); }
.dq-actions { display: flex; flex-wrap: wrap; gap: 8px; }
.dq-sm { padding: 6px 12px; min-height: 36px; font-size: 13.5px; }
.dq-danger { color: var(--red); }
.dq-note { padding: 0 18px 16px; }
.dq-form { display: grid; gap: 14px; }
.dq-seg { border: 0; padding: 0; margin: 0; display: flex; gap: 16px; flex-wrap: wrap; }
.dq-seg label { display: inline-flex; gap: 6px; align-items: center; min-height: 36px; }
.dq-err { color: var(--red); font-size: 13px; }
</style>
