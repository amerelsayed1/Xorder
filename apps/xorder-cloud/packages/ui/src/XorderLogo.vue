<script setup>
// XORDER brand logo. Consumers size it by height with width:auto, so it scales
// by its natural aspect ratio. The full logo is a transparent SVG (traced from
// xorder_full_logo.png, which is kept): sharp in print and on any background;
// the hand stays white. The icon is still the transparent PNG.
import fullLogo from './assets/xorder_full_logo.svg'
import iconLogo from './assets/xorder_icon.png'

defineProps({
    iconOnly: { type: Boolean, default: false },
})
</script>

<template>
    <img
        :src="iconOnly ? iconLogo : fullLogo"
        alt="XORDER"
        style="display:block; width:auto; max-width:none; flex:none; object-fit:contain;"
    />
</template>
