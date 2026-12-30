<script setup>
import Icon from './Icon.vue'
import { ref, computed, watch, onUnmounted } from 'vue'
import { isValidMobile, showPhoneError, toLatinDigits } from '../lib/phone.js'
import { sendButtonDisabled } from '../lib/sendButton.js'

const props = defineProps({
    isOpen: Boolean,
    cart: Array,
    cartCount: Number,
    cartTotal: Number,
    // XORD-083: the server's pricing of this cart at the table (minor units),
    // or null off a table. quoteFailed: at a table, but it could not be had.
    quote: { type: Object, default: null },
    quoteFailed: Boolean,
    canOrder: Boolean,
    viaWhatsapp: { type: Boolean, default: true },
    isSubmitting: Boolean,
    orderType: String,
    orderTypes: Array,
    userInfo: Object,
    isAr: Boolean,
    t: Function,
    money: Function,
    localize: Function,
    getLineOptions: Function,
})

const emit = defineEmits(['close', 'removeLine', 'bumpLine', 'clearCart', 'changeOrderType', 'submit'])

const step = ref(1)
// Two-tap clear so a single mis-tap on mobile can't wipe the whole cart:
// first tap arms, second (within 3s) clears.
const confirmingClear = ref(false)
let clearTimer
function onClearClick() {
    if (confirmingClear.value) {
        clearTimeout(clearTimer)
        confirmingClear.value = false
        emit('clearCart')
        return
    }
    confirmingClear.value = true
    clearTimer = setTimeout(() => { confirmingClear.value = false }, 3000)
}
onUnmounted(() => clearTimeout(clearTimer))
const name = ref('')
const phone = ref('')
const note = ref('')
const email = ref('')
const address = ref('')
// Only surface field errors once the customer tries to submit, so the form
// doesn't scold them before they've filled anything in.
const attempted = ref(false)
// XORD-090: the diner has left the phone field at least once.
const phoneTouched = ref(false)
const phoneInput = ref(null)

// Fresh dialog every open: back to step 1, prefill saved diner info. Immediate
// because the drawer is code-split and only mounted once it is already open —
// the prop never transitions, so the first open has to be caught here.
watch(() => props.isOpen, (open) => {
    if (open) {
        step.value = 1
        name.value = props.userInfo?.name || ''
        phone.value = props.userInfo?.phone || ''
        email.value = props.userInfo?.email || ''
        address.value = props.userInfo?.address || ''
        note.value = ''
        attempted.value = false
        phoneTouched.value = false
    }
}, { immediate: true })

// Cart emptied while the dialog is open (last line removed) → back to review.
watch(() => props.cart.length, (len) => {
    if (len === 0) step.value = 1
})

// Force the phone to Latin digits — Arabic/Persian numerals get converted as
// the customer types, so the order record and WhatsApp message are consistent.
watch(phone, (v) => {
    const n = toLatinDigits(v)
    if (n !== v) phone.value = n
})

// Phone/email are LTR content but should sit on the reading side: right in
// Arabic, left in English.
// Server figures are minor units; shown as they are, never re-added here.
const major = (minor) => Number(minor || 0) / 10 ** (props.quote?.exponent ?? 2)
const shownTotal = computed(() => (props.quote ? major(props.quote.total_minor) : props.cartTotal))

const fieldAlign = computed(() => (props.isAr ? 'right' : 'left'))

// Delivery needs an address; pickup / dine-in don't.
const needsAddress = computed(() => props.orderType === 'delivery')
// Validate against the number's own country rules (Egyptian by default; any
// "+CC…" international number is honored). An empty number is invalid too.
const phoneInvalid = computed(() => !isValidMobile(phone.value))
const phoneError = computed(() => showPhoneError({ value: phone.value, attempted: attempted.value, touched: phoneTouched.value }))
const addressInvalid = computed(() => needsAddress.value && address.value.trim().length < 5)
// XORD-053: pale only when a press does nothing; an invalid field keeps the
// button in full colour and the press shows its message (XORD-090).
const sendDisabled = computed(() => sendButtonDisabled({ canOrder: props.canOrder, isSubmitting: props.isSubmitting }))

const itemsText = computed(() => `${props.cartCount} ${props.cartCount === 1 ? props.t('item_count') : props.t('items_count')}`)

function submit() {
    // Reveal the field errors instead of silently doing nothing when a required
    // field (phone, or delivery address) is missing.
    attempted.value = true
    if (props.isSubmitting || !props.canOrder) return
    if (phoneInvalid.value || addressInvalid.value) {
        // XORD-090: take the diner to the field that needs fixing, so the
        // message is seen even when it sits above the fold on a phone.
        if (phoneInvalid.value) phoneInput.value?.focus()
        return
    }
    emit('submit', {
        name: name.value.trim(),
        phone: phone.value.trim(),
        email: email.value.trim(),
        address: needsAddress.value ? address.value.trim() : '',
        note: note.value.trim(),
    })
}
</script>

<template>
    <Teleport to="body">
        <div v-if="isOpen" class="modal-backdrop cart-dialog-backdrop" @click.self="$emit('close')">
            <section class="cart-dialog" role="dialog" aria-modal="true" :aria-label="t('cart')">
                <button class="modal-close" :aria-label="t('close')" @click="$emit('close')">×</button>

                <aside class="cart-panel" :aria-label="t('cart')">
                    <!-- Heading -->
                    <div class="cart-heading">
                        <div v-if="step === 1">
                            <span class="cart-icon">
                                <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>
                            </span>
                            <h2>{{ t('cart') }}</h2>
                        </div>
                        <div v-else>
                            <button class="back-step" :aria-label="t('back_to_cart')" @click="step = 1">→</button>
                            <h2>{{ t('checkout_title') }}</h2>
                        </div>
                        <button v-if="step === 1 && cart.length" class="clear-cart" :class="{ 'clear-cart--armed': confirmingClear }" @click="onClearClick">{{ confirmingClear ? t('clear_cart_confirm') : t('clear_cart') }}</button>
                    </div>

                    <!-- Progress -->
                    <div v-if="cart.length" class="checkout-progress" :aria-label="t('checkout_title')">
                        <component :is="step === 2 ? 'button' : 'div'" class="progress-step" :class="step === 1 ? 'active' : 'done'" @click="step === 2 && (step = 1)">
                            <span>{{ step === 2 ? '✓' : '1' }}</span>
                            <b>{{ t('review_cart') }}</b>
                        </component>
                        <i :class="{ filled: step === 2 }"></i>
                        <div class="progress-step" :class="{ active: step === 2 }">
                            <span>2</span>
                            <b>{{ t('order_details') }}</b>
                        </div>
                    </div>

                    <!-- Empty state -->
                    <div v-if="!cart.length" class="empty-cart">
                        <span>
                            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>
                        </span>
                        <h3>{{ t('cart_empty_title') }}</h3>
                        <p>{{ t('cart_empty') }}</p>
                    </div>

                    <!-- Step 1: review -->
                    <template v-else-if="step === 1">
                        <div class="cart-items">
                            <div v-for="line in cart" :key="line.uid" class="cart-item">
                                <img v-if="line.ref.image_url" v-img-fade :src="line.ref.image_url" alt="" loading="lazy" decoding="async" />
                                <div v-else class="cart-thumb-fallback">◉</div>
                                <div class="cart-item-copy">
                                    <strong><bdi>{{ localize(line.ref) }}</bdi></strong>
                                    <span v-if="getLineOptions(line, localize).length">{{ getLineOptions(line, localize).join(' + ') }}</span>
                                    <span v-if="line.note"><Icon name="edit" /> <bdi>{{ line.note }}</bdi></span>
                                    <b class="money">{{ money(line.qty * line.price) }}</b>
                                </div>
                                <div class="cart-item-actions">
                                    <button class="remove-item" :aria-label="t('remove')" @click="$emit('removeLine', line.uid)">×</button>
                                    <div class="quantity-control">
                                        <button :aria-label="t('remove')" @click="$emit('bumpLine', line.uid, -1)">−</button>
                                        <strong>{{ line.qty }}</strong>
                                        <button :aria-label="t('add')" @click="$emit('bumpLine', line.uid, 1)">+</button>
                                    </div>
                                </div>
                            </div>
                        </div>
                        <div v-if="quote" class="cart-quote">
                            <div><span>{{ t('quote_subtotal') }}</span><span class="money">{{ money(major(quote.subtotal_minor - quote.discount_minor)) }}</span></div>
                            <div v-if="quote.service_minor"><span>{{ t('quote_service') }}</span><span class="money">{{ money(major(quote.service_minor)) }}</span></div>
                            <div v-if="quote.tax_minor - quote.tax_included_minor"><span>{{ t('quote_tax') }}</span><span class="money">{{ money(major(quote.tax_minor - quote.tax_included_minor)) }}</span></div>
                            <div v-if="quote.tax_included_minor"><span>{{ t('quote_tax_included') }}</span><span class="money">{{ money(major(quote.tax_included_minor)) }}</span></div>
                        </div>
                        <div class="cart-total">
                            <span>{{ t('total') }}</span>
                            <strong class="money">{{ money(shownTotal) }}</strong>
                        </div>
                        <p v-if="quoteFailed" class="cart-quote-note">{{ t('quote_unavailable') }}</p>
                        <div class="cart-step-action">
                            <button class="continue-button" @click="step = 2">
                                <span>{{ t('continue_checkout') }}</span>
                                <b>←</b>
                            </button>
                            <p>{{ t('review_hint') }}</p>
                        </div>
                    </template>

                    <!-- Step 2: details -->
                    <template v-else>
                        <div class="step-two-summary">
                            <div>
                                <span>{{ itemsText }}</span>
                                <button @click="step = 1">{{ t('edit_cart') }}</button>
                            </div>
                            <strong class="money">{{ money(shownTotal) }}</strong>
                        </div>
                        <div class="checkout-form">
                            <div class="form-title">
                                <div>
                                    <span>2</span>
                                    <strong>{{ t('order_details') }}</strong>
                                </div>
                                <small>{{ t('data_safe') }}</small>
                            </div>

                            <!-- With a single order type there is nothing to choose — it's
                                 auto-selected, so we hide the selector entirely. -->
                            <div v-if="orderTypes.length > 1" class="order-type">
                                <button
                                    v-for="o in orderTypes"
                                    :key="o.value"
                                    :class="{ active: orderType === o.value }"
                                    @click="$emit('changeOrderType', o.value)"
                                >{{ o.label }}</button>
                            </div>

                            <label>
                                <span>{{ t('f_name') }}</span>
                                <input v-model="name" :placeholder="t('f_name_ph')" />
                            </label>
                            <label>
                                <span>{{ t('f_phone') }} *</span>
                                <input ref="phoneInput" v-model="phone" :placeholder="t('f_phone_ph')" inputmode="tel" dir="ltr" :style="{ textAlign: fieldAlign }" :aria-invalid="phoneError" aria-describedby="cart-phone-error" @blur="phoneTouched = true" />
                                <small v-if="phoneError" id="cart-phone-error" class="field-error" role="alert">{{ t('f_phone_required') }}</small>
                            </label>
                            <label v-if="needsAddress">
                                <span>{{ t('f_address') }} *</span>
                                <textarea v-model="address" :placeholder="t('f_address_ph')" :aria-invalid="attempted && addressInvalid"></textarea>
                                <small v-if="attempted && addressInvalid" class="field-error">{{ t('f_address_required') }}</small>
                            </label>
                            <label>
                                <span>{{ t('f_email') }}</span>
                                <input v-model="email" :placeholder="t('f_email_ph')" inputmode="email" dir="ltr" :style="{ textAlign: fieldAlign }" />
                            </label>
                            <label>
                                <span>{{ t('f_note') }}</span>
                                <textarea v-model="note" :placeholder="t('f_note_ph')"></textarea>
                            </label>

                            <button class="whatsapp-order" :class="{ 'is-system': !viaWhatsapp }" :disabled="sendDisabled" @click="submit">
                                <span>{{ isSubmitting ? t('sending') : (viaWhatsapp ? t('order_wa') : t('place_order')) }}</span>
                                <svg v-if="viaWhatsapp" viewBox="0 0 24 24" fill="currentColor" style="width:18px;height:18px"><path d="M19.05 4.91A9.82 9.82 0 0 0 12.04 2c-5.46 0-9.91 4.45-9.91 9.91 0 1.75.46 3.45 1.32 4.95L2.05 22l5.25-1.38c1.45.79 3.08 1.21 4.74 1.21h.004c5.46 0 9.91-4.45 9.91-9.91 0-2.65-1.03-5.14-2.9-7.01zm-7.01 15.24h-.003a8.2 8.2 0 0 1-4.18-1.15l-.3-.18-3.11.82.83-3.04-.2-.31a8.18 8.18 0 0 1-1.26-4.38c0-4.54 3.7-8.24 8.25-8.24 2.2 0 4.27.86 5.83 2.42a8.2 8.2 0 0 1 2.41 5.83c0 4.54-3.7 8.24-8.24 8.24zm4.52-6.16c-.25-.12-1.47-.72-1.69-.81-.23-.08-.39-.12-.56.12-.16.25-.64.81-.79.97-.14.17-.29.19-.54.06-.25-.12-1.05-.39-1.99-1.23-.74-.66-1.23-1.47-1.38-1.72-.14-.25-.01-.38.11-.5.11-.11.25-.29.37-.43.12-.14.16-.25.25-.41.08-.17.04-.31-.02-.43-.06-.12-.56-1.34-.76-1.84-.2-.48-.41-.42-.56-.43-.14-.01-.31-.01-.48-.01a.92.92 0 0 0-.66.31c-.23.25-.87.85-.87 2.07 0 1.22.89 2.4 1.01 2.56.12.17 1.75 2.67 4.23 3.74.59.26 1.05.41 1.41.52.59.19 1.13.16 1.56.1.48-.07 1.47-.6 1.67-1.18.21-.58.21-1.07.14-1.18-.06-.11-.22-.17-.47-.29z"/></svg>
                            </button>
                            <p class="whatsapp-note">{{ viaWhatsapp ? t('wa_note') : t('system_note') }}</p>
                        </div>
                    </template>
                </aside>
            </section>
        </div>
    </Teleport>
</template>
