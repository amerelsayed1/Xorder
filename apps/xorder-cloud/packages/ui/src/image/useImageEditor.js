// The crop dialog's behaviour, apart from its looks: open a file, move and zoom,
// then cut and upload once. `io` is replaced in the tests.

import { computed, onScopeDispose, reactive, ref, shallowRef } from 'vue'
import { useImageUpload } from '../composables/useImageUpload.js'
import { MAX_ZOOM, advisedSize, clampState, cropRect, minZoom, outputSize, safeArea, sharpness, startState } from './geometry.js'
import { LIMITS, openImage, renderCrop } from './source.js'
import { PLACEMENTS, SCREENS } from './placements.js'

export function useImageEditor({ placement, folder, io = {} }) {
    const open = io.open || openImage
    const render = io.render || renderCrop
    const upload = io.upload || useImageUpload()

    const spec = PLACEMENTS[placement]
    const source = shallowRef(null)
    const state = reactive({ zoom: 1, cx: 0.5, cy: 0.5 })
    const loading = ref(false)
    const saving = ref(false)
    const problem = ref('') // a key of image_editor.errors
    let ticket = 0 // the newest file wins when one is replaced while opening
    let stop = null // aborts the running upload
    let cut = null // { key, file }: the cut picture, kept so Retry does not redo it

    const whole = spec.mode === 'whole'
    const aspect = computed(() => (whole && source.value ? source.value.w / source.value.h : spec.aspect || 1))
    const crop = computed(() => source.value && cropRect(source.value, aspect.value, state))
    const zoomRange = computed(() => (source.value ? { min: minZoom(source.value, aspect.value, spec.mode), max: MAX_ZOOM } : { min: 1, max: MAX_ZOOM }))
    const safe = computed(() => (whole ? null : safeArea(aspect.value, spec.frames)))
    const advised = computed(() => advisedSize(aspect.value, spec.frames, SCREENS, LIMITS.side))
    const saved = computed(() => crop.value && outputSize(crop.value, LIMITS.side))
    const quality = computed(() => (crop.value ? sharpness(crop.value.w, aspect.value, spec.frames, advised.value) : 'good'))

    const set = (next) => {
        if (source.value) Object.assign(state, clampState(source.value, aspect.value, spec.mode, { ...state, ...next }))
    }

    function closeSource() {
        source.value?.close?.()
        source.value = null
        cut = null
    }

    async function load(file, start) {
        const mine = ++ticket
        loading.value = true
        problem.value = ''
        try {
            const opened = await open(file)
            if (mine !== ticket) return opened.close?.()
            closeSource()
            source.value = opened
            Object.assign(state, startState(opened, aspect.value, spec.mode))
            if (start) set(start)
        } catch (e) {
            // A bad replacement leaves the picture that was being edited in place.
            if (mine === ticket) problem.value = e?.code || 'corrupt'
        } finally {
            if (mine === ticket) loading.value = false
        }
    }

    const canEdit = computed(() => !!source.value && !whole && !saving.value && !loading.value)

    /** Moves the photo by a share of the crop's own size, as a finger would. */
    function pan(dx, dy) {
        if (!canEdit.value) return
        set({ cx: state.cx - (dx * crop.value.w) / source.value.w, cy: state.cy - (dy * crop.value.h) / source.value.h })
    }

    /** Zooms; the point (px, py) of the crop, 0 to 1, stays where it is. */
    function zoomTo(zoom, px = 0.5, py = 0.5) {
        if (!canEdit.value) return
        const src = source.value
        const before = crop.value
        const next = clampState(src, aspect.value, spec.mode, { ...state, zoom }).zoom
        const after = cropRect(src, aspect.value, { zoom: next, cx: 0, cy: 0 })
        set({
            zoom: next,
            cx: (before.x + before.w * px - after.w * (px - 0.5)) / src.w,
            cy: (before.y + before.h * py - after.h * (py - 0.5)) / src.h,
        })
    }

    function reset() {
        if (canEdit.value) set(startState(source.value, aspect.value, spec.mode))
    }

    /** Cuts and uploads. Returns the address, or null when it failed or was stopped. */
    async function save() {
        if (saving.value || loading.value || !source.value) return null
        saving.value = true
        problem.value = ''
        const run = new AbortController()
        stop = run
        try {
            const key = JSON.stringify(crop.value)
            if (cut?.key !== key) cut = { key, file: await render(source.value, crop.value) }
            if (run.signal.aborted) return null
            const url = await upload.uploadFile(cut.file, folder, run.signal)
            return run.signal.aborted ? null : url
        } catch (e) {
            if (!run.signal.aborted) problem.value = e?.code && !e.isAxiosError ? e.code : upload.error.value || 'upload_failed'
            return null
        } finally {
            saving.value = false
            stop = null
        }
    }

    /** Stops whatever is running and lets go of the file. Nothing is saved. */
    function dispose() {
        ticket++
        stop?.abort()
        closeSource()
    }
    onScopeDispose(dispose)

    return {
        spec, whole, source, state, crop, aspect, zoomRange, safe, advised, saved, quality,
        loading, saving, problem, progress: upload.progress, canEdit,
        load, pan, zoomTo, reset, save, dispose,
    }
}
