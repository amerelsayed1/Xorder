<script setup>
// The Xorder logo mark as a loading indicator: the ring sweeps while the hand
// taps the button. Same drawing as the boot splash inlined in the web, menu and
// landing index.html, which cannot import this file; change them together.
defineProps({
    size: { type: Number, default: 96 },
    // Read out by screen readers. Leave empty when visible text says it already.
    label: { type: String, default: '' },
})
</script>

<template>
    <span class="xl" :role="label ? 'status' : null" :aria-label="label || null" :aria-hidden="label ? null : 'true'">
        <svg :width="size" :height="size" viewBox="0 -2 192 192" aria-hidden="true">
            <circle class="xl-track" cx="96" cy="94" r="84.5" />
            <circle class="xl-ring" cx="96" cy="94" r="84.5" pathLength="100" />
            <circle class="xl-disc" cx="96" cy="94" r="68" />
            <path class="xl-hand" d="M68.5 133V76a9 9 0 0 1 18 0v35h1c1-6 5-10 9.5-10a9 9 0 0 1 9 9v7h1c1-4 4-6 8-6a8 8 0 0 1 8 8v7h1c1-5 4-8 7.5-8a8.5 8.5 0 0 1 8.5 8.5V152c0 10-4 20-10 31v19H77.5v-22c-3-8-9-13-13.5-20c-4-7-7-12-7-16c0-6 5-10 11.5-11z" />
        </svg>
    </span>
</template>

<style scoped>
.xl { display: inline-block; line-height: 0; }
.xl svg { display: block; }
.xl svg * { transform-origin: 96px 94px; }
.xl-track, .xl-ring { fill: none; stroke: #fd7700; stroke-width: 21; }
.xl-track { opacity: .2; }
.xl-ring { stroke-dasharray: 30 70; animation: xl-spin 1.2s linear infinite; }
.xl-disc { fill: #fd7700; animation: xl-press 1.2s ease-in-out infinite; }
.xl-hand { fill: #fff; animation: xl-tap 1.2s ease-in-out infinite; }
@keyframes xl-spin { to { transform: rotate(360deg); } }
@keyframes xl-press { 0%, 30%, 70%, 100% { transform: none; } 50% { transform: scale(.93); } }
@keyframes xl-tap { 0%, 100% { transform: translateY(5px); } 50% { transform: translateY(-3px) scale(.96); } }
@media (prefers-reduced-motion: reduce) {
    .xl svg * { animation: none; }
    .xl-ring { stroke-dasharray: none; }
}
</style>
