<script setup>
import UiIcon from '@xorder/ui/Icon.vue'

// The shared line-icon set (@xorder/ui/Icon.vue), sized by the surrounding
// font-size so it sits in the text slots the menu already styles.
defineProps({
    name: { type: String, required: true },
    size: { type: [String, Number], default: '1em' },
})
</script>

<template>
    <UiIcon class="x-icon" :name="name" :size="size" />
</template>

<style scoped>
.x-icon { display: inline-block; flex: none; vertical-align: -0.125em; }
</style>
