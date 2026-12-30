<script setup>
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { placeInFrame } from './geometry.js'

// One place a guest sees the picture, drawn at its real size in CSS pixels and
// then scaled down as a whole, so the cut, corners and badge keep their true
// proportions. The colours are the guest menu's own, not the dashboard's.
const props = defineProps({
    frame: { type: Object, required: true },
    source: { type: Object, required: true },
    crop: { type: Object, required: true },
    maxWidth: { type: Number, default: 300 },
})
const { t } = useI18n()
const m = (key) => t(`image_editor.mock.${key}`)

const px = (box) => Object.fromEntries(Object.entries(box).map(([k, v]) => [k, `${v}px`]))
// `contain` is given its largest size; the frame then hugs the picture, as an
// <img> with max-width and max-height does.
const size = computed(() => {
    const { w, h, fit, border = 0 } = props.frame
    if (fit !== 'contain') return { w: w - border * 2, h: h - border * 2 }
    const scale = Math.min(w / props.crop.w, h / props.crop.h)
    return props.frame.look === 'popup' ? { w, h: Math.min(h, props.crop.h * (w / props.crop.w)) }
        : { w: props.crop.w * scale, h: props.crop.h * scale }
})
const place = computed(() => placeInFrame(props.source, props.crop, size.value, props.frame.fit))

const EXTRA = { row: 236, cart: 180, details_side: 200, topbar: 190, receipt: 60, qr: 60 }
const outerWidth = computed(() => props.frame.w + (EXTRA[props.frame.look] || 0))
const scale = computed(() => Math.min(1, props.maxWidth / outerWidth.value))
const radius = computed(() => (typeof props.frame.radius === 'number' ? `${props.frame.radius}px` : props.frame.radius || 0))
</script>

<template>
    <!-- Decorative: the caption beside it names the place. -->
    <div class="fp" aria-hidden="true" :style="{ zoom: scale }">
        <div class="fp-scene" :class="[`fp-scene--${frame.look}`, { 'is-phone': frame.device === 'phone' }]" :style="{ width: `${outerWidth}px` }">
            <div class="fp-frame" :style="{ width: `${size.w}px`, height: `${size.h}px`, borderRadius: radius, borderWidth: `${frame.border || 0}px` }" data-frame>
                <div class="fp-box" :style="px(place.box)">
                    <img :src="source.preview" alt="" draggable="false" :style="px(place.photo)" />
                </div>
                <span v-if="['card', 'row', 'details', 'details_side'].includes(frame.look)" class="fp-badge">{{ m('badge') }}</span>
                <span v-if="frame.look === 'details'" class="fp-close">×</span>
                <template v-if="frame.look === 'hero'">
                    <span class="fp-shade"></span>
                    <span class="fp-profile"><i></i><b>{{ m('restaurant') }}</b></span>
                </template>
                <template v-if="frame.look === 'tile'">
                    <span class="fp-tile-shade"></span>
                    <b class="fp-tile-label">{{ m('name') }}</b>
                </template>
            </div>
            <div v-if="['card', 'row', 'cart', 'details_side'].includes(frame.look)" class="fp-text">
                <p class="fp-line"><b>{{ m('name') }}</b><span class="fp-price"><s v-if="frame.look !== 'cart'">{{ m('old_price') }}</s><strong>{{ m('price') }}</strong></span></p>
                <p v-if="frame.look !== 'cart'" class="fp-about">{{ m('about') }}</p>
            </div>
            <div v-else-if="frame.look === 'popup'" class="fp-text">
                <span class="fp-kind">{{ m('offer') }}</span>
                <p class="fp-line"><b>{{ m('name') }}</b><strong class="fp-price">{{ m('price') }}</strong></p>
            </div>
            <b v-else-if="frame.look === 'topbar'" class="fp-brand">{{ m('restaurant') }}</b>
            <b v-else-if="frame.look === 'receipt'" class="fp-receipt-name">{{ m('restaurant') }}</b>
        </div>
    </div>
</template>

<style scoped>
.fp { --cream: #fff8ea; --cream-deep: #f7ecd7; --m-ink: #2d2923; --m-muted: #756e64; --m-line: #eadfce; --m-accent: #f59e0b; --m-price: #b97b0e;
    width: max-content; font-family: 'Tajawal', ui-sans-serif, system-ui, sans-serif; color: var(--m-ink); line-height: 1.4; }
.fp p { margin: 0; }
.fp-scene { box-sizing: border-box; overflow: hidden; }
.fp-frame { position: relative; box-sizing: content-box; overflow: hidden; flex: none; background: var(--cream-deep); border: 0 solid #fff; }
/* Never mirrored: positions inside a frame are physical, in both languages. */
.fp-box { position: absolute; overflow: hidden; }
.fp-box img { position: absolute; max-width: none; user-select: none; }

.fp-scene--card { border: 1px solid var(--m-line); border-radius: 20px; background: #fff; box-sizing: content-box; }
.fp-scene--row { display: flex; align-items: center; border: 1px solid var(--m-line); border-radius: 14px; background: #fff; padding-inline-start: 10px; padding-block: 10px; }
.fp-scene--row .fp-text { flex: 1; min-width: 0; padding: 12px; }
.fp-scene--cart { display: flex; gap: 10px; padding: 12px 0; border-bottom: 1px solid #f1e9dd; background: #fff; }
.fp-scene--cart .fp-text { flex: 1; padding: 0; }
.fp-scene--details { border-radius: 24px 24px 0 0; }
.fp-scene--details_side { display: flex; border-radius: 26px; background: #fff; border: 1px solid var(--m-line); box-sizing: content-box; }
.fp-scene--details_side .fp-text { flex: 1; min-width: 0; padding: 32px 20px; }
.fp-scene--details_side .fp-line { display: block; }
.fp-scene--topbar { display: flex; align-items: center; gap: 11px; padding: 12px; background: #fffdf7; border-bottom: 1px solid #ddceb6; }
.fp-scene--topbar .fp-frame { box-shadow: 0 4px 14px #0000001f; }
.fp-scene--hero_logo { padding: 16px; box-sizing: content-box; background: #3b2f25; }
.fp-scene--info .fp-frame { background: #fff; }
.fp-scene--hero_logo .fp-frame, .fp-scene--topbar .fp-frame, .fp-scene--receipt .fp-frame, .fp-scene--qr .fp-frame { background: transparent; }
.fp-scene--receipt { display: grid; justify-items: center; gap: 10px; padding: 18px; background: #fff; border: 1px solid var(--m-line); filter: grayscale(1); }
.fp-scene--qr { display: grid; place-items: center; padding: 26px; background: repeating-conic-gradient(#222 0 25%, #fff 0 50%) 0 0 / 12px 12px; }
.fp-scene--qr .fp-frame { background: #fff; outline: 6px solid #fff; }
.fp-scene--popup { border: 1px solid var(--m-line); border-radius: 18px; background: #fff; box-sizing: content-box; }

.fp-text { padding: 15px 16px 16px; }
.fp-line { display: flex; align-items: baseline; justify-content: space-between; gap: 10px; font-size: 16px; }
.fp-price { display: inline-flex; align-items: baseline; gap: 7px; direction: ltr; color: var(--m-price); font-size: 15px; white-space: nowrap; }
.fp-price s { color: var(--m-muted); font-size: 11px; }
.fp-about { color: var(--m-muted); font-size: 13px; }
.fp-kind { display: inline-block; padding: 3px 10px; border-radius: 999px; background: var(--m-accent); color: #fff; font-size: 13px; font-weight: 700; }
.fp-brand { font-size: 16px; }
.fp-receipt-name { font-size: 15px; }

.fp-badge { position: absolute; top: 12px; inset-inline-start: 12px; padding: 6px 10px; border-radius: 999px; background: var(--m-accent); color: #fff; font-size: 11px; font-weight: 700; line-height: 1.5; white-space: nowrap; }
/* Phones: a small pill at the bottom of the photo, as in the menu. */
.fp-scene.is-phone .fp-badge { top: auto; bottom: 6px; inset-inline: 0; width: max-content; margin-inline: auto; padding: 3px 7px; font-size: 8px; }
.fp-close { position: absolute; top: 14px; inset-inline-end: 14px; display: grid; place-items: center; width: 38px; height: 38px; border-radius: 50%; background: #fffffff0; font-size: 24px; line-height: 1; }

.fp-shade { position: absolute; inset: 0; background: linear-gradient(90deg, #1a130b4d, #1a130bcc); }
[dir='ltr'] .fp-shade { background: linear-gradient(270deg, #1a130b4d, #1a130bcc); }
.fp-profile { position: absolute; bottom: 38px; inset-inline-start: 46px; display: flex; align-items: center; gap: 20px; color: #fff; font-size: 36px; }
.fp-profile i { width: 106px; height: 106px; box-sizing: border-box; border: 5px solid #fff; border-radius: 50%; background: var(--m-accent); }
.fp-tile-shade { position: absolute; inset: 0; background: linear-gradient(to top, rgba(20, 12, 6, .9), rgba(20, 12, 6, .66) 40%, rgba(20, 12, 6, .24) 70%, rgba(20, 12, 6, .04)); }
.fp-tile-label { position: absolute; inset-inline: 16px; bottom: 14px; color: #fff; font-size: 16px; }
</style>
