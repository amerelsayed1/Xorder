<script setup>
import { onMounted, onUnmounted, ref } from 'vue'

// Best sellers, deals and combos, shown when the menu opens. Look only: the
// cards are plain content, and the close button is the one control (BR-15).
defineProps({
    cards: { type: Array, required: true },
    t: { type: Function, required: true },
    money: { type: Function, required: true },
    localize: { type: Function, required: true },
})
defineEmits(['close'])

const closeButton = ref(null)
const list = ref(null)
const broken = ref({}) // card id → its photo failed, so show the card without one

const linesOf = (card, role) => (card.lines || []).filter((l) => l.role === role)

// Focus moves in, stays in, and goes back. The list is a stop of its own so a
// keyboard can scroll it.
let returnTo = null
onMounted(() => {
    returnTo = document.activeElement
    closeButton.value?.focus({ preventScroll: true })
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
    const next = document.activeElement === closeButton.value ? list.value : closeButton.value
    next?.focus({ preventScroll: true })
}
</script>

<template>
    <Teleport to="body">
        <div class="modal-backdrop cart-dialog-backdrop" @click.self="$emit('close')">
            <div class="menu-popup" role="dialog" aria-modal="true" aria-labelledby="menu-popup-title">
                <header class="menu-popup__head">
                    <h2 id="menu-popup-title">{{ t('popup_title') }}</h2>
                    <button ref="closeButton" type="button" class="menu-popup__close" :aria-label="t('close')" @click="$emit('close')">×</button>
                </header>

                <ul ref="list" class="menu-popup__list" tabindex="0" aria-labelledby="menu-popup-title">
                    <li v-for="card in cards" :key="card.id" class="offer">
                        <img v-if="card.image_url && !broken[card.id]" :src="card.image_url" alt="" class="offer__photo" decoding="async" @error="broken[card.id] = true" />
                        <div class="offer__body">
                            <span class="offer__kind">{{ t(`popup_${card.type}`) }}</span>
                            <h3>{{ localize(card, 'title') }}</h3>

                            <dl v-if="card.type === 'deal'" class="offer__deal">
                                <div>
                                    <dt>{{ t('popup_buy') }}</dt>
                                    <dd v-for="(line, i) in linesOf(card, 'buy')" :key="i">{{ line.quantity }} × <bdi>{{ localize(line) }}</bdi></dd>
                                </div>
                                <div>
                                    <dt>{{ t('popup_get') }}</dt>
                                    <dd v-for="(line, i) in linesOf(card, 'get')" :key="i">{{ line.quantity }} × <bdi>{{ localize(line) }}</bdi></dd>
                                    <dd class="offer__benefit">{{ localize(card, 'benefit') || t('popup_free') }}</dd>
                                </div>
                            </dl>
                            <ul v-else-if="card.type === 'combo'" class="offer__items">
                                <li v-for="(line, i) in linesOf(card, 'item')" :key="i">{{ line.quantity }} × <bdi>{{ localize(line) }}</bdi></li>
                            </ul>

                            <p v-if="localize(card, 'text')" class="offer__text">{{ localize(card, 'text') }}</p>

                            <!-- The same figures, chosen the same way, as the item's menu card. -->
                            <strong v-if="card.type !== 'deal'" class="offer__price">
                                <span v-if="card.discounted_price" class="offer__was money">{{ money(card.price) }}</span>
                                <span class="money">{{ money(card.discounted_price ?? card.price) }}</span>
                            </strong>
                            <!-- Always shown: the cart charges the full price (BR-14). -->
                            <p v-if="card.type !== 'best_seller'" class="offer__note">{{ t('popup_at_cashier') }}</p>
                        </div>
                    </li>
                </ul>
            </div>
        </div>
    </Teleport>
</template>

<style scoped>
.menu-popup { display: flex; flex-direction: column; width: min(460px, 94vw); max-height: min(720px, calc(100dvh - 40px));
    background: var(--surface); color: var(--ink); border-radius: 24px; overflow: hidden; animation: .24s modalIn; box-shadow: 0 28px 90px #00000047; }
.menu-popup__head { flex: none; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 20px; border-bottom: 1px solid var(--line); }
.menu-popup__head h2 { margin: 0; font-size: 20px; }
.menu-popup__close { flex: none; width: 44px; height: 44px; margin-inline-end: -8px; border: 0; border-radius: 50%; background: var(--cream-deep); color: var(--ink);
    font-size: 24px; line-height: 1; cursor: pointer; }
.menu-popup__close:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
.menu-popup__list { flex: 1; min-height: 0; margin: 0; padding: 4px 20px; list-style: none; overflow-y: auto; overscroll-behavior: contain; }
.menu-popup__list:focus-visible { outline: 3px solid var(--accent); outline-offset: -3px; }

.offer { display: flex; gap: 14px; align-items: flex-start; padding: 16px 0; }
.offer + .offer { border-top: 1px solid var(--line); }
.offer__photo { flex: none; width: 96px; height: 96px; border-radius: 14px; object-fit: cover; background: var(--cream-deep); }
.offer__body { flex: 1; min-width: 0; overflow-wrap: anywhere; }
.offer__kind { color: var(--accent-dark); font-size: 13px; font-weight: 700; }
.offer h3 { margin: 2px 0 4px; font-size: 17px; line-height: 1.4; }
.offer__deal { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin: 6px 0; }
.offer__deal dt { color: var(--muted); font-size: 13px; }
.offer__deal dd { margin: 0; font-size: 14.5px; font-weight: 700; line-height: 1.6; }
.offer__deal .offer__benefit { color: var(--accent-dark); }
.offer__items { margin: 4px 0; padding: 0; list-style: none; font-size: 14.5px; line-height: 1.7; }
.offer__text { margin: 4px 0; color: var(--muted); font-size: 14px; line-height: 1.6; white-space: pre-line; }
.offer__price { display: inline-flex; align-items: baseline; gap: 8px; font-size: 16px; }
.offer__was { color: var(--muted); font-size: 13.5px; font-weight: 400; text-decoration: line-through; }
.offer__note { margin: 8px 0 0; padding: 6px 10px; border-radius: 8px; background: var(--accent-softer); font-size: 13.5px; font-weight: 700; }

@media (prefers-reduced-motion: reduce) { .menu-popup { animation: none; } }
</style>
