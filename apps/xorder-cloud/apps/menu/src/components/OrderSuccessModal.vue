<script setup>
import XorderLoader from '@xorder/ui/XorderLoader.vue'

defineProps({
    isOpen: Boolean,
    reopenUrl: String,
    orderCode: String,
    viaWhatsapp: { type: Boolean, default: true },
    // WhatsApp order waiting for an employee to accept it.
    pending: { type: Boolean, default: false },
    // What is known about the order: see useOrderSubmission.js.
    state: { type: String, default: 'placed' },
    // The server's own words when it refused the order, or already had it.
    message: { type: String, default: '' },
    t: Function,
})

defineEmits(['close', 'retry'])
</script>

<template>
    <Teleport to="body">
        <div v-if="isOpen" class="modal-backdrop cart-dialog-backdrop" @click.self="$emit('close')">
            <div class="simple-dialog" role="dialog" aria-modal="true" style="text-align:center">
                <div v-if="state === 'sending'" role="status">
                    <XorderLoader :size="72" class="order-loader" />
                    <h2>{{ t('order_sending') }}</h2>
                    <p class="order-text">{{ t('order_sending_hint') }}</p>
                </div>
                <template v-else-if="state === 'unknown'">
                    <h2>{{ t('order_unknown') }}</h2>
                    <p class="order-text">{{ t('order_unknown_hint') }}</p>
                    <button class="dialog-button" @click="$emit('retry')">{{ t('try_again') }}</button>
                    <button class="order-later" @click="$emit('close')">{{ t('close') }}</button>
                </template>
                <template v-else-if="state === 'already'">
                    <h2>{{ t('order_already') }}</h2>
                    <p class="order-text">{{ message }}</p>
                    <p class="order-text">{{ t('order_already_hint') }}</p>
                    <button class="dialog-button" @click="$emit('close')">{{ t('close') }}</button>
                </template>
                <template v-else-if="state === 'refused'">
                    <h2>{{ t('order_not_placed') }}</h2>
                    <p v-if="message" class="order-text">{{ message }}</p>
                    <p class="order-text">{{ t('order_not_placed_hint') }}</p>
                    <button class="dialog-button" @click="$emit('close')">{{ t('close') }}</button>
                </template>
                <template v-else>
                <div class="success-circle">✓</div>
                <h2>{{ pending ? t('order_pending') : viaWhatsapp ? t('order_sent') : t('order_received') }}</h2>
                <p v-if="orderCode" style="color:var(--muted);font-weight:700;font-size:13px;margin:0 0 6px">{{ t('order_ref') }}: <bdi dir="ltr">{{ orderCode }}</bdi></p>
                <p style="color:var(--muted);font-size:13px;line-height:1.8;margin:0">
                    <template v-if="viaWhatsapp">
                        {{ t('order_sent_hint') }}
                        <a v-if="reopenUrl" :href="reopenUrl" target="_blank" rel="noopener" style="color:var(--accent-dark);font-weight:700">{{ t('reopen_wa') }}</a>
                    </template>
                    <template v-else-if="pending">{{ t('order_pending_hint') }}</template>
                    <template v-else>{{ t('order_received_hint') }}</template>
                </p>
                <button class="dialog-button" @click="$emit('close')">{{ t('close') }}</button>
                </template>
            </div>
        </div>
    </Teleport>
</template>

<style scoped>
.order-text { color: var(--muted); font-size: 13px; line-height: 1.8; margin: 0 0 6px; }
.order-loader { margin-bottom: 14px; }
.order-later { display: block; width: 100%; min-height: 44px; margin-top: 6px; background: none; border: 0; color: var(--muted); font: inherit; font-weight: 700; cursor: pointer; }
</style>
