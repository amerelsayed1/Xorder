// Reading the chosen file and writing the cropped one, with the browser's own
// canvas. Every problem is a code; the dialog has the words in both languages.

import { outputSize } from './geometry.js'

// What the server accepts (config/platform.php, ImageUploadService). It checks
// again; these only save the owner a wasted upload.
export const LIMITS = { bytes: 4096 * 1024, side: 2000, sourceSide: 10000 }
// Not a server rule: a photo is never this big, and reading it could freeze the page.
export const MAX_FILE = 50 * 1024 * 1024

export const ACCEPT = 'image/jpeg,image/png,image/webp,image/avif'
export const FORMATS = 'JPG · PNG · WebP · AVIF'

export class ImageProblem extends Error {
    constructor(code) {
        super(code)
        this.code = code
    }
}

/** The real type, from the first bytes: a name or a MIME type can be wrong. */
export function sniff(bytes) {
    const text = (from, to) => String.fromCharCode(...bytes.slice(from, to))
    if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'jpeg'
    if (bytes[0] === 0x89 && text(1, 4) === 'PNG') return 'png'
    if (text(0, 4) === 'RIFF' && text(8, 12) === 'WEBP') return 'webp'
    if (text(0, 4) === 'GIF8') return 'gif'
    if (text(4, 8) === 'ftyp') {
        if (/avi[fs]/.test(text(8, 32))) return 'avif'
        if (/hei[cxsm]|hev|mif1|msf1/.test(text(8, 32))) return 'heic'
    }
    return null
}

/** Throws an ImageProblem unless the file is a picture the server takes. */
export async function checkFile(file) {
    if (!file.size) throw new ImageProblem('corrupt')
    if (file.size > MAX_FILE) throw new ImageProblem('file_too_big')
    let bytes
    try {
        bytes = new Uint8Array(await file.slice(0, 32).arrayBuffer())
    } catch {
        throw new ImageProblem('corrupt')
    }
    const type = sniff(bytes)
    if (type === 'gif') throw new ImageProblem('gif')
    if (type === 'heic') throw new ImageProblem('heic')
    if (!type) throw new ImageProblem('not_image')
    return type
}

function canvas(w, h) {
    const el = document.createElement('canvas')
    el.width = w
    el.height = h
    const ctx = el.getContext('2d')
    if (!ctx) throw new ImageProblem('memory')
    ctx.imageSmoothingQuality = 'high'
    return { el, ctx }
}

const toBlob = (el, type, quality) => new Promise((resolve) => el.toBlob(resolve, type, quality))

function hasTransparency(ctx, w, h) {
    const { data } = ctx.getImageData(0, 0, w, h)
    for (let i = 3; i < data.length; i += 4) if (data[i] < 250) return true
    return false
}

/**
 * Opens the file. The browser applies the camera's rotation (EXIF) to the size
 * and to everything drawn, so the rest of the code only sees the upright photo.
 * `preview` is a small still copy: the dialog moves it many times a second.
 */
export async function openImage(file) {
    await checkFile(file)
    const url = URL.createObjectURL(file)
    let previewUrl = ''
    const close = () => {
        URL.revokeObjectURL(url)
        if (previewUrl) URL.revokeObjectURL(previewUrl)
    }
    try {
        const image = new Image()
        await new Promise((resolve, reject) => {
            image.onload = resolve
            image.onerror = () => reject(new ImageProblem('corrupt'))
            image.src = url
        })
        const w = image.naturalWidth
        const h = image.naturalHeight
        if (!w || !h) throw new ImageProblem('corrupt')
        if (Math.max(w, h) > LIMITS.sourceSide) throw new ImageProblem('too_many_pixels')

        // <img> calls a half-downloaded photo loaded and draws it partly blank;
        // createImageBitmap refuses it. Saving a blank picture would be worse.
        if (typeof createImageBitmap === 'function') {
            // InvalidStateError is its word for "cannot decode". Any other failure
            // is the browser lacking this call, which must not refuse a good photo.
            const strict = await createImageBitmap(file, { resizeWidth: 16, resizeHeight: 16 }).catch((e) => e)
            if (strict?.name === 'InvalidStateError') throw new ImageProblem('corrupt')
            strict?.close?.()
        }

        const small = outputSize({ w, h }, 1600)
        const { el, ctx } = canvas(small.w, small.h)
        ctx.drawImage(image, 0, 0, small.w, small.h)
        const transparent = hasTransparency(ctx, small.w, small.h)
        const blob = await toBlob(el, transparent ? 'image/png' : 'image/jpeg', 0.9)
        if (!blob) throw new ImageProblem('memory')
        previewUrl = URL.createObjectURL(blob)
        return { image, w, h, transparent, preview: previewUrl, close }
    } catch (e) {
        close()
        throw e instanceof ImageProblem ? e : new ImageProblem('corrupt')
    }
}

/**
 * Cuts the crop out of the original. Drawn straight at the saved size, so a very
 * large photo never needs a canvas of its own size.
 */
export async function renderCrop(source, crop) {
    const padded = crop.x < -0.5 || crop.y < -0.5 || crop.x + crop.w > source.w + 0.5 || crop.y + crop.h > source.h + 0.5
    const transparent = source.transparent || padded
    let side = LIMITS.side
    // Below 4 MB nearly always at the first try; a detailed PNG may need a smaller one.
    for (let attempt = 0; attempt < 6; attempt++) {
        const size = outputSize(crop, side)
        const { el, ctx } = canvas(size.w, size.h)
        const sx = size.w / crop.w
        const sy = size.h / crop.h
        ctx.drawImage(source.image, -crop.x * sx, -crop.y * sy, source.w * sx, source.h * sy)
        let blob = await toBlob(el, 'image/webp', 0.92)
        // A browser that cannot write WebP answers with a PNG: fine for
        // transparency, needlessly heavy for a photo.
        if (blob && blob.type !== 'image/webp' && !transparent) blob = await toBlob(el, 'image/jpeg', 0.92)
        if (!blob) throw new ImageProblem('memory')
        if (blob.size <= LIMITS.bytes) {
            const ext = { 'image/webp': 'webp', 'image/jpeg': 'jpg', 'image/png': 'png' }[blob.type] || 'webp'
            return new File([blob], `image.${ext}`, { type: blob.type })
        }
        side = Math.round(Math.max(size.w, size.h) * 0.8)
    }
    throw new ImageProblem('file_too_big')
}
