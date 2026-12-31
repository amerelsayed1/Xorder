import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createApp, h, nextTick, ref } from 'vue'
import * as vueI18n from 'vue-i18n'
import { i18n } from '../i18n/index.js'
import * as geometry from './geometry.js'
import * as placements from './placements.js'
import * as source from './source.js'
import * as editorModule from './useImageEditor.js'
import * as uploadModule from '../composables/useImageUpload.js'
import { component } from './testing.js'
import editorCode from './ImageEditor.vue?raw'
import uploaderCode from '../ImageUploader.vue?raw'
import previewCode from './FramePreview.vue?raw'

// The real components and the real editor logic; only the file reading, the
// canvas and the network are replaced.
let io
let upload
const useImageEditor = (options) => editorModule.useImageEditor({ ...options, io })
const Icon = { props: ['name'], render: () => h('i') }
const FramePreview = component(previewCode, { 'vue-i18n': vueI18n, './geometry.js': geometry })
const ImageEditor = component(editorCode, {
    'vue-i18n': vueI18n, '../Icon.vue': { default: Icon }, './FramePreview.vue': { default: FramePreview },
    './useImageEditor.js': { useImageEditor }, './source.js': source, './placements.js': placements,
})
const ImageUploader = component(uploaderCode, {
    'vue-i18n': vueI18n, './composables/useImageUpload': uploadModule, './image/ImageEditor.vue': { default: ImageEditor }, './image/source.js': source,
})

const photo = (over = {}) => ({ w: 3000, h: 2000, transparent: false, preview: 'blob:p', image: {}, close: vi.fn(), ...over })
const file = (name = 'a.jpg') => new File(['x'], name, { type: 'image/jpeg' })
const settle = async () => { for (let i = 0; i < 8; i++) { await Promise.resolve(); await nextTick() } }
const words = (locale = 'en') => i18n.global.getLocaleMessage(locale).image_editor

let app
let host
function mount(Component, props) {
    host = document.createElement('div')
    document.body.append(host)
    app = createApp({ render: () => h(Component, props) })
    app.use(i18n)
    app.mount(host)
}
const $ = (selector) => host.querySelector(selector)
const button = (text) => [...host.querySelectorAll('button')].find((b) => b.textContent.trim() === text || b.getAttribute('aria-label') === text)
const key = (el, k, more = {}) => el.dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, ...more }))
const left = () => parseFloat($('.ie-stage img').style.left)

beforeEach(() => {
    i18n.global.locale.value = 'en'
    upload = { progress: ref(0), error: ref(''), uploadFile: vi.fn(async () => '/storage/items/new.webp') }
    io = { open: vi.fn(async () => photo()), render: vi.fn(async () => file('image.webp')), upload }
})
afterEach(() => {
    app?.unmount()
    host?.remove()
})

describe('the crop dialog', () => {
    const open = async (over = {}) => {
        const on = { onDone: vi.fn(), onCancel: vi.fn() }
        mount(ImageEditor, { file: file(), folder: 'items', ...on, ...over })
        await settle()
        return on
    }

    it('is a named dialog, starts on the photo, and has its words in Arabic', async () => {
        i18n.global.locale.value = 'ar'
        await open()
        const dialog = $('dialog')
        expect($(`#${CSS.escape(dialog.getAttribute('aria-labelledby'))}`).textContent).toBe('تعديل الصورة')
        expect(document.activeElement).toBe($('.ie-stage'))
        for (const label of ['تكبير', 'تصغير', 'إعادة ضبط', 'إلغاء', 'حفظ']) expect(button(label), label).toBeTruthy()
        expect($('.ie-previews h3').textContent).toBe('معاينة')
    })

    it('never mirrors the photo: the stage is left to right in both languages', async () => {
        i18n.global.locale.value = 'ar'
        await open()
        expect($('.ie-stage').getAttribute('dir')).toBe('ltr')
        const before = left()
        key($('.ie-stage'), 'ArrowRight')
        await nextTick()
        expect(left()).toBeGreaterThan(before)
    })

    it('moves, zooms and resets from the keyboard', async () => {
        await open()
        const start = $('.ie-stage img').getAttribute('style')
        key($('.ie-stage'), '+')
        key($('.ie-stage'), 'ArrowDown')
        await nextTick()
        expect($('.ie-stage img').getAttribute('style')).not.toBe(start)
        key($('.ie-stage'), '0')
        await nextTick()
        expect($('.ie-stage img').getAttribute('style')).toBe(start)
    })

    it('drags with one pointer and pinches with two', async () => {
        await open()
        const stage = $('.ie-stage')
        stage.getBoundingClientRect = () => ({ left: 0, top: 0, width: 400, height: 300 })
        const point = (type, pointerId, clientX, clientY) => {
            const e = new MouseEvent(type, { clientX, clientY, bubbles: true })
            Object.defineProperty(e, 'pointerId', { value: pointerId })
            stage.dispatchEvent(e)
        }
        const before = left()
        point('pointerdown', 1, 200, 150)
        point('pointermove', 1, 180, 150)
        await nextTick()
        // 20 of 400 pixels: the photo moves by 5% of the box.
        expect(left() - before).toBeCloseTo(-5, 3)
        const width = parseFloat(stage.querySelector('img').style.width)
        point('pointerdown', 2, 220, 150)
        point('pointermove', 2, 260, 150)
        await nextTick()
        expect(parseFloat(stage.querySelector('img').style.width)).toBeCloseTo(width * 2, 3)
        point('pointerup', 1, 0, 0)
        point('pointerup', 2, 0, 0)
        const rest = left()
        point('pointermove', 1, 10, 10)
        await nextTick()
        expect(left()).toBe(rest)
    })

    it('Escape and Cancel change nothing, and the sheet behind does not hear Escape', async () => {
        const behind = vi.fn()
        document.addEventListener('keydown', behind)
        const on = await open()
        key($('.ie-stage'), 'Escape')
        document.removeEventListener('keydown', behind)
        expect(on.onCancel).toHaveBeenCalledTimes(1)
        expect(behind).not.toHaveBeenCalled()
        expect(on.onDone).not.toHaveBeenCalled()
        expect(upload.uploadFile).not.toHaveBeenCalled()
    })

    it('keeps Tab inside', async () => {
        await open()
        const stops = [...host.querySelectorAll('button, input, [tabindex="0"]')].filter((el) => !el.disabled)
        stops.at(-1).focus()
        key(stops.at(-1), 'Tab')
        expect(document.activeElement).toBe(stops[0])
        key(stops[0], 'Tab', { shiftKey: true })
        expect(document.activeElement).toBe(stops.at(-1))
    })

    it('uploads once however often Save is pressed, then answers', async () => {
        let finish
        upload.uploadFile.mockImplementation(() => new Promise((r) => { finish = r }))
        const on = await open()
        const save = button('Save')
        save.click()
        save.click()
        await settle()
        expect(save.disabled).toBe(true)
        expect($('progress')).toBeTruthy()
        save.click()
        expect(upload.uploadFile).toHaveBeenCalledTimes(1)
        finish('/storage/items/new.webp')
        await settle()
        expect(on.onDone).toHaveBeenCalledTimes(1)
        expect(on.onDone.mock.calls[0][0]).toMatchObject({ url: '/storage/items/new.webp', state: { zoom: 1, cx: 0.5, cy: 0.5 } })
    })

    it('stays open after a failed upload, says why, and retries the same cut', async () => {
        upload.uploadFile.mockImplementationOnce(async () => { upload.error.value = 'network'; throw new Error('Network Error') })
        const on = await open()
        button('Save').click()
        await settle()
        expect($('[role="alert"]').textContent).toBe(words().errors.network)
        expect(on.onDone).not.toHaveBeenCalled()
        button('Try again').click()
        await settle()
        expect(io.render).toHaveBeenCalledTimes(1)
        expect(on.onDone).toHaveBeenCalledTimes(1)
    })

    it('Cancel during an upload stops it, and a late answer is dropped', async () => {
        let finish
        let signal
        upload.uploadFile.mockImplementation((f, folder, s) => { signal = s; return new Promise((r) => { finish = r }) })
        const on = await open()
        button('Save').click()
        await settle()
        ;[...host.querySelectorAll('.ie-actions button')][0].click()
        expect(signal.aborted).toBe(true)
        finish('/late.webp')
        await settle()
        expect(on.onDone).not.toHaveBeenCalled()
        expect(on.onCancel).toHaveBeenCalledTimes(1)
    })

    it('a damaged file shows the reason and cannot be saved', async () => {
        io.open.mockRejectedValue(Object.assign(new Error(), { code: 'corrupt' }))
        await open()
        expect($('[role="alert"]').textContent).toBe(words().errors.corrupt)
        expect(button('Save').disabled).toBe(true)
    })

    it('a bad replacement keeps the photo being edited', async () => {
        await open()
        key($('.ie-stage'), '+')
        await nextTick()
        const before = $('.ie-stage img').getAttribute('style')
        io.open.mockRejectedValue(Object.assign(new Error(), { code: 'gif' }))
        const input = $('input[type="file"]')
        Object.defineProperty(input, 'files', { value: [file('b.gif')] })
        input.dispatchEvent(new Event('change'))
        await settle()
        expect($('[role="alert"]').textContent).toBe(words().errors.gif)
        expect($('.ie-stage img').getAttribute('style')).toBe(before)
    })

    it('warns about a small photo and gives the best size', async () => {
        io.open.mockResolvedValue(photo({ w: 400, h: 300 }))
        await open()
        expect($('.ie-warn').textContent).toContain(words().low)
        expect($('.ie-size').textContent).toMatch(/1627 × 1220.*400 × 300/)
    })

    it('the popup photo is whole: nothing to move, nothing cut', async () => {
        io.open.mockResolvedValue(photo({ w: 1000, h: 2000 }))
        await open({ placement: 'popup' })
        expect($('input[type="range"]')).toBeNull()
        button('Save').click()
        await settle()
        expect(io.render.mock.calls[0][1]).toEqual({ x: 0, y: 0, w: 1000, h: 2000 })
    })

    it('does not promise a preview where guests see nothing', async () => {
        await open({ folder: 'categories' })
        expect($('.ie-previews').textContent).toContain(words().not_shown)
        expect($('.ie-hint').textContent).toBe(words().stage)
        expect(host.querySelectorAll('figure')).toHaveLength(0)
    })

    it('draws every phone and computer frame of a product', async () => {
        await open()
        const names = () => [...host.querySelectorAll('figcaption')].map((c) => c.textContent)
        expect(names()).toEqual(['Menu', 'Item details', expect.stringContaining('short window'), 'Cart', 'Offer with several items'])
        button('Computer').click()
        await nextTick()
        expect(names()).toEqual(['Menu', 'Item details', expect.stringContaining('many options')])
    })
})

describe('the uploader around it', () => {
    async function pick(props) {
        const update = vi.fn()
        mount(ImageUploader, { modelValue: '/old.webp', folder: 'items', 'onUpdate:modelValue': update, ...props })
        const input = $('.iu-file')
        Object.defineProperty(input, 'files', { value: [file()] })
        input.dispatchEvent(new Event('change'))
        await settle()
        return update
    }

    it('changes nothing until Save, and nothing at all on Cancel', async () => {
        const update = await pick()
        expect($('dialog')).toBeTruthy()
        expect(update).not.toHaveBeenCalled()
        button('Cancel').click()
        await settle()
        expect($('dialog')).toBeNull()
        expect(update).not.toHaveBeenCalled()
        expect($('.iu-thumb').getAttribute('src')).toBe('/old.webp')
    })

    it('hands the new address to the form, which still decides', async () => {
        const update = await pick()
        button('Save').click()
        await settle()
        expect(update.mock.calls).toEqual([['/storage/items/new.webp']])
        expect($('dialog')).toBeNull()
        expect(host.contains(document.activeElement)).toBe(true)
    })

    it('keeps the old picture when the upload fails', async () => {
        upload.uploadFile.mockImplementation(async () => { upload.error.value = 'refused'; throw new Error() })
        const update = await pick()
        button('Save').click()
        await settle()
        button('Cancel').click()
        await settle()
        expect(update).not.toHaveBeenCalled()
        expect($('.iu-thumb').getAttribute('src')).toBe('/old.webp')
    })

    it('still takes a pasted link, without the dialog', async () => {
        const update = vi.fn()
        mount(ImageUploader, { modelValue: '', 'onUpdate:modelValue': update })
        $('.iu-link').click()
        await nextTick()
        const input = $('.iu-url input')
        const type = (v) => { input.value = v; input.dispatchEvent(new Event('input')) }
        type('nonsense')
        $('.iu-url .btn-accent').click()
        await nextTick()
        expect($('[role="alert"]').textContent).toBe(words().errors.url_invalid)
        type('https://example.com/a.jpg')
        $('.iu-url .btn-accent').click()
        expect(update.mock.calls).toEqual([['https://example.com/a.jpg']])
        expect($('dialog')).toBeNull()
    })

    it('offers nothing when it is read only', () => {
        mount(ImageUploader, { modelValue: '/old.webp', disabled: true })
        expect($('input')).toBeNull()
        expect($('button')).toBeNull()
    })
})
