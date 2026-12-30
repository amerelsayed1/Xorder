<script setup>
// A sample of the slip a till prints (receipt-profile-preview). Paper is
// always white with black ink, whatever the dashboard theme: it is a picture
// of a thermal roll. The blocks come from lib/receiptPreview.js, which
// mirrors the till's ReceiptDocument.
import { ref, watch } from 'vue'

const props = defineProps({
    preview: { type: Object, required: true },
    sampleLabel: { type: String, required: true },
})

// A logo that will not load is left off, as the till skips one that will not decode.
const logoFailed = ref(false)
watch(() => props.preview.blocks.find((b) => b.kind === 'logo')?.src, () => { logoFailed.value = false })
</script>

<template>
    <figure class="rp" :dir="preview.rtl ? 'rtl' : 'ltr'" :lang="preview.rtl ? 'ar' : 'en'">
        <div class="rp-paper">
            <template v-for="(b, i) in preview.blocks" :key="i">
                <img v-if="b.kind === 'logo' && !logoFailed" :src="b.src" alt="" class="rp-logo" @error="logoFailed = true" />
                <p v-else-if="b.kind === 'title'" class="rp-title">{{ b.text }}</p>
                <p v-else-if="b.kind === 'centre'" class="rp-centre" :class="{ 'rp-num': b.numeric }">
                    <i v-if="b.glyph === 'phone'" class="pi pi-phone" aria-hidden="true"></i>
                    <i v-else-if="b.glyph === 'pin'" class="pi pi-map-marker" aria-hidden="true"></i>
                    <span :dir="b.numeric ? 'ltr' : null">{{ b.text }}</span>
                </p>
                <p v-else-if="b.kind === 'small'" class="rp-small" :class="{ 'rp-num': b.numeric }">{{ b.text }}</p>
                <p v-else-if="b.kind === 'strong'" class="rp-strong">{{ b.text }}</p>
                <hr v-else-if="b.kind === 'rule'" class="rp-rule" :class="{ 'rp-dashed': b.dashed }" />
                <div v-else-if="b.kind === 'row'" class="rp-row" :class="{ 'rp-secondary': !b.amount }">
                    <span>{{ b.label }}</span>
                    <span :class="{ 'rp-num': b.numeric }" :dir="b.numeric ? 'ltr' : null">{{ b.value }}</span>
                </div>
                <div v-else-if="b.kind === 'items-head'" class="rp-items rp-items-head">
                    <span>{{ b.item }}</span><span>{{ b.qty }}</span><span class="rp-end">{{ b.price }}</span>
                </div>
                <div v-else-if="b.kind === 'item'" class="rp-items">
                    <span>{{ b.name }}</span><span class="rp-num">{{ b.qty }}</span>
                    <span class="rp-num rp-end" dir="ltr">{{ b.price }}</span>
                </div>
                <div v-else-if="b.kind === 'total'" class="rp-total">
                    <span>{{ b.label }}</span>
                    <span class="rp-num rp-total-value" :dir="preview.rtl ? 'rtl' : 'ltr'">{{ b.value }} <small>{{ b.currency }}</small></span>
                </div>
            </template>
        </div>
        <figcaption class="rp-caption">{{ sampleLabel }}</figcaption>
    </figure>
</template>

<style scoped>
.rp { margin: 0; display: flex; flex-direction: column; align-items: center; gap: 8px; }
/* 80 mm roll: about 300 px of print width. */
.rp-paper {
    width: 100%; max-width: 320px; padding: 18px 16px 22px;
    background: #fff; color: #111; border: 1px solid var(--line);
    font-size: 12.5px; line-height: 1.45;
    display: flex; flex-direction: column; gap: 3px;
}
.rp-paper p { margin: 0; }
.rp-logo { align-self: center; max-width: 120px; max-height: 80px; object-fit: contain; margin-bottom: 4px; }
.rp-title { text-align: center; font-weight: 700; font-size: 16px; line-height: 1.25; word-break: break-word; }
.rp-centre { text-align: center; display: flex; justify-content: center; gap: 5px; align-items: baseline; word-break: break-word; }
.rp-centre .pi { font-size: 10px; }
.rp-small { text-align: center; font-size: 11px; white-space: pre-line; word-break: break-word; }
.rp-strong { text-align: center; font-weight: 700; margin-top: 8px; }
.rp-num { font-family: 'IBM Plex Mono', ui-monospace, monospace; }
.rp-rule { border: 0; border-top: 1px solid #111; margin: 6px 0; width: 100%; }
.rp-dashed { border-top-style: dashed; }
.rp-row { display: flex; justify-content: space-between; gap: 10px; }
.rp-secondary { color: #333; }
.rp-items { display: grid; grid-template-columns: 1fr 36px 92px; gap: 6px; }
.rp-items-head { background: #ececec; padding: 3px 4px; margin-top: 6px; font-weight: 600; }
.rp-end { text-align: end; }
.rp-total { display: flex; justify-content: space-between; align-items: baseline; border-top: 2px solid #111; padding-top: 6px; margin-top: 4px; font-weight: 700; font-size: 15px; }
.rp-total-value { font-size: 22px; }
.rp-total-value small { font-size: 10px; font-weight: 500; }
.rp-caption { font-size: 12px; color: var(--muted); }
</style>
