<script setup>
import { computed, nextTick, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { pickLocalized } from '@xorder/ui/localize.js'
import Icon from '@xorder/ui/Icon.vue'

// Choose one menu item by searching its name in either language.
const props = defineProps({
    modelValue: { type: Number, default: null },
    items: { type: Array, required: true },
})
const emit = defineEmits(['update:modelValue'])
const { t, locale } = useI18n()

const MAX_SHOWN = 30
const search = ref('')
const searchBox = ref(null)

const nameOf = (item) => pickLocalized(item, 'name', locale.value)
const selected = computed(() => props.items.find((i) => i.id === props.modelValue) || null)
const matches = computed(() => {
    const term = search.value.trim().toLowerCase()
    return props.items.filter((i) => !term || `${i.name_ar || ''} ${i.name_en || ''}`.toLowerCase().includes(term))
})

async function change() {
    emit('update:modelValue', null)
    search.value = ''
    await nextTick()
    searchBox.value?.focus()
}
</script>

<template>
    <!-- An item the list does not hold (its category is switched off) is still chosen. -->
    <div v-if="modelValue != null" class="picked">
        <span class="picked-name">{{ selected ? nameOf(selected) : t('menu_popup.item_hidden') }}</span>
        <button type="button" class="btn btn-ghost btn-sm" @click="change">{{ t('menu_popup.change') }}</button>
    </div>
    <div v-else>
        <div class="search">
            <Icon name="search" :size="16" />
            <input ref="searchBox" v-model="search" type="search" class="input" :placeholder="t('menu_popup.search_items')" :aria-label="t('menu_popup.search_items')" />
        </div>
        <ul class="results">
            <li v-for="item in matches.slice(0, MAX_SHOWN)" :key="item.id">
                <button type="button" class="result" @click="emit('update:modelValue', item.id)">
                    <span>{{ nameOf(item) }}</span>
                    <span v-if="item.is_available === false" class="badge badge-amber">{{ t('menu_popup.unavailable') }}</span>
                </button>
            </li>
            <li v-if="!matches.length" class="note">{{ t('menu_popup.no_items') }}</li>
            <li v-else-if="matches.length > MAX_SHOWN" class="note">{{ t('menu_popup.more_items') }}</li>
        </ul>
    </div>
</template>

<style scoped>
.picked { display: flex; align-items: center; justify-content: space-between; gap: 10px; min-height: 44px;
    padding: 4px 6px 4px 12px; border: 1px solid var(--line); border-radius: 10px; background: var(--card); }
[dir=rtl] .picked { padding: 4px 12px 4px 6px; }
.picked-name { font-weight: 600; color: var(--ink); overflow-wrap: anywhere; }
.search { position: relative; }
.search :deep(svg) { position: absolute; inset-inline-start: 12px; top: 50%; transform: translateY(-50%); color: var(--muted); }
.search .input { margin-top: 0; padding-inline-start: 36px; min-height: 44px; }
.results { max-height: 208px; overflow-y: auto; margin-top: 6px; border: 1px solid var(--line); border-radius: 10px; background: var(--card); }
.result { width: 100%; min-height: 44px; padding: 8px 12px; display: flex; align-items: center; justify-content: space-between;
    gap: 8px; text-align: start; color: var(--ink); font-size: 14.5px; }
.results li + li .result { border-top: 1px solid var(--line); }
.result:hover, .result:focus-visible { background: var(--page); }
.note { padding: 10px 12px; font-size: 13.5px; color: var(--body); }
</style>
