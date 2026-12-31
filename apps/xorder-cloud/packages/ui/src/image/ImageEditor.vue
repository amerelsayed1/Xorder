<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref, useId } from 'vue'
import { useI18n } from 'vue-i18n'
import Icon from '../Icon.vue'
import FramePreview from './FramePreview.vue'
import { useImageEditor } from './useImageEditor.js'
import { ACCEPT } from './source.js'
import { devicesOf, framesOn, placementKey } from './placements.js'

// Opened with a chosen file. Cuts it, uploads it, and answers `done` with the
// new address, or `cancel`. The page decides what to do with the address, so
// nothing changes until the page itself is saved.
const props = defineProps({
    file: { type: Object, required: true },
    placement: { type: String, default: '' },
    folder: { type: String, default: 'uploads' },
    // { zoom, cx, cy } to open with, when the same file is edited again.
    start: { type: Object, default: null },
})
const emit = defineEmits(['done', 'cancel'])
const { t } = useI18n()
const id = useId()

const key = placementKey(props.placement, props.folder)
const ed = useImageEditor({ placement: key, folder: props.folder })
const { spec, whole, source, state, crop, aspect, zoomRange, safe, advised, saved, quality, loading, saving, problem, progress, canEdit } = ed

const devices = devicesOf(spec)
const device = ref(devices.includes('phone') ? 'phone' : devices[0])
const frames = computed(() => framesOn(spec, device.value))
const chosen = ref(props.file)

// --- the dialog itself. A native modal <dialog>: the page behind cannot be
// reached, and it stays inside the page's theme and above its side sheets.
const dialog = ref(null)
const stage = ref(null)
let returnTo = null
onMounted(async () => {
    returnTo = document.activeElement
    if (dialog.value.showModal) dialog.value.showModal()
    else dialog.value.setAttribute('open', '')
    dialog.value.focus({ preventScroll: true })
    await ed.load(props.file, props.start)
    await nextTick()
    if (canEdit.value && document.activeElement === dialog.value) stage.value?.focus({ preventScroll: true })
})
onBeforeUnmount(() => {
    dialog.value?.close?.()
    returnTo?.focus?.({ preventScroll: true })
})

function cancel() {
    ed.dispose()
    emit('cancel')
}

function onDialogKey(e) {
    // The sheet behind must not also react to these keys.
    e.stopPropagation()
    if (e.key === 'Escape') {
        e.preventDefault()
        cancel()
    } else if (e.key === 'Tab') {
        const stops = [...dialog.value.querySelectorAll('button, input, [tabindex="0"]')].filter((el) => !el.disabled)
        const first = stops[0]
        const last = stops[stops.length - 1]
        const at = document.activeElement
        if (e.shiftKey && (at === first || at === dialog.value)) { e.preventDefault(); last?.focus() }
        else if (!e.shiftKey && at === last) { e.preventDefault(); first?.focus() }
    }
}

async function replace(e) {
    const file = e.target.files?.[0]
    e.target.value = ''
    if (!file || saving.value) return
    const before = source.value
    await ed.load(file)
    if (source.value && source.value !== before) chosen.value = file
}

async function save() {
    const url = await ed.save()
    if (url) emit('done', { url, file: chosen.value, state: { ...state } })
}

// --- moving the photo. One finger or the mouse drags, two fingers zoom.
const pointers = new Map()
const at = (e) => {
    const r = stage.value.getBoundingClientRect()
    return { x: (e.clientX - r.left) / r.width, y: (e.clientY - r.top) / r.height }
}
const middle = () => {
    const [a, b] = [...pointers.values()]
    return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 }
}
// The stage is not square, so distances are taken in one unit.
const spread = () => {
    const [a, b] = [...pointers.values()]
    return Math.hypot((a.x - b.x) * aspect.value, a.y - b.y)
}
function onDown(e) {
    if (!canEdit.value || pointers.size > 1) return
    stage.value.setPointerCapture?.(e.pointerId)
    pointers.set(e.pointerId, at(e))
}
function onMove(e) {
    const last = pointers.get(e.pointerId)
    if (!last) return
    const now = at(e)
    if (pointers.size === 1) {
        pointers.set(e.pointerId, now)
        ed.pan(now.x - last.x, now.y - last.y)
        return
    }
    const mid = middle()
    const gap = spread()
    pointers.set(e.pointerId, now)
    const next = middle()
    ed.pan(next.x - mid.x, next.y - mid.y)
    if (gap > 0.01) ed.zoomTo(state.zoom * (spread() / gap), next.x, next.y)
}
const onUp = (e) => pointers.delete(e.pointerId)

const ZOOM_STEP = 1.15
const zoomBy = (factor) => ed.zoomTo(state.zoom * factor)
function onStageKey(e) {
    const step = e.shiftKey ? 0.1 : 0.02
    // The photo follows the arrow, the same way in both languages.
    const moves = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] }
    if (moves[e.key]) ed.pan(...moves[e.key])
    else if (e.key === '+' || e.key === '=') zoomBy(ZOOM_STEP)
    else if (e.key === '-') zoomBy(1 / ZOOM_STEP)
    else if (e.key === '0') ed.reset()
    else return
    e.preventDefault()
}

const pct = (v) => `${v * 100}%`
const photoStyle = computed(() => crop.value && {
    left: pct(-crop.value.x / crop.value.w), top: pct(-crop.value.y / crop.value.h),
    width: pct(source.value.w / crop.value.w), height: pct(source.value.h / crop.value.h),
})
const safeStyle = computed(() => safe.value && {
    left: pct(safe.value.x), top: pct(safe.value.y), width: pct(safe.value.w), height: pct(safe.value.h),
})
// Isolated, so 1600 × 1200 does not turn around inside an Arabic sentence.
const sizeText = (s) => `\u2066${s.w} × ${s.h}\u2069`
const zoomText = computed(() => `${Math.round(state.zoom * 100)}%`)
</script>

<template>
    <dialog ref="dialog" class="ie" tabindex="-1" :aria-labelledby="`${id}-title`" :aria-busy="loading || saving" @cancel.prevent="cancel" @keydown="onDialogKey">
        <header class="ie-head">
            <div>
                <h2 :id="`${id}-title`">{{ t('image_editor.title') }}</h2>
                <p>{{ t('image_editor.used_for', { name: t(`image_editor.place.${key}`) }) }}</p>
            </div>
            <button type="button" class="icon-btn" :aria-label="t('image_editor.cancel')" @click="cancel"><Icon name="close" /></button>
        </header>

        <div class="ie-body">
            <section class="ie-edit">
                <div v-if="!source" class="ie-empty" role="status">{{ loading ? t('image_editor.opening') : '' }}</div>
                <template v-else>
                    <!-- What is inside this box is exactly what is saved. -->
                    <div
                        ref="stage" dir="ltr" class="ie-stage" :class="{ 'is-fixed': whole }" :style="{ aspectRatio: aspect, '--shape': aspect }"
                        :tabindex="whole ? -1 : 0" role="group" :aria-label="whole ? t('image_editor.hint_whole') : t('image_editor.stage')" :aria-describedby="whole ? undefined : `${id}-keys`"
                        @pointerdown="onDown" @pointermove="onMove" @pointerup="onUp" @pointercancel="onUp" @keydown="onStageKey"
                    >
                        <img :src="source.preview" alt="" draggable="false" :style="photoStyle" />
                        <span v-if="spec.mode === 'pad'" class="ie-circle" aria-hidden="true"></span>
                        <span v-else-if="safeStyle" class="ie-safe" :style="safeStyle" aria-hidden="true"></span>
                    </div>
                    <p v-if="safeStyle && spec.mode === 'crop'" class="ie-key"><span class="ie-key-mark" aria-hidden="true"></span>{{ t('image_editor.safe') }}</p>
                    <p class="ie-hint">{{ t(whole ? 'image_editor.hint_whole' : spec.mode === 'pad' ? 'image_editor.hint_logo' : spec.frames.length ? 'image_editor.hint' : 'image_editor.stage') }}</p>
                    <span :id="`${id}-keys`" class="ie-sr">{{ t('image_editor.keys') }}</span>

                    <div v-if="!whole" class="ie-zoom">
                        <button type="button" class="ie-round" :disabled="!canEdit || state.zoom <= zoomRange.min + 0.001" :aria-label="t('image_editor.zoom_out')" :title="t('image_editor.zoom_out')" @click="zoomBy(1 / ZOOM_STEP)"><span aria-hidden="true">−</span></button>
                        <input
                            type="range" step="0.01" :min="zoomRange.min" :max="zoomRange.max" :value="state.zoom" :disabled="!canEdit"
                            :aria-label="t('image_editor.zoom')" :aria-valuetext="zoomText" @input="ed.zoomTo(Number($event.target.value))"
                        />
                        <button type="button" class="ie-round" :disabled="!canEdit || state.zoom >= zoomRange.max - 0.001" :aria-label="t('image_editor.zoom_in')" :title="t('image_editor.zoom_in')" @click="zoomBy(ZOOM_STEP)"><span aria-hidden="true">+</span></button>
                    </div>
                </template>

                <div class="ie-tools">
                    <button v-if="!whole && source" type="button" class="btn btn-ghost btn-sm" :disabled="!canEdit" @click="ed.reset()">{{ t('image_editor.reset') }}</button>
                    <label class="btn btn-ghost btn-sm ie-pick" :class="{ 'is-off': saving }">
                        {{ t('image_editor.replace') }}
                        <input type="file" :accept="ACCEPT" class="ie-sr" :disabled="saving" @change="replace" />
                    </label>
                </div>

                <template v-if="source">
                    <p v-if="advised" class="ie-size">{{ t('image_editor.advised', { size: sizeText(advised) }) }} {{ t('image_editor.yours', { size: sizeText(saved) }) }}</p>
                    <p v-if="quality !== 'good'" class="ie-warn" :class="`is-${quality}`" role="status"><Icon name="alert" :size="16" />{{ t(`image_editor.${quality}`) }}</p>
                </template>
            </section>

            <section v-if="source" class="ie-previews" :aria-label="t('image_editor.preview')">
                <h3>{{ t('image_editor.preview') }}</h3>
                <p v-if="!spec.frames.length" class="ie-note">{{ t('image_editor.not_shown') }}</p>
                <template v-else>
                    <div v-if="devices.length > 1" class="ie-devices" role="group" :aria-label="t('image_editor.preview')">
                        <button v-for="d in devices" :key="d" type="button" :class="{ on: d === device }" :aria-pressed="d === device" @click="device = d">{{ t(`image_editor.device.${d}`) }}</button>
                    </div>
                    <p v-if="spec.hiddenOn" class="ie-note">{{ t('image_editor.hidden_phone') }}</p>
                    <figure v-for="f in frames" :key="f.id">
                        <FramePreview :frame="f" :source="source" :crop="crop" />
                        <figcaption>{{ t(`image_editor.frame.${f.id}`) }}<small v-if="f.id === 'link'">{{ t('image_editor.no_link') }}</small></figcaption>
                    </figure>
                </template>
            </section>
        </div>

        <footer class="ie-foot">
            <p v-if="problem" class="ie-error" role="alert">{{ t(`image_editor.errors.${problem}`) }}</p>
            <div v-else-if="saving" class="ie-progress" role="status">
                <span>{{ t('image_editor.uploading') }} <bdi dir="ltr">{{ progress }}%</bdi></span>
                <progress max="100" :value="progress" :aria-label="t('image_editor.uploading')"></progress>
            </div>
            <div class="ie-actions">
                <button type="button" class="btn btn-ghost" @click="cancel">{{ t('image_editor.cancel') }}</button>
                <button type="button" class="btn btn-accent" :disabled="!source || loading || saving" @click="save">{{ problem && source ? t('image_editor.retry') : t('image_editor.save') }}</button>
            </div>
        </footer>
    </dialog>
</template>

<style scoped>
.ie { width: min(860px, calc(100vw - 32px)); max-width: none; max-height: calc(100dvh - 32px); margin: auto; padding: 0; border: 0; border-radius: 16px;
    background: var(--card, #fff); color: var(--body, #5a4d3d); overflow: hidden; text-align: start; font-size: 15px; outline: none; }
.ie[open] { display: flex; flex-direction: column; }
.ie::backdrop { background: rgba(10, 12, 20, .5); }
.ie p { margin: 0; }
.ie-head { flex: none; display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; padding: 14px 20px; border-bottom: 1px solid var(--line, #ece5d9); }
.ie-head h2 { margin: 0; font-size: 18px; font-weight: 700; color: var(--ink, #2a1e14); }
.ie-head p { font-size: 13.5px; color: var(--muted, #8a7c68); }
.ie-body { flex: 1; min-height: 0; display: grid; grid-template-columns: minmax(0, 1fr) 340px; overflow-y: auto; overscroll-behavior: contain; }
.ie-edit { padding: 20px; display: flex; flex-direction: column; gap: 12px; min-width: 0; }
.ie-previews { padding: 20px; background: var(--page, #f8f5ef); border-inline-start: 1px solid var(--line, #ece5d9); display: flex; flex-direction: column; gap: 14px; min-width: 0; }
.ie-previews h3 { margin: 0; font-size: 15px; font-weight: 700; color: var(--ink, #2a1e14); }
.ie-previews figure { margin: 0; }
.ie-previews figcaption { margin-top: 6px; font-size: 13px; color: var(--muted, #8a7c68); }
.ie-previews small { display: block; font-size: 12.5px; }

.ie-empty { display: grid; place-items: center; min-height: 220px; border-radius: 12px; background: var(--page, #f8f5ef); }
/* As wide as there is room for, and never taller than 340px. */
.ie-stage { position: relative; width: min(100%, calc(340px * var(--shape))); margin-inline: auto; overflow: hidden; border-radius: 4px; cursor: grab; touch-action: none; user-select: none;
    background: repeating-conic-gradient(#dcdcdc 0 25%, #fff 0 50%) 0 0 / 20px 20px; }
.ie-stage:active { cursor: grabbing; }
.ie-stage.is-fixed { cursor: default; touch-action: auto; }
.ie-stage:focus-visible { outline: 3px solid var(--accent, #f89a06); outline-offset: 2px; }
.ie-stage img { position: absolute; max-width: none; pointer-events: none; }
.ie-safe, .ie-circle { position: absolute; box-sizing: border-box; pointer-events: none; border: 2px dashed #fff; box-shadow: 0 0 0 1px rgba(0, 0, 0, .55), inset 0 0 0 1px rgba(0, 0, 0, .55); }
.ie-circle { inset: 0; border-radius: 50%; }
.ie-key { display: flex; align-items: center; gap: 8px; font-size: 13.5px; }
.ie-key-mark { width: 18px; height: 14px; border: 2px dashed var(--ink, #2a1e14); }
.ie-hint, .ie-size { font-size: 13.5px; }
.ie-zoom { display: flex; align-items: center; gap: 10px; }
.ie-zoom input { flex: 1; min-width: 0; height: 44px; accent-color: var(--accent, #f89a06); }
.ie-round { flex: none; width: 44px; height: 44px; border: 1px solid var(--line, #ece5d9); border-radius: 50%; background: var(--card, #fff); color: var(--ink, #2a1e14); font-size: 22px; line-height: 1; cursor: pointer; }
.ie-round:disabled { opacity: .45; cursor: not-allowed; }
.ie-tools { display: flex; flex-wrap: wrap; gap: 8px; }
.ie-pick { position: relative; cursor: pointer; }
.ie-pick:focus-within { outline: 2px solid var(--accent, #f89a06); outline-offset: 2px; }
.ie-pick.is-off { opacity: .5; pointer-events: none; }
.ie-warn { display: flex; align-items: flex-start; gap: 8px; padding: 10px 12px; border-radius: 10px; font-size: 13.5px; background: var(--amber-soft, #fbeee0); color: #7a4d0b; }
.ie-warn.is-low { background: var(--red-soft, #fdeeec); color: #a32d20; }
.ie-warn svg { flex: none; margin-top: 2px; }
.ie-note { font-size: 13.5px; }

.ie-devices { display: flex; flex-wrap: wrap; gap: 6px; }
.ie-devices button { min-height: 36px; padding: 0 12px; border: 1px solid var(--line, #ece5d9); border-radius: 999px; background: var(--card, #fff); color: var(--body, #5a4d3d); font: inherit; font-size: 13.5px; cursor: pointer; }
.ie-devices button.on { background: var(--ink, #2a1e14); border-color: var(--ink, #2a1e14); color: #fff; }
.ie-devices button:focus-visible, .ie-round:focus-visible { outline: 3px solid var(--accent, #f89a06); outline-offset: 2px; }

.ie-foot { flex: none; display: flex; flex-wrap: wrap; align-items: center; gap: 8px 16px; padding: 12px 20px; border-top: 1px solid var(--line, #ece5d9); }
.ie-actions { display: flex; gap: 8px; margin-inline-start: auto; }
.ie-error { flex: 1 1 260px; color: #a32d20; font-size: 14px; }
.ie-progress { flex: 1 1 200px; font-size: 13.5px; }
.ie-progress progress { display: block; width: 100%; height: 6px; margin-top: 4px; accent-color: var(--accent, #f89a06); }
.ie-sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; opacity: 0; }

@media (max-width: 760px) {
    .ie { width: 100vw; height: 100dvh; max-height: none; border-radius: 0; }
    .ie-body { grid-template-columns: minmax(0, 1fr); align-content: start; }
    .ie-edit, .ie-previews { padding: 16px; }
    .ie-previews { border-inline-start: 0; border-top: 1px solid var(--line, #ece5d9); }
    .ie-stage { width: min(100%, calc(300px * var(--shape))); }
    .ie-devices button { min-height: 44px; }
    .ie-head, .ie-foot { padding-inline: 16px; }
}
</style>
