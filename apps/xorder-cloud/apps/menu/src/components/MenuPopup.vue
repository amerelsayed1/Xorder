<script setup>
import { onMounted, onUnmounted, ref } from 'vue'
import { linesOf, noteOf, photosOf } from '../lib/popupCard.js'

// Best sellers, deals and combos, shown when the menu opens. Look only: the
// cards are plain content, and a tap anywhere, on a card too, closes it (BR-15).
defineProps({
    cards: { type: Array, required: true },
    t: { type: Function, required: true },
    money: { type: Function, required: true },
    localize: { type: Function, required: true },
})
defineEmits(['close'])

const dialog = ref(null)
const list = ref(null)
const broken = ref({}) // photo url → it failed, so show the card without it

// Focus moves in, stays in, and goes back. It starts on the window itself, so
// nothing looks selected to someone who only tapped a link. The list is the one
// stop, so a keyboard can scroll it; Escape closes (App.vue).
let returnTo = null
onMounted(() => {
    returnTo = document.activeElement
    dialog.value?.focus({ preventScroll: true })
    document.addEventListener('keydown', keepFocus)
})
onUnmounted(() => {
    document.removeEventListener('keydown', keepFocus)
    returnTo?.focus?.({ preventScroll: true })
})
// On the document: a tap on plain text drops the focus to the page itself.
function keepFocus(event) {
    if (event.key !== 'Tab') return
    event.preventDefault()
    list.value?.focus({ preventScroll: true })
}
</script>

<template>
    <Teleport to="body">
        <div class="modal-backdrop cart-dialog-backdrop popup-backdrop" @click="$emit('close')">
            <div ref="dialog" class="menu-popup" role="dialog" aria-modal="true" :aria-label="t('popup_title')" tabindex="-1">
                <!-- Never seen: without it a screen reader on a phone has no way out. Its click closes through the backdrop. -->
                <button type="button" class="menu-popup__close" tabindex="-1">{{ t('close') }}</button>

                <ul ref="list" class="menu-popup__list" tabindex="0" :aria-label="t('popup_title')">
                    <li v-for="card in cards" :key="card.id" class="offer">
                        <div v-if="photosOf(card, broken).length" class="offer__photos">
                            <img v-for="src in photosOf(card, broken)" :key="src" :src="src" alt="" decoding="async" @error="broken[src] = true" />
                        </div>
                        <div class="offer__body">
                            <span class="offer__kind">{{ t(`popup_${card.type}`) }}</span>
                            <div class="offer__head">
                                <h3>{{ localize(card, 'title') }}</h3>
                                <!-- The same figures, chosen the same way, as the item's menu card. -->
                                <p v-if="card.type !== 'deal'" class="offer__price">
                                    <strong class="money">{{ money(card.discounted_price ?? card.price) }}</strong>
                                    <s v-if="card.discounted_price" class="money">{{ money(card.price) }}</s>
                                </p>
                            </div>
                            <p v-if="noteOf(card, localize)" class="offer__text">{{ noteOf(card, localize) }}</p>

                            <dl v-if="card.type === 'deal'" class="offer__deal">
                                <div>
                                    <dt>{{ t('popup_buy') }}</dt>
                                    <dd v-for="(line, i) in linesOf(card, 'buy')" :key="i" class="offer__line"><span class="offer__qty">{{ line.quantity }}×</span><bdi>{{ localize(line) }}</bdi></dd>
                                </div>
                                <div class="offer__get">
                                    <dt>{{ t('popup_get') }}</dt>
                                    <dd v-for="(line, i) in linesOf(card, 'get')" :key="i" class="offer__line"><span class="offer__qty">{{ line.quantity }}×</span><bdi>{{ localize(line) }}</bdi></dd>
                                    <dd class="offer__benefit">{{ localize(card, 'benefit') || t('popup_free') }}</dd>
                                </div>
                            </dl>
                            <ul v-else-if="card.type === 'combo'" class="offer__items">
                                <li v-for="(line, i) in linesOf(card, 'item')" :key="i" class="offer__line"><span class="offer__qty">{{ line.quantity }}×</span><bdi>{{ localize(line) }}</bdi></li>
                            </ul>
                        </div>
                    </li>
                </ul>
            </div>
        </div>
    </Teleport>
</template>

<style scoped>
.menu-popup { position: relative; display: flex; flex-direction: column; width: min(480px, 100%); max-height: min(760px, calc(100dvh - 40px));
    background: transparent; color: var(--ink); outline: none; animation: .24s modalIn; }
.menu-popup__close { position: absolute; width: 1px; height: 1px; margin: -1px; padding: 0; border: 0; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
.menu-popup__list { flex: 1; min-height: 0; display: grid; grid-auto-rows: max-content; gap: 16px; margin: 0; padding: 0; border-radius: 18px; list-style: none; overflow-y: auto; overscroll-behavior: contain; }
.menu-popup__list:focus-visible { outline: 3px solid var(--accent); outline-offset: -3px; }

.offer { background: var(--surface); border-radius: 18px; overflow: hidden; }
/* Two or three photos share one strip. A photo alone is shown whole, since it
   may be a poster with words on it; a square is held for it while it loads. */
.offer__photos { display: flex; gap: 3px; }
.offer__photos img { flex: 1 1 0; min-width: 0; height: 200px; object-fit: cover; background: var(--cream-deep); }
.offer__photos img:only-child { align-self: flex-start; height: auto; max-height: 60dvh; aspect-ratio: auto 1; object-fit: contain; }
.offer__body { padding: 14px 16px 16px; overflow-wrap: anywhere; }
.offer__kind { display: inline-block; padding: 3px 10px; border-radius: 999px; background: var(--accent); color: var(--on-accent, #fff); font-size: 13px; font-weight: 700; }
.offer__head { display: flex; flex-wrap: wrap; align-items: baseline; justify-content: space-between; gap: 2px 16px; margin-top: 8px; }
.offer__head h3 { flex: 1 1 150px; min-width: 0; margin: 0; font-size: 21px; font-weight: 700; line-height: 1.4; }
.offer__price { display: flex; align-items: baseline; gap: 8px; margin: 0; white-space: nowrap; }
.offer__price strong { color: var(--accent-dark); font-size: 21px; font-weight: 700; }
.offer__price s { color: var(--muted); font-size: 14px; }
.offer__text { margin: 4px 0 0; color: var(--muted); font-size: 14.5px; line-height: 1.6; white-space: pre-line; }

.offer__items { display: grid; gap: 8px; margin: 12px 0 0; padding: 0; list-style: none; }
.offer__line { display: flex; align-items: baseline; gap: 10px; margin: 0; font-size: 15.5px; font-weight: 500; line-height: 1.5; }
.offer__line bdi { min-width: 0; }
.offer__qty { flex: none; min-width: 34px; padding: 1px 6px; border-radius: 8px; background: var(--cream-deep); font-size: 14px; font-weight: 700; text-align: center; }
.offer__deal { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; margin: 12px 0 0; }
.offer__deal > div { display: grid; align-content: start; gap: 8px; padding: 12px; border-radius: 14px; background: var(--cream); }
.offer__deal > .offer__get { background: var(--accent-soft); }
.offer__deal dt { color: var(--muted); font-size: 13.5px; }
.offer__get dt { color: var(--ink); }
.offer__get .offer__qty { background: var(--surface); }
.offer__benefit { margin: 0; color: var(--accent-dark); font-size: 18px; font-weight: 700; }

/* Centred on every screen; a phone only gets tighter margins. */
@media (max-width: 640px) {
    .popup-backdrop { padding: 16px; }
    .offer__photos img:not(:only-child) { height: 180px; }
}
@media (prefers-reduced-motion: reduce) { .menu-popup { animation: none; } }
</style>
