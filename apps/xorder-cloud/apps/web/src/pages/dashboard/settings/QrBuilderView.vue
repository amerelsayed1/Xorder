<script setup>
// QR code builder (docs/features/dynamic-qr): one design for every QR the
// restaurant prints (part A), print templates (part B) and dynamic codes
// (part C). The preview is the server's own rendering, so what is shown is
// exactly what downloads and prints. Hiding the save controls is a courtesy;
// the server refuses writes without settings.update (and on a lapsed plan).
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import api from '@xorder/api-client/api.js'
import { useAuth } from '@xorder/api-client/auth.js'
import XorderLogo from '@xorder/ui/XorderLogo.vue'
import { partsFor, texts } from '../qr/qrPrint.js'
import ListSkeleton from '@xorder/ui/ListSkeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import ImageUploader from '@xorder/ui/ImageUploader.vue'
import { confirm } from '@xorder/ui/confirm.js'
import { toast } from '@xorder/ui/toast.js'
import { useCaps } from '../../../lib/useCaps.js'
import SettingsHeader from './SettingsHeader.vue'
import DynamicQrPanel from '../qr/DynamicQrPanel.vue'
import { TEMPLATES, sourcesFor } from '../qr/qrPrint.js'

const { t } = useI18n()
const router = useRouter()
const auth = useAuth()
const { canUpdate } = useCaps('settings')

const tab = ref('design')
const loading = ref(true)
const failed = ref(false)
const saving = ref(false)
const errors = ref({})
const server = ref(null) // last GET payload
const previewSvg = ref('')
// What the preview shows: the whole A4 poster in the chosen layout (default),
// or the code alone (what PNG/SVG downloads look like).
const previewMode = ref('poster')
const problem = ref(null)
const logoOk = ref(true)
const dirty = ref(false)

const form = reactive({
    fg: '#000000', bg: '#FFFFFF', useGradient: false, gradientTo: '#7A1030', gradientType: 'diagonal',
    style: 'square', eye: 'square', useEyeColor: false, eye_color: '#000000',
    logo: 'none', logo_url: '', frame: false, cta_en: '', cta_ar: '', quiet_zone: 2,
    tagline_en: '', tagline_ar: '',
})

const STYLES = ['square', 'dot', 'round']
const EYES = ['square', 'circle']
const GRADIENTS = ['vertical', 'horizontal', 'diagonal', 'inverse_diagonal', 'radial']
const hasCounter = computed(() => auth.hasFeature('guest_paging'))
const hasTables = computed(() => auth.hasFeature('table_management'))

function fromDesign(d) {
    Object.assign(form, {
        fg: d.fg, bg: d.bg, useGradient: !!d.gradient, gradientTo: d.gradient?.to || '#7A1030',
        gradientType: d.gradient?.type || 'diagonal', style: d.style, eye: d.eye,
        useEyeColor: !!d.eye_color, eye_color: d.eye_color || d.fg, logo: d.logo, logo_url: d.logo_url || '',
        frame: !!d.frame, cta_en: d.cta_en, cta_ar: d.cta_ar, quiet_zone: d.quiet_zone,
        tagline_en: d.tagline_en || '', tagline_ar: d.tagline_ar || '',
    })
}

const body = computed(() => ({
    fg: form.fg.toUpperCase(), bg: form.bg.toUpperCase(),
    gradient: form.useGradient ? { to: form.gradientTo.toUpperCase(), type: form.gradientType } : null,
    style: form.style, eye: form.eye, eye_color: form.useEyeColor ? form.eye_color.toUpperCase() : null,
    logo: form.logo, logo_url: form.logo === 'upload' ? form.logo_url || null : null,
    frame: form.frame, cta_en: form.cta_en, cta_ar: form.cta_ar, quiet_zone: Number(form.quiet_zone),
    tagline_en: form.tagline_en, tagline_ar: form.tagline_ar,
}))

// Live layout preview (D8): the same rules as the print page (qrPrint.js),
// applied to the UNSAVED form, so every change shows at once.
const posterLines = computed(() => texts({
    languages: server.value?.languages?.length ? server.value.languages : ['en'],
    restaurant: { name_ar: server.value?.restaurant_name?.ar, name_en: server.value?.restaurant_name?.en },
}, body.value))
const posterParts = computed(() => partsFor(body.value, 'poster_a4', { hasLogo: !!server.value?.restaurant_logo_url }))
const posterColours = computed(() => ({ '--qp-paper': body.value.bg || '#FFFFFF', '--qp-ink': body.value.fg || '#000000' }))

let suppress = false
async function load() {
    loading.value = true
    failed.value = false
    try {
        const { data } = await api.get('api/dashboard/qr-design')
        apply(data.data)
    } catch {
        failed.value = true
    } finally {
        loading.value = false
    }
}

function apply(payload) {
    server.value = payload
    suppress = true
    fromDesign(payload.effective)
    previewSvg.value = payload.svg
    logoOk.value = payload.logo_ok
    problem.value = null
    dirty.value = false
    errors.value = {}
    setTimeout(() => { suppress = false }, 0)
}

// Live preview: the server renders the unsaved design (debounced). Readers
// without settings.view (a tables-only role) see the saved design only.
let timer = null
watch(body, () => {
    if (suppress || loading.value) return
    dirty.value = true
    clearTimeout(timer)
    timer = setTimeout(refreshPreview, 350)
}, { deep: true })

async function refreshPreview() {
    if (!auth.can('settings.view')) return
    try {
        const { data } = await api.post('api/dashboard/qr-design/preview', body.value)
        previewSvg.value = data.data.svg
        problem.value = data.data.problem
        logoOk.value = data.data.logo_ok
        errors.value = {}
    } catch (e) {
        errors.value = e.response?.data?.errors || {}
    }
}

async function save() {
    saving.value = true
    errors.value = {}
    try {
        const { data } = await api.put('api/dashboard/qr-design', body.value)
        apply(data.data)
        toast(data.message)
    } catch (e) {
        errors.value = e.response?.data?.errors || {}
        if (!e.response?.data?.errors) toast({ message: t('qrb.save_failed'), variant: 'error' })
    } finally {
        saving.value = false
    }
}

function failToast(e) {
    toast({ message: e?.response?.data?.message || t('qrb.save_failed'), variant: 'error' })
}

async function reset() {
    const ok = await confirm({ title: t('qrb.reset_confirm_title'), message: t('qrb.reset_confirm'), danger: true })
    if (!ok) return
    try {
        const { data } = await api.delete('api/dashboard/qr-design')
        apply(data.data)
        toast(data.message)
    } catch (e) {
        failToast(e)
    }
}

function useBrand() {
    if (server.value?.brand_color) form.fg = server.value.brand_color.toUpperCase()
}

function saveBlob(blob, name) {
    const url = URL.createObjectURL(blob)
    const a = document.createElement('a')
    a.href = url
    a.download = name
    a.click()
    URL.revokeObjectURL(url)
}

async function downloadPng(which) {
    const path = which === 'counter' ? 'api/dashboard/pager-qr/download' : 'api/dashboard/qr/download'
    try {
        const res = await api.get(path, { responseType: 'blob' })
        saveBlob(res.data, which === 'counter' ? 'qr-counter.png' : 'qr-menu.png')
    } catch (e) {
        failToast(e)
    }
}

async function downloadSvg(which) {
    const path = which === 'counter' ? 'api/dashboard/pager-qr' : 'api/dashboard/qr'
    try {
        const { data } = await api.get(path)
        saveBlob(new Blob([data.data.svg], { type: 'image/svg+xml' }), which === 'counter' ? 'qr-counter.svg' : 'qr-menu.svg')
    } catch (e) {
        failToast(e)
    }
}

// ------------------------------------------------------------ print tab
const print = reactive({ template: 'tent_a6', source: 'tables', copies: 1, includeInactive: false })
const printSources = computed(() => sourcesFor(print.template, {
    counter: hasCounter.value ? {} : null,
    tables: hasTables.value ? [{}] : [],
}))
watch(() => print.template, () => {
    if (!printSources.value.includes(print.source)) print.source = printSources.value[0] || 'menu'
})

function openPrint() {
    const route = router.resolve({
        name: 'dashboard.qr_print',
        query: {
            template: print.template, source: print.source, copies: String(print.copies),
            ...(print.includeInactive ? { inactive: '1' } : {}),
        },
    })
    window.open(route.href, '_blank', 'noopener')
}

// The saved layout on a real A4 poster (save first: the print page reads the stored design).
function openLayoutPreview() {
    const route = router.resolve({ name: 'dashboard.qr_print', query: { template: 'poster_a4', source: 'menu' } })
    window.open(route.href, '_blank', 'noopener')
}

onMounted(load)
</script>

<template>
    <SettingsHeader :title="t('qrb.title')" :desc="t('qrb.intro')" />

    <div class="qb-tabs" role="tablist">
        <button v-for="k in ['design', 'print', 'dynamic']" :key="k" type="button" role="tab"
                class="qb-tab" :class="{ on: tab === k }" :aria-selected="tab === k" @click="tab = k">
            {{ t(`qrb.tab_${k}`) }}
        </button>
    </div>

    <!-- ===================================================== design -->
    <div v-show="tab === 'design'" class="set-card qb-host">
        <ListSkeleton v-if="loading" :rows="6" />
        <ErrorState v-else-if="failed" @retry="load" />

        <div v-else class="qb">
            <div class="qb-form">
                <p v-if="!canUpdate" class="set-help">{{ t('qrb.read_only') }}</p>

                <fieldset class="set-group" :disabled="!canUpdate">
                    <legend class="set-group-title">{{ t('qrb.colors') }}</legend>
                    <div class="qb-row">
                        <label class="set-field"><span class="label">{{ t('qrb.fg') }}</span>
                            <span class="qb-color"><input v-model="form.fg" type="color" :aria-label="t('qrb.fg')" /><input v-model="form.fg" class="input" dir="ltr" maxlength="7" /></span>
                        </label>
                        <label class="set-field"><span class="label">{{ t('qrb.bg') }}</span>
                            <span class="qb-color"><input v-model="form.bg" type="color" :aria-label="t('qrb.bg')" /><input v-model="form.bg" class="input" dir="ltr" maxlength="7" /></span>
                        </label>
                    </div>
                    <button v-if="server?.brand_color" type="button" class="btn btn-ghost qb-small" @click="useBrand">{{ t('qrb.use_brand') }}</button>
                    <label class="set-check"><input v-model="form.useGradient" type="checkbox" /> {{ t('qrb.gradient') }}</label>
                    <div v-if="form.useGradient" class="qb-row">
                        <span class="qb-color"><input v-model="form.gradientTo" type="color" :aria-label="t('qrb.gradient')" /><input v-model="form.gradientTo" class="input" dir="ltr" maxlength="7" /></span>
                        <label class="set-field"><span class="label">{{ t('qrb.gradient_type') }}</span>
                            <select v-model="form.gradientType" class="input">
                                <option v-for="g in GRADIENTS" :key="g" :value="g">{{ t(`qrb.g_${g}`) }}</option>
                            </select>
                        </label>
                    </div>
                    <p v-if="errors.fg || problem" class="qb-err" role="alert">{{ errors.fg?.[0] || problem }}</p>
                </fieldset>

                <fieldset class="set-group" :disabled="!canUpdate">
                    <legend class="set-group-title">{{ t('qrb.style') }}</legend>
                    <div class="qb-seg">
                        <label v-for="s in STYLES" :key="s"><input v-model="form.style" type="radio" :value="s" /> {{ t(`qrb.style_${s}`) }}</label>
                    </div>
                    <span class="label">{{ t('qrb.eye') }}</span>
                    <div class="qb-seg">
                        <label v-for="e in EYES" :key="e"><input v-model="form.eye" type="radio" :value="e" /> {{ t(`qrb.eye_${e}`) }}</label>
                    </div>
                    <label class="set-check"><input v-model="form.useEyeColor" type="checkbox" /> {{ t('qrb.eye_color') }}</label>
                    <span v-if="form.useEyeColor" class="qb-color"><input v-model="form.eye_color" type="color" :aria-label="t('qrb.eye_color')" /><input v-model="form.eye_color" class="input" dir="ltr" maxlength="7" /></span>
                </fieldset>

                <fieldset class="set-group" :disabled="!canUpdate">
                    <legend class="set-group-title">{{ t('qrb.logo') }}</legend>
                    <div class="qb-seg">
                        <label v-for="l in ['none', 'restaurant', 'upload']" :key="l"><input v-model="form.logo" type="radio" :value="l" /> {{ t(`qrb.logo_${l}`) }}</label>
                    </div>
                    <p v-if="form.logo === 'restaurant' && !server?.restaurant_logo_url" class="set-help">{{ t('qrb.no_restaurant_logo') }}</p>
                    <ImageUploader v-if="form.logo === 'upload'" v-model="form.logo_url" folder="logos" placement="qr_logo" :disabled="!canUpdate" />
                    <p v-if="errors.logo_url" class="qb-err" role="alert">{{ errors.logo_url[0] }}</p>
                    <p v-if="form.logo !== 'none' && !logoOk" class="qb-warn" role="status">{{ t('qrb.logo_missing') }}</p>
                </fieldset>

                <fieldset class="set-group" :disabled="!canUpdate">
                    <legend class="set-group-title">{{ t('qrb.frame') }}</legend>
                    <label class="set-check"><input v-model="form.frame" type="checkbox" /> {{ t('qrb.frame') }}</label>
                    <p class="set-help">{{ t('qrb.frame_hint') }}</p>
                    <div v-if="form.frame" class="qb-row">
                        <label class="set-field"><span class="label">{{ t('qrb.cta_ar') }}</span><input v-model="form.cta_ar" class="input" dir="rtl" maxlength="40" /></label>
                        <label class="set-field"><span class="label">{{ t('qrb.cta_en') }}</span><input v-model="form.cta_en" class="input" dir="ltr" maxlength="40" /></label>
                    </div>
                    <label class="set-field"><span class="label">{{ t('qrb.quiet_zone') }} ({{ form.quiet_zone }})</span>
                        <input v-model.number="form.quiet_zone" type="range" min="2" max="6" step="1" />
                    </label>
                    <p class="set-help">{{ t('qrb.quiet_zone_hint') }}</p>
                </fieldset>

                <!-- Print text (BR-20 to BR-23): one layout, Brand hero (D9); print page only, never the code image. -->
                <fieldset class="set-group" :disabled="!canUpdate">
                    <legend class="set-group-title">{{ t('qrb.layout') }}</legend>
                    <p class="set-help">{{ t('qrb.layout_hint') }}</p>
                    <div class="qb-row">
                        <label class="set-field"><span class="label">{{ t('qrb.tagline_ar') }}</span><input v-model="form.tagline_ar" class="input" dir="rtl" maxlength="60" /></label>
                        <label class="set-field"><span class="label">{{ t('qrb.tagline_en') }}</span><input v-model="form.tagline_en" class="input" dir="ltr" maxlength="60" /></label>
                    </div>
                    <p class="set-help">{{ t('qrb.tagline_hint') }}</p>
                    <button type="button" class="btn btn-ghost" :disabled="dirty" @click="openLayoutPreview">{{ t('qrb.open_layout_preview') }}</button>
                </fieldset>
            </div>

            <aside class="qb-side">
                <span class="label">{{ t('qrb.preview') }}</span>
                <div class="qb-mode" role="group" :aria-label="t('qrb.preview')">
                    <button type="button" :class="{ on: previewMode === 'poster' }" :aria-pressed="previewMode === 'poster'" @click="previewMode = 'poster'">{{ t('qrb.preview_poster') }}</button>
                    <button type="button" :class="{ on: previewMode === 'code' }" :aria-pressed="previewMode === 'code'" @click="previewMode = 'code'">{{ t('qrb.preview_code') }}</button>
                </div>
                <div v-if="previewMode === 'poster'" class="qb-poster-host">
                    <div class="qb-poster qb-p-hero" :style="posterColours">
                        <img v-if="posterParts.heroLogo" :src="server.restaurant_logo_url" alt="" class="qb-p-hero-logo" />
                        <div v-if="posterParts.heroNames" class="qb-p-hero-names">
                            <div v-for="l in posterLines" :key="l.lang" :lang="l.lang" :dir="l.dir">{{ l.name }}</div>
                        </div>
                        <div v-if="posterParts.tagline" class="qb-p-tagline">
                            <template v-for="l in posterLines" :key="l.lang"><div v-if="l.tagline" :lang="l.lang" :dir="l.dir">{{ l.tagline }}</div></template>
                        </div>
                        <hr v-if="posterParts.rules" class="qb-p-rule" />
                        <div class="qb-p-code" v-html="previewSvg"></div>
                        <hr v-if="posterParts.rules" class="qb-p-rule" />
                        <div v-if="posterParts.cta" class="qb-p-cta">
                            <div v-for="l in posterLines" :key="l.lang" :lang="l.lang" :dir="l.dir">{{ l.cta }}</div>
                        </div>
                        <div v-if="posterParts.footer" class="qb-p-footer" :lang="posterLines[0]?.lang" :dir="posterLines[0]?.dir">
                            <span>{{ t('qrb.powered_footer', {}, { locale: posterLines[0]?.lang || 'en' }) }}</span>
                            <XorderLogo class="qb-p-footer-logo" />
                        </div>
                    </div>
                </div>
                <div v-else class="qb-preview" v-html="previewSvg"></div>
                <p v-if="previewMode === 'poster'" class="set-help">{{ t('qrb.preview_poster_hint') }}</p>
                <span v-if="server?.is_default && !dirty" class="qb-badge">{{ t('qrb.default_badge') }}</span>
                <span v-if="dirty" class="qb-badge qb-badge-warn">{{ t('qrb.unsaved') }}</span>
                <p class="set-help">{{ t('qrb.same_url') }}</p>
                <p class="set-help">{{ t('qrb.test_scan') }}</p>

                <div v-if="canUpdate" class="qb-actions">
                    <button type="button" class="btn btn-dark" :disabled="saving || !dirty || !!problem" @click="save">{{ t('qrb.save') }}</button>
                    <button v-if="!server?.is_default" type="button" class="btn btn-ghost" @click="reset">{{ t('qrb.reset') }}</button>
                </div>

                <div class="qb-dl">
                    <span class="label">{{ t('qrb.dl_menu') }}</span>
                    <div class="qb-actions">
                        <button type="button" class="btn btn-ghost qb-small" @click="downloadPng('menu')">{{ t('qrb.dl_png') }}</button>
                        <button type="button" class="btn btn-ghost qb-small" @click="downloadSvg('menu')">{{ t('qrb.dl_svg') }}</button>
                    </div>
                    <template v-if="hasCounter">
                        <span class="label">{{ t('qrb.dl_counter') }}</span>
                        <div class="qb-actions">
                            <button type="button" class="btn btn-ghost qb-small" @click="downloadPng('counter')">{{ t('qrb.dl_png') }}</button>
                            <button type="button" class="btn btn-ghost qb-small" @click="downloadSvg('counter')">{{ t('qrb.dl_svg') }}</button>
                        </div>
                    </template>
                </div>
            </aside>
        </div>
    </div>

    <!-- ===================================================== print -->
    <div v-show="tab === 'print'" class="set-card">
        <div class="set-card-body">
            <div class="set-grid">
                <label class="set-field"><span class="label">{{ t('qrb.print_template') }}</span>
                    <select v-model="print.template" class="input">
                        <option v-for="k in Object.keys(TEMPLATES)" :key="k" :value="k">{{ t(`qrb.t_${k}`) }}</option>
                    </select>
                </label>
                <label class="set-field"><span class="label">{{ t('qrb.print_source') }}</span>
                    <select v-model="print.source" class="input" :disabled="!printSources.length">
                        <option v-for="s in printSources" :key="s" :value="s">{{ t(`qrb.s_${s}`) }}</option>
                    </select>
                </label>
                <label v-if="print.source !== 'tables' && TEMPLATES[print.template].perPage > 1" class="set-field">
                    <span class="label">{{ t('qrb.copies') }}</span>
                    <input v-model.number="print.copies" type="number" min="1" max="200" class="input" dir="ltr" />
                </label>
            </div>
            <label v-if="print.source === 'tables'" class="set-check"><input v-model="print.includeInactive" type="checkbox" /> {{ t('qrb.include_inactive') }}</label>
            <p v-if="!printSources.length" class="set-help">{{ t('qrb.print_empty') }}</p>
            <p class="set-help">{{ t('qrb.print_help') }}</p>
            <p class="set-help">{{ t('qrb.test_scan') }}</p>
            <div><button type="button" class="btn btn-dark" :disabled="!printSources.length" @click="openPrint">{{ t('qrb.print_open') }}</button></div>
        </div>
    </div>

    <!-- ===================================================== dynamic -->
    <DynamicQrPanel v-if="tab === 'dynamic'" />
</template>

<style scoped>
.qb-tabs { display: flex; gap: 6px; margin-block-end: 14px; flex-wrap: wrap; }
.qb-tab { padding: 8px 14px; border-radius: 999px; border: 1px solid var(--line); background: var(--card); color: var(--body); font-weight: 600; cursor: pointer; min-height: 40px; }
.qb-tab.on { background: var(--ink); color: #fff; border-color: var(--ink); }
.qb { display: grid; grid-template-columns: minmax(0, 1fr) 18rem; gap: 20px; padding: 16px 18px; }
/* Stack by the card's own width: the settings shell has two sidebars, so a
   wide window can still leave this card too narrow for two columns. */
.qb-host { container-type: inline-size; }
@container (max-width: 600px) { .qb { grid-template-columns: 1fr; } }
.qb-form { display: grid; gap: 14px; align-content: start; }
.qb-form fieldset { margin: 0; min-width: 0; }
.qb-row { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(200px, 100%), 1fr)); gap: 12px; }
.qb-color { display: flex; gap: 8px; align-items: center; }
.qb-color input[type=color] { width: 44px; height: 44px; padding: 0; border: 1px solid var(--line); border-radius: 10px; background: none; margin-top: 6px; }
.qb-seg { display: flex; flex-wrap: wrap; gap: 14px; }
.qb-seg label { display: inline-flex; gap: 6px; align-items: center; min-height: 36px; cursor: pointer; }
.qb-side { display: grid; gap: 10px; align-content: start; }
.qb-preview { background: #fff; border: 1px solid var(--line); border-radius: 12px; padding: 10px; aspect-ratio: 1 / 1.15; display: grid; place-items: center; }
.qb-preview > :deep(svg) { width: 100%; height: 100%; display: block; }
/* Preview mode switch. */
.qb-mode { display: inline-flex; gap: 4px; padding: 3px; border: 1px solid var(--line); border-radius: 10px; background: var(--card); justify-self: start; }
.qb-mode button { border: 0; background: none; padding: 6px 12px; border-radius: 8px; font: inherit; font-size: 13px; cursor: pointer; color: var(--body); }
.qb-mode button.on { background: var(--ink); color: var(--card); }
.qb-mode button:focus-visible { outline: 2px solid var(--accent); outline-offset: 1px; }
/* Live A4 poster: the print page's A4 sizes, in units of the preview width
   (--u = 1 mm of a 210 mm page), so it is the print page shrunk to fit. */
.qb-poster-host { container-type: inline-size; border: 1px solid var(--line); border-radius: 12px; overflow: hidden; }
.qb-poster { --u: calc(100cqw / 210); aspect-ratio: 210 / 297; display: flex; flex-direction: column; align-items: center; justify-content: center; text-align: center;
    gap: calc(var(--u) * 5); padding: calc(var(--u) * 14); background: var(--qp-paper); color: var(--qp-ink); font-family: Cairo, Tajawal, 'Noto Sans Arabic', Arial, sans-serif; overflow: hidden; }
.qb-p-hero-logo { max-height: calc(var(--u) * 45); max-width: 60%; object-fit: contain; flex: none; }
.qb-p-hero-names { font-weight: 800; font-size: calc(var(--u) * 12); line-height: 1.2; }
.qb-p-tagline { font-weight: 600; font-size: calc(var(--u) * 6); line-height: 1.3; }
.qb-p-rule { width: 40%; border: 0; border-top: calc(var(--u) * .3) solid currentColor; opacity: .6; margin: 0; flex: none; }
.qb-p-code { flex: 1 1 0; min-height: 0; width: 100%; display: grid; place-items: center; overflow: hidden; }
.qb-p-code > :deep(svg) { max-width: 100%; max-height: min(100%, calc(var(--u) * 150)); height: 100%; width: auto; display: block; }
.qb-p-cta { font-weight: 700; font-size: calc(var(--u) * 9); line-height: 1.3; }
.qb-p-footer { display: flex; align-items: center; justify-content: center; gap: .6em; font-weight: 700; font-size: calc(var(--u) * 4.6); letter-spacing: .2em; text-transform: uppercase; line-height: 1; flex: none; }
.qb-p-footer :deep(.qb-p-footer-logo) { height: 1.9em !important; }
/* Brand hero: same values as the print page's A4 hero. */
.qb-p-hero { gap: calc(var(--u) * 7); padding: calc(var(--u) * 9) calc(var(--u) * 14) calc(var(--u) * 16); }
.qb-p-hero .qb-p-hero-logo { max-height: calc(var(--u) * 38); max-width: calc(var(--u) * 105); }
.qb-p-hero .qb-p-tagline { font-family: 'Cormorant Garamond', Georgia, 'Times New Roman', serif; font-weight: 400; letter-spacing: .02em; font-size: calc(var(--u) * 10); line-height: 1.15; }
.qb-p-hero .qb-p-tagline :lang(ar) { font-family: inherit; }
.qb-p-hero .qb-p-rule { width: 32%; border-top-width: calc(var(--u) * .5); opacity: 1; }
.qb-p-hero .qb-p-code { place-items: start center; padding-block-start: calc(var(--u) * 9); }
.qb-p-hero .qb-p-code > :deep(svg) { max-height: min(100%, calc(var(--u) * 110)); }
.qb-p-hero .qb-p-cta { letter-spacing: .2em; font-size: calc(var(--u) * 5.8); }
.qb-p-hero .qb-p-footer { margin-block-start: calc(var(--u) * 4); font-size: calc(var(--u) * 5); letter-spacing: .3em; }
.qb-p-hero :is(.qb-p-tagline, .qb-p-cta) :lang(en) { text-transform: uppercase; }
.qb-actions { display: flex; flex-wrap: wrap; gap: 8px; }
.qb-small { padding: 6px 12px; min-height: 36px; font-size: 13.5px; }
.qb-dl { display: grid; gap: 6px; padding-block-start: 8px; border-block-start: 1px solid var(--line); }
.qb-badge { justify-self: start; font-size: 12.5px; padding: 3px 10px; border-radius: 999px; background: var(--page); color: var(--body); border: 1px solid var(--line); }
.qb-badge-warn { color: var(--ink); border-color: var(--accent); }
.qb-err { margin: 0; color: var(--red); font-size: 13.5px; }
.qb-warn { margin: 0; color: var(--ink); font-size: 13.5px; }
</style>
