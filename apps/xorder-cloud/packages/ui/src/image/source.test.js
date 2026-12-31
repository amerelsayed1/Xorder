import { afterEach, describe, expect, it, vi } from 'vitest'
import { i18n } from '../i18n/index.js'
import { uploadErrorCode } from '../composables/useImageUpload.js'
import { LIMITS, MAX_FILE, checkFile, openImage, renderCrop, sniff } from './source.js'

const bytes = (...parts) => new Uint8Array(parts.flatMap((p) => (typeof p === 'string' ? [...p].map((c) => c.charCodeAt(0)) : p)))
const file = (content, name = 'x.jpg', type = 'image/jpeg') => new File([content], name, { type })
const JPEG = bytes([0xff, 0xd8, 0xff, 0xe1], 'xxxxxxxxxxxx')
const PNG = bytes([0x89], 'PNG', [13, 10, 26, 10])
const box = (brand) => bytes([0, 0, 0, 32], 'ftyp', brand, [0, 0, 0, 0], 'mif1')

afterEach(() => {
    vi.restoreAllMocks()
    vi.unstubAllGlobals()
})

describe('which files may be edited', () => {
    it('goes by the content, not the name', () => {
        expect(sniff(JPEG)).toBe('jpeg')
        expect(sniff(PNG)).toBe('png')
        expect(sniff(bytes('RIFF', [1, 2, 3, 4], 'WEBPVP8X'))).toBe('webp')
        expect(sniff(box('avif'))).toBe('avif')
        expect(sniff(box('heic'))).toBe('heic')
        expect(sniff(bytes('GIF89a'))).toBe('gif')
        expect(sniff(bytes('<svg onload=x>'))).toBeNull()
        expect(sniff(bytes('%PDF-1.7'))).toBeNull()
    })

    it.each([
        ['a GIF named .jpg', file(bytes('GIF89a......')), 'gif'],
        ['an iPhone HEIC', file(box('heic')), 'heic'],
        ['a PDF named .png', file(bytes('%PDF-1.7')), 'not_image'],
        ['an empty file', file(''), 'corrupt'],
    ])('refuses %s', async (_, f, code) => {
        await expect(checkFile(f)).rejects.toMatchObject({ code })
    })

    it('refuses a huge file without reading it', async () => {
        const huge = { size: MAX_FILE + 1, slice: vi.fn() }
        await expect(checkFile(huge)).rejects.toMatchObject({ code: 'file_too_big' })
        expect(huge.slice).not.toHaveBeenCalled()
    })

    it('takes a photo over 4 MB: it is cut and compressed before it is sent', async () => {
        const big = { size: 12 * 1024 * 1024, slice: () => new Blob([JPEG]) }
        await expect(checkFile(big)).resolves.toBe('jpeg')
    })
})

describe('opening the file', () => {
    // A browser says a cut-off photo has loaded; only createImageBitmap refuses it.
    function browser({ w = 3000, h = 2000, strict = async () => ({ close() {} }) } = {}) {
        const revoked = vi.fn()
        vi.stubGlobal('URL', Object.assign(function () {}, { createObjectURL: () => 'blob:x', revokeObjectURL: revoked }))
        vi.stubGlobal('Image', class { naturalWidth = w; naturalHeight = h; set src(_) { queueMicrotask(() => this.onload()) } })
        vi.stubGlobal('createImageBitmap', strict)
        vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ drawImage() {}, getImageData: () => ({ data: [0, 0, 0, 255] }) })
        vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation((done) => done(new Blob(['x'])))
        return revoked
    }

    it('gives the upright size and lets go of the memory on close', async () => {
        const revoked = browser()
        const opened = await openImage(file(JPEG))
        expect(opened).toMatchObject({ w: 3000, h: 2000, transparent: false })
        opened.close()
        expect(revoked).toHaveBeenCalledTimes(2)
    })

    it('refuses a photo that is cut off part way', async () => {
        const revoked = browser({ strict: async () => { throw new DOMException('x', 'InvalidStateError') } })
        await expect(openImage(file(JPEG))).rejects.toMatchObject({ code: 'corrupt' })
        expect(revoked).toHaveBeenCalled()
    })

    it('keeps a good photo when the browser cannot run that check', async () => {
        browser({ strict: async () => { throw new TypeError('no options here') } })
        expect(await openImage(file(JPEG))).toMatchObject({ w: 3000, h: 2000 })
    })

    it('refuses more than 10,000 pixels on a side, like the server', async () => {
        browser({ w: 10001, h: 10 })
        await expect(openImage(file(JPEG))).rejects.toMatchObject({ code: 'too_many_pixels' })
    })
})

describe('writing the crop', () => {
    // jsdom has no canvas: this one records what it was asked to do.
    function fakeCanvas(answer) {
        const calls = []
        const ctx = { drawImage: (...a) => calls.push(a), getImageData: () => ({ data: [] }) }
        vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue(ctx)
        vi.spyOn(HTMLCanvasElement.prototype, 'toBlob').mockImplementation(function (done, type, q) { done(answer({ w: this.width, h: this.height, type, q })) })
        return calls
    }
    const blob = (type, size = 10) => ({ type, size })
    const src = { image: 'IMG', w: 8000, h: 6000, transparent: false }

    it('draws a large photo straight at the saved size', async () => {
        const calls = fakeCanvas((c) => blob(c.type))
        const out = await renderCrop(src, { x: 4000, y: 0, w: 4000, h: 3000 })
        expect(calls[0]).toEqual(['IMG', -2000, -0, 4000, 3000])
        expect(out.name).toBe('image.webp')
    })

    it('falls back to JPEG for a photo when the browser cannot write WebP', async () => {
        fakeCanvas((c) => blob(c.type === 'image/webp' ? 'image/png' : c.type))
        expect((await renderCrop(src, { x: 0, y: 0, w: 400, h: 300 })).type).toBe('image/jpeg')
    })

    it('keeps PNG, and so the transparency, for a logo with space around it', async () => {
        fakeCanvas(() => blob('image/png'))
        expect((await renderCrop(src, { x: 0, y: -1000, w: 8000, h: 8000 })).type).toBe('image/png')
    })

    it('makes it smaller until the server would take it', async () => {
        const seen = []
        fakeCanvas((c) => { seen.push(c.w); return blob('image/png', c.w > 1300 ? LIMITS.bytes + 1 : 10) })
        await renderCrop({ ...src, transparent: true }, { x: 0, y: 0, w: 8000, h: 6000 })
        expect(seen).toEqual([2000, 1600, 1280])
    })

    it('says so when the device cannot do it', async () => {
        fakeCanvas(() => null)
        await expect(renderCrop(src, { x: 0, y: 0, w: 400, h: 300 })).rejects.toMatchObject({ code: 'memory' })
    })
})

describe('upload errors', () => {
    it('turns every answer into words we have in both languages', () => {
        const codes = [undefined, 401, 403, 413, 422, 429, 500].map((status) => uploadErrorCode(status ? { response: { status } } : new Error('x')))
        expect(codes).toEqual(['network', 'signed_out', 'not_allowed', 'file_too_big', 'refused', 'busy', 'upload_failed'])
        for (const locale of ['en', 'ar']) {
            const words = i18n.global.getLocaleMessage(locale).image_editor.errors
            for (const code of [...codes, 'corrupt', 'not_image', 'gif', 'heic', 'too_many_pixels', 'memory', 'url_empty', 'url_invalid']) expect(words[code], code).toBeTruthy()
        }
    })
})
