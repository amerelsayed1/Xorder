<script setup>
import { ref, useId } from 'vue'
import { useI18n } from 'vue-i18n'
import Icon from './Icon.vue'
import { useDialogFocus } from './composables/useDialogFocus.js'
defineProps({ title: { type: String, default: '' }, subtitle: { type: String, default: '' } })
const emit = defineEmits(['close'])
const { t } = useI18n()
const titleId = useId()
const card = ref(null)
useDialogFocus(card, { onEscape: () => emit('close') })
</script>

<template>
    <!-- Slide-over sheet on the end side: right in English, left in Arabic (matches the handoff create/detail pattern) -->
    <div class="sheet-overlay" @click.self="emit('close')">
        <div ref="card" class="sheet" role="dialog" aria-modal="true" :aria-labelledby="titleId">
            <div class="flex items-start justify-between gap-3 border-b" style="border-color:var(--line);padding:12px var(--gutter)">
                <div class="min-w-0 self-center">
                    <h3 :id="titleId" class="page-title" style="font-size:18px">{{ title }}</h3>
                    <p v-if="subtitle" class="page-sub">{{ subtitle }}</p>
                </div>
                <button type="button" class="icon-btn flex-none" style="color:var(--muted);margin-inline-end:-10px" :aria-label="t('common.close')" @click="emit('close')"><Icon name="close" :size="20" /></button>
            </div>
            <div class="sheet-body">
                <slot />
            </div>
        </div>
    </div>
</template>
