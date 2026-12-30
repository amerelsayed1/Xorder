<script setup>
// Print templates for the QR code builder (docs/features/dynamic-qr, part B).
// A page at exact physical sizes (CSS @page, mm) that the owner prints or
// saves as PDF from the browser (D7, BR-16). Codes are the server's vector
// SVGs in the restaurant's design, encoding each table's CURRENT url
// (BR-17, BR-19). Text follows the menu languages; the browser shapes Arabic
// (BR-18). Outside the dashboard chrome so nothing else ends up on paper.
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute } from 'vue-router'
import api from '@xorder/api-client/api.js'
import ListSkeleton from '@xorder/ui/ListSkeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import XorderLogo from '@xorder/ui/XorderLogo.vue'
import { TEMPLATES, cardsFor, pageCss, paginate, partsFor, sourcesFor, texts, withIdSuffix } from './qrPrint.js'

const { t } = useI18n()
const route = useRoute()

const templateKey = computed(() => (TEMPLATES[route.query.template] ? route.query.template : 'tent_a6'))
const tpl = computed(() => TEMPLATES[templateKey.value])
const copies = computed(() => Math.min(200, Math.max(1, Number(route.query.copies) || 1)))
const tableIds = computed(() => (route.query.tables ? String(route.query.tables).split(',') : null))
// Guest paging per till: ?source=counter&tills=3,4 prints those tills' own codes.
const tillIds = computed(() => (route.query.tills ? String(route.query.tills).split(',') : null))

const loading = ref(true)
const failed = ref(false)
const data = ref(null)

const source = computed(() => {
    const allowed = sourcesFor(templateKey.value, data.value)
    return allowed.includes(route.query.source) ? route.query.source : allowed[0]
})
const lines = computed(() => (data.value ? texts(data.value, data.value.design) : []))
const pages = computed(() => {
    if (!data.value || !source.value) return []
    const cards = cardsFor(source.value, data.value, { tableIds: tableIds.value, tillIds: tillIds.value })
    return paginate(cards, templateKey.value, { copies: source.value === 'tables' ? 1 : copies.value })
})
const brand = computed(() => data.value?.design?.fg || '#000000')
const parts = computed(() => partsFor(data.value?.design, templateKey.value, { hasLogo: !!data.value?.restaurant?.logo_url }))
// Cards are filled with the design's background and written in its code
// colour, so text contrast is the code's own (BR-21).
const cardColours = computed(() => ({
    '--qp-paper': data.value?.design?.bg || '#FFFFFF',
    '--qp-ink': data.value?.design?.fg || '#000000',
}))

let styleEl = null
async function load() {
    loading.value = true
    failed.value = false
    try {
        const res = await api.get('api/dashboard/qr-templates', { params: route.query.inactive ? { include_inactive: 1 } : {} })
        const loaded = res.data.data
        if (tillIds.value) {
            const tills = await api.get('api/dashboard/pager-qr/terminals')
            loaded.tills = tills.data.data.map((t) => ({ id: t.id, name: t.name, svg: t.svg, url: t.join_url }))
        }
        data.value = loaded
    } catch {
        failed.value = true
    } finally {
        loading.value = false
    }
}

onMounted(() => {
    styleEl = document.createElement('style')
    styleEl.textContent = pageCss(templateKey.value)
    document.head.appendChild(styleEl)
    load()
})
onBeforeUnmount(() => styleEl?.remove())

function printPage() {
    window.print()
}

</script>

<template>
    <!-- Outside the dashboard layout: bring the theme tokens and the
         restaurant's brand colour here, or var(--ink)/var(--brand) are empty. -->
    <div class="qp-shell theme-warm" :style="{ '--brand': data?.restaurant?.brand_color || '#111111' }">
        <header class="qp-bar no-print">
            <strong>{{ t(`qrb.t_${templateKey}`) }}</strong>
            <span class="qp-help">{{ t('qrb.print_help') }}</span>
            <button type="button" class="btn btn-dark" :disabled="!pages.length" @click="printPage">{{ t('qrb.print_now') }}</button>
        </header>

        <ListSkeleton v-if="loading" :rows="4" class="no-print" />
        <ErrorState v-else-if="failed" class="no-print" @retry="load" />
        <p v-else-if="!pages.length" class="qp-empty no-print">{{ t('qrb.print_empty') }}</p>

        <section v-for="(page, i) in pages" :key="i" class="qp-page"
                 :style="{ width: `${tpl.page.w}mm`, height: `${tpl.page.h}mm` }"
                 :class="`qp-${tpl.key}`">
            <article v-for="card in page" :key="card.key" class="qp-card"
                     :class="['qp-l-hero', { 'qp-fold': tpl.fold }]"
                     :style="{ width: `${tpl.card.w}mm`, height: `${tpl.card.h}mm`, '--brand': brand, ...cardColours }">
                <!-- A tent folds in half: the top half is printed upside down so
                     both faces read the right way up on the table. -->
                <div v-for="face in (tpl.fold ? ['back', 'front'] : ['front'])" :key="face"
                     class="qp-face" :class="`qp-face-${face}`">
                    <!-- Brand hero, the one print layout (BR-20, D9): the logo is
                         the header. The 5 cm sticker keeps only the table and the code. -->
                    <img v-if="parts.heroLogo" :src="data.restaurant.logo_url" :alt="lines[0]?.name || ''" class="qp-hero-logo" />
                    <div v-if="parts.heroNames" class="qp-hero-names">
                        <div v-for="l in lines" :key="l.lang" :lang="l.lang" :dir="l.dir">{{ l.name }}</div>
                    </div>
                    <div v-if="parts.tagline" class="qp-tagline">
                        <template v-for="l in lines" :key="l.lang"><div v-if="l.tagline" :lang="l.lang" :dir="l.dir">{{ l.tagline }}</div></template>
                    </div>
                    <hr v-if="parts.rules" class="qp-rule" />
                    <div class="qp-code" v-html="face === 'back' ? withIdSuffix(card.svg, 'b') : card.svg"></div>
                    <hr v-if="parts.rules" class="qp-rule" />
                    <div v-if="parts.cta" class="qp-cta">
                        <div v-for="l in lines" :key="l.lang" :lang="l.lang" :dir="l.dir">{{ l.cta }}</div>
                    </div>
                    <!-- The table's own name only, once, at the bottom (D12): no "Table" word, no area. -->
                    <div v-if="card.label" class="qp-table" dir="auto"><bdi>{{ card.label }}</bdi></div>
                    <div v-if="parts.footer" class="qp-footer" :lang="lines[0]?.lang" :dir="lines[0]?.dir">
                        <span>{{ t('qrb.powered_footer', {}, { locale: lines[0]?.lang || 'en' }) }}</span>
                        <XorderLogo class="qp-footer-logo" />
                    </div>
                </div>
            </article>
        </section>
    </div>
</template>

<style scoped>
.qp-shell { background: #e9e9e6; min-height: 100vh; padding: 16px; display: grid; gap: 16px; justify-items: center; }
.qp-bar { position: sticky; top: 0; z-index: 2; width: 100%; max-width: 60rem; display: flex; gap: 12px; align-items: center; flex-wrap: wrap; background: var(--card); border: 1px solid var(--line); border-radius: 12px; padding: 10px 14px; }
.qp-help { flex: 1 1 18rem; font-size: 13px; color: var(--body); }
.qp-empty { color: var(--body); }
.qp-page { background: #fff; color: #111; display: flex; flex-wrap: wrap; align-content: flex-start; justify-content: center; gap: 0; box-shadow: 0 1px 6px rgba(0,0,0,.15); overflow: hidden; break-after: page; page-break-after: always; }
.qp-page:last-child { break-after: auto; page-break-after: auto; }
.qp-sticker_8, .qp-sticker_5, .qp-sheet_a4 { padding-block-start: 8mm; }
.qp-card { display: flex; flex-direction: column; break-inside: avoid; outline: .2mm dashed #bbb; outline-offset: -.1mm; font-family: Cairo, Tajawal, 'Noto Sans Arabic', Arial, sans-serif; background: var(--qp-paper, #fff); color: var(--qp-ink, #111); print-color-adjust: exact; -webkit-print-color-adjust: exact; }
.qp-face { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 1.2mm; padding: 3mm; text-align: center; min-height: 0; }
.qp-fold .qp-face-back { transform: rotate(180deg); border-block-end: .2mm dashed #bbb; }
.qp-table { font-weight: 800; font-size: 5mm; line-height: 1.2; flex: none; }
/* The code takes whatever height the face has left after the names, so a
   tall face (logo + two names + table) shrinks the code instead of pushing
   the frame text off the card. */
.qp-code { flex: 1 1 0; min-height: 0; width: 100%; display: grid; place-items: center; overflow: hidden; }
.qp-code :deep(svg) { max-width: 100%; max-height: 100%; height: 100%; width: auto; display: block; }
.qp-fold .qp-code { max-height: 52mm; }
.qp-sticker_5 .qp-face { padding: 2mm; gap: .8mm; }
.qp-sticker_5 .qp-table { font-size: 3.4mm; }
.qp-cta { font-weight: 700; font-size: 3.6mm; line-height: 1.3; }
/* Brand hero, tagline, rules and footer (BR-20 to BR-23). */
.qp-hero-logo { max-height: 14mm; max-width: 60%; object-fit: contain; flex: none; }
.qp-fold .qp-hero-logo { max-height: 10mm; }
.qp-hero-names { font-weight: 800; font-size: 5mm; line-height: 1.2; }
.qp-tagline { font-weight: 600; font-size: 3mm; letter-spacing: .04em; line-height: 1.3; }
.qp-rule { width: 40%; border: 0; border-top: .3mm solid currentColor; opacity: .6; margin: 0; flex: none; }
.qp-footer { display: flex; align-items: center; justify-content: center; gap: .6em; font-weight: 700; font-size: 2.2mm; letter-spacing: .2em; text-transform: uppercase; line-height: 1; flex: none; }
.qp-footer :deep(.qp-footer-logo) { height: 1.9em !important; }
/* Brand hero, modelled on a client's printed poster (D8): serif capitals for
   the tagline, solid short rules, spaced capitals for the call to action.
   Georgia/Times are system serifs (only Tajawal is self-hosted); Arabic has
   no capitals and keeps its own shaping, so caps apply to Latin text only. */
.qp-l-hero .qp-tagline { font-family: 'Cormorant Garamond', Georgia, 'Times New Roman', serif; font-weight: 400; letter-spacing: .02em; }
.qp-l-hero .qp-tagline :lang(ar) { font-family: inherit; }
.qp-l-hero .qp-rule { width: 32%; border-top-width: .5mm; opacity: 1; }
.qp-l-hero .qp-cta { letter-spacing: .2em; }
.qp-l-hero :is(.qp-tagline, .qp-cta) :lang(en) { text-transform: uppercase; }
.qp-poster_a4 .qp-cta { font-size: 9mm; }
.qp-poster_a4 .qp-code :deep(svg) { max-height: 150mm; }
.qp-poster_a4 .qp-hero-logo { max-height: 45mm; }
.qp-poster_a4 .qp-hero-names { font-size: 12mm; }
.qp-poster_a4 .qp-tagline { font-size: 6mm; }
.qp-poster_a4 .qp-face { gap: 5mm; padding: 14mm; }
.qp-poster_a4 .qp-footer { font-size: 4.6mm; }
.qp-poster_a4.qp-page .qp-l-hero .qp-face { gap: 7mm; padding: 9mm 14mm 16mm; }
.qp-poster_a4 .qp-l-hero .qp-hero-logo { max-height: 38mm; max-width: 105mm; }
.qp-poster_a4 .qp-l-hero .qp-tagline { font-size: 10mm; line-height: 1.15; }
/* The code hangs under the first rule, as on the client's poster, and its
   modules (not counting the quiet zone) come out about 95 mm wide. */
.qp-poster_a4 .qp-l-hero .qp-code { place-items: start center; padding-block-start: 9mm; }
.qp-poster_a4 .qp-l-hero .qp-code :deep(svg) { max-height: 110mm; }
.qp-poster_a4 .qp-l-hero .qp-cta { font-size: 5.8mm; }
.qp-poster_a4 .qp-l-hero .qp-footer { margin-block-start: 4mm; font-size: 5mm; letter-spacing: .3em; }
.qp-poster_a5 .qp-hero-logo { max-height: 30mm; }
.qp-poster_a5 .qp-tagline { font-size: 4.5mm; }
.qp-poster_a5 .qp-face { gap: 3.5mm; padding: 10mm; }
.qp-poster_a5 .qp-footer { font-size: 3.3mm; }
.qp-poster_a5.qp-page .qp-l-hero .qp-face { gap: 5mm; padding: 6mm 10mm 11mm; }
.qp-poster_a5 .qp-l-hero .qp-hero-logo { max-height: 27mm; max-width: 74mm; }
.qp-poster_a5 .qp-l-hero .qp-tagline { font-size: 7mm; line-height: 1.15; }
.qp-poster_a5 .qp-l-hero .qp-code { place-items: start center; padding-block-start: 6mm; }
.qp-poster_a5 .qp-l-hero .qp-code :deep(svg) { max-height: 78mm; }
.qp-poster_a5 .qp-l-hero .qp-cta { font-size: 4.1mm; }
.qp-poster_a5 .qp-l-hero .qp-footer { margin-block-start: 3mm; font-size: 3.5mm; letter-spacing: .3em; }
.qp-poster_a5 .qp-cta { font-size: 6.5mm; }
.qp-poster_a5 .qp-code :deep(svg) { max-height: 105mm; }

/* On a phone the paper is wider than the screen: it slides inside the page and
   the bar with the Print button stays whole. */
@media screen and (max-width: 640px) {
    .qp-shell { grid-template-columns: minmax(0, 1fr); justify-items: start; overflow-x: auto; }
    .qp-bar { position: sticky; inset-inline-start: 0; }
}
@media print {
    .no-print { display: none !important; }
    .qp-shell { background: none; padding: 0; display: block; }
    .qp-page { box-shadow: none; }
    .qp-card { outline-color: #ddd; }
}
</style>
