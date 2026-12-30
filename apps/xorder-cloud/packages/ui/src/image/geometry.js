// The crop arithmetic. The dialog, its previews and the saved file all use these
// functions, so what the owner sees is what is cut. No DOM here.
//
// A crop is { x, y, w, h } in pixels of the (upright) photo. The dialog keeps it
// as { zoom, cx, cy }: zoom 1 is the largest crop of the wanted shape that fits
// inside the photo; cx, cy is its centre, from 0 to 1. Zoom below 1 is only used
// for logos: the crop is then larger than the photo and the rest is transparent.

export const MAX_ZOOM = 5

const clamp = (v, a, b) => Math.min(Math.max(v, Math.min(a, b)), Math.max(a, b))

/** The whole-photo zoom: below it there would be space on every side. */
export function wholeZoom(src, aspect) {
    const ratio = src.w / src.h
    return Math.min(ratio / aspect, aspect / ratio)
}

/** Smallest zoom. A logo may shrink until its corners fit inside a circle. */
export function minZoom(src, aspect, mode) {
    if (mode !== 'pad') return 1
    return Math.min(src.w, src.h) / Math.hypot(src.w, src.h)
}

export function cropRect(src, aspect, { zoom, cx, cy }) {
    const w = Math.min(src.w, src.h * aspect) / zoom
    const h = w / aspect
    return { x: cx * src.w - w / 2, y: cy * src.h - h / 2, w, h }
}

/** Keeps the crop on the photo, or the whole photo in the crop when it is smaller. */
export function clampState(src, aspect, mode, state) {
    const zoom = clamp(state.zoom, minZoom(src, aspect, mode), MAX_ZOOM)
    const { w, h } = cropRect(src, aspect, { zoom, cx: 0.5, cy: 0.5 })
    return {
        zoom,
        cx: clamp(state.cx, w / 2 / src.w, 1 - w / 2 / src.w),
        cy: clamp(state.cy, h / 2 / src.h, 1 - h / 2 / src.h),
    }
}

/** Where the dialog opens: the centre, and for a logo the whole artwork. */
export function startState(src, aspect, mode) {
    return { zoom: mode === 'pad' ? wholeZoom(src, aspect) : 1, cx: 0.5, cy: 0.5 }
}

/**
 * Fits a w x h picture in a frame the way CSS object-fit does, centred.
 * With `cover` the result is larger than the frame and the frame cuts it.
 */
export function fitBox(w, h, frame, fit = 'cover') {
    const scale = (fit === 'contain' ? Math.min : Math.max)(frame.w / w, frame.h / h)
    return { left: (frame.w - w * scale) / 2, top: (frame.h - h * scale) / 2, width: w * scale, height: h * scale }
}

/**
 * Where to draw the photo so a frame shows exactly what it will show once the
 * crop is saved: `box` is the saved picture inside the frame, `photo` is the
 * original inside `box`. Both clip.
 */
export function placeInFrame(src, crop, frame, fit = 'cover') {
    const box = fitBox(crop.w, crop.h, frame, fit)
    const scale = box.width / crop.w
    return { box, photo: { left: -crop.x * scale, top: -crop.y * scale, width: src.w * scale, height: src.h * scale } }
}

/** The part of a saved picture a cover frame of this shape keeps, from 0 to 1. */
export function visiblePart(aspect, ratio) {
    const w = Math.min(1, ratio / aspect)
    const h = Math.min(1, aspect / ratio)
    return { x: (1 - w) / 2, y: (1 - h) / 2, w, h }
}

/** The part every cover frame keeps, whatever the screen. Null when nothing is cut. */
export function safeArea(aspect, frames) {
    const ratios = frames.filter((f) => f.fit !== 'contain').flatMap((f) => f.ratios || [f.w / f.h])
    if (!ratios.length) return null
    const parts = ratios.map((r) => visiblePart(aspect, r))
    const w = Math.min(...parts.map((p) => p.w))
    const h = Math.min(...parts.map((p) => p.h))
    return w > 0.995 && h > 0.995 ? null : { x: (1 - w) / 2, y: (1 - h) / 2, w, h }
}

/** Width in pixels a saved picture of this shape needs to fill the frame at `density`. */
export function widthFor(aspect, frame, density) {
    return fitBox(aspect, 1, frame, frame.fit).width * density
}

// A rare worst case is previewed, but asking every owner for a photo big enough
// for it would warn about photos that look right almost everywhere.
const usual = (frames) => frames.filter((f) => !f.rare)

/** The size to advise: the sharpest any frame can use, up to what the server keeps. */
export function advisedSize(aspect, frames, screens, max) {
    if (!frames.length) return null
    const wanted = Math.max(...usual(frames).map((f) => widthFor(aspect, f, screens[f.device].density)))
    const w = Math.min(wanted, max, max * aspect)
    return { w: Math.ceil(w), h: Math.ceil(w / aspect) }
}

/**
 * 'low': some frame has to stretch the picture even on an ordinary screen.
 * 'soft': less than advised, so not at its sharpest on a good screen.
 */
export function sharpness(cropWidth, aspect, frames, advised) {
    if (!frames.length || !advised) return 'good'
    if (cropWidth < Math.max(...usual(frames).map((f) => widthFor(aspect, f, 1)))) return 'low'
    return cropWidth < advised.w * 0.75 ? 'soft' : 'good'
}

/** Pixels to save: the crop's own, never enlarged, long side at most `max`. */
export function outputSize(crop, max) {
    const scale = Math.min(1, max / Math.max(crop.w, crop.h))
    return { w: Math.max(1, Math.round(crop.w * scale)), h: Math.max(1, Math.round(crop.h * scale)) }
}
