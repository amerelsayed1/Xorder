<script setup>
import { computed, watch, onMounted } from 'vue'
import { useLocale } from '../composables/useLocale'
import { useTillPager } from '../composables/useTillPager'
import { readableOn } from '../lib/contrast'

// Guest paging per till (docs/features/guest-paging-per-terminal): what a client
// sees after scanning the QR standing at the till they paid at. The newest paid
// order of that till is offered first ("Is this your order? 17"); the one or two
// before it are one tap away. Numbers only, never items or names (BR-6).

const props = defineProps({ token: { type: String, required: true } })

// Language exactly as on the type-your-number page (shared remembered choice).
const LANG_KEY = 'xorder.track_lang'
function storedLang() {
    try {
        const v = localStorage.getItem(LANG_KEY)
        return v === 'ar' || v === 'en' ? v : null
    } catch {
        return null
    }
}
const phoneLang = (navigator.language || '').toLowerCase().startsWith('en') ? 'en' : 'ar'
const { locale, isAr, t } = useLocale(storedLang() || phoneLang)

const { phase, restaurant, tillName, orders, problem, busy, checking, stale, load, choose } = useTillPager(props.token)

const bilingual = computed(() => restaurant.value?.bilingual !== false)
const restaurantName = computed(() => {
    const r = restaurant.value
    if (!r) return ''
    return (isAr.value ? (r.name_ar || r.name_en) : (r.name_en || r.name_ar)) || r.name || ''
})

let languageApplied = false
watch(restaurant, (r) => {
    if (!r || languageApplied) return
    languageApplied = true
    const fallback = r.default_language === 'en' ? 'en' : 'ar'
    locale.value = r.bilingual === false ? fallback : (storedLang() || fallback)
})

const accent = computed(() => restaurant.value?.brand_color || '#f59e0b')
const theme = computed(() => ({ '--accent': accent.value, '--on-accent': readableOn(accent.value) }))

watch([restaurantName, locale], () => {
    if (restaurantName.value) document.title = restaurantName.value
})
onMounted(() => {
    const meta = document.createElement('meta')
    meta.name = 'robots'
    meta.content = 'noindex'
    document.head.appendChild(meta)
})

const toggleLang = () => {
    locale.value = isAr.value ? 'en' : 'ar'
    try { localStorage.setItem(LANG_KEY, locale.value) } catch { /* storage unavailable */ }
}

const newest = computed(() => orders.value[0] || null)
const others = computed(() => orders.value.slice(1))
// The type-your-number page, keeping ?r=<slug> on a bare host.
const typeHref = computed(() => `/menu/p${window.location.search}`)

const message = computed(() => ({
    gone: t('till_gone'),
    busy: t('join_busy'),
    error: t('error_generic'),
})[problem.value] || '')
</script>

<template>
    <main class="pj" :style="theme" :dir="isAr ? 'rtl' : 'ltr'">
        <header class="pj-head">
            <div class="pj-brand">
                <img v-if="restaurant?.logo_url" :src="restaurant.logo_url" alt="" class="pj-logo">
                <span v-if="restaurantName" class="pj-name">{{ restaurantName }}<template v-if="tillName"> · <bdi>{{ tillName }}</bdi></template></span>
            </div>
            <button v-if="restaurant && bilingual" type="button" class="pj-lang" @click="toggleLang">{{ isAr ? 'English' : 'عربي' }}</button>
        </header>

        <section class="pj-body" aria-live="polite">
            <template v-if="phase === 'loading'">
                <p v-if="stale" class="pj-msg">{{ t('track_reconnecting_first') }}</p>
                <span v-else class="pj-spin" role="status" aria-label="Loading… / جارٍ التحميل…"><i></i><i></i><i></i></span>
            </template>

            <p v-else-if="phase === 'found'" class="pj-msg">{{ t('join_found') }}</p>

            <p v-else-if="phase === 'inactive'" class="pj-msg">{{ t('till_inactive') }}</p>

            <p v-else-if="phase === 'unavailable'" class="pj-msg">{{ t('track_unavailable') }}</p>

            <template v-else>
                <div v-if="newest" class="tj-card">
                    <p class="pj-title">{{ t('till_is_this_yours') }}</p>
                    <p class="tj-label">{{ t('till_order_label') }}</p>
                    <p class="tj-ref" dir="ltr"><bdi>{{ newest.ref }}</bdi></p>
                    <p v-if="newest.shift_ref" class="tj-shift">{{ t('till_shift_label') }} <bdi dir="ltr">{{ newest.shift_ref }}</bdi></p>
                    <button type="button" class="pj-btn" :disabled="busy" @click="choose(newest.id)">
                        {{ busy ? t('join_looking') : t('till_yes') }}
                    </button>

                    <template v-if="others.length">
                        <p class="tj-others-label">{{ t('till_others') }}</p>
                        <div class="tj-others">
                            <button v-for="o in others" :key="o.id" type="button" class="tj-other" :disabled="busy" @click="choose(o.id)">
                                <bdi dir="ltr">{{ o.ref }}</bdi>
                                <small v-if="o.shift_ref">{{ t('till_shift_label') }} <bdi dir="ltr">{{ o.shift_ref }}</bdi></small>
                            </button>
                        </div>
                    </template>
                </div>

                <div v-else class="tj-card">
                    <p class="pj-msg">{{ checking ? t('till_checking') : t('till_empty') }}</p>
                    <button type="button" class="pj-btn" :disabled="checking" @click="load()">{{ t('till_retry') }}</button>
                </div>

                <p v-if="message" class="pj-problem" role="alert">{{ message }}</p>

                <a class="tj-type" :href="typeHref">{{ t('till_type_instead') }}</a>
            </template>
        </section>

        <footer class="pj-foot">{{ t('powered_by') }} <strong>Xorder</strong></footer>
    </main>
</template>

<style scoped>
.pj {
    min-height: 100dvh;
    display: flex;
    flex-direction: column;
    background: #fffaf3;
    color: #1f1a14;
    font-family: 'Tajawal', ui-sans-serif, system-ui, sans-serif;
}
.pj-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 16px; }
.pj-brand { display: flex; align-items: center; gap: 10px; min-width: 0; }
.pj-logo { width: 36px; height: 36px; border-radius: 10px; object-fit: cover; flex: none; }
.pj-name { font-weight: 700; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.pj-lang { border: 1px solid #e4d8c4; background: #fff; border-radius: 999px; padding: 6px 14px; font-size: 14px; cursor: pointer; color: inherit; }

.pj-body { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 16px; padding: 16px 20px 32px; text-align: center; }
.pj-msg { margin: 0; font-size: 18px; color: #625b52; max-width: 28ch; }

.pj-form { width: min(100%, 420px); display: flex; flex-direction: column; gap: 14px; align-items: stretch; }
.pj-title { font-size: 22px; font-weight: 700; }
.pj-input {
    width: 100%; box-sizing: border-box; text-align: center; font-size: clamp(32px, 11vw, 48px); font-weight: 700;
    letter-spacing: 0.06em; font-variant-numeric: tabular-nums; padding: 14px 12px; border-radius: 16px;
    border: 2px solid #e4d8c4; background: #fff; color: #1f1a14; text-transform: uppercase;
}
.pj-input:focus { outline: none; border-color: var(--accent); box-shadow: 0 0 0 3px color-mix(in srgb, var(--accent) 25%, transparent); }
.pj-input::placeholder { color: #cdbfa8; }
.pj-hint { margin: 0; font-size: 15px; color: #625b52; }
.pj-example { white-space: nowrap; font-weight: 700; }
.pj-problem { margin: 0; font-size: 16px; color: #8a4b00; background: #fff3e0; border-radius: 12px; padding: 10px 14px; }

.pj-btn { min-height: 54px; border: 0; border-radius: 14px; background: var(--accent); color: var(--on-accent); font-size: 18px; font-weight: 700; cursor: pointer; }
.pj-btn:disabled { opacity: 0.6; cursor: default; }
.pj-foot { text-align: center; font-size: 13px; color: #8a8174; padding: 12px 16px 20px; }

.pj-spin { display: inline-flex; gap: 8px; }
.pj-spin i { width: 12px; height: 12px; border-radius: 50%; background: #e4d8c4; }
@media (prefers-reduced-motion: no-preference) {
    .pj-spin i { animation: pj-dot 1s ease-in-out infinite; }
    .pj-spin i:nth-child(2) { animation-delay: 0.15s; }
    .pj-spin i:nth-child(3) { animation-delay: 0.3s; }
    @keyframes pj-dot { 0%, 100% { background: #e4d8c4; } 50% { background: #8a8174; } }
}

.tj-card { width: min(100%, 420px); display: flex; flex-direction: column; gap: 12px; align-items: stretch; }
.tj-label { margin: 0; font-size: 15px; color: #625b52; }
.tj-ref { margin: -6px 0 0; font-size: clamp(64px, 24vw, 104px); font-weight: 800; line-height: 1; font-variant-numeric: tabular-nums; color: var(--accent); }
.tj-shift { margin: 0; font-size: 16px; color: #625b52; }
.tj-others-label { margin: 8px 0 0; font-size: 15px; color: #625b52; }
.tj-others { display: flex; gap: 10px; justify-content: center; flex-wrap: wrap; }
.tj-other {
    min-width: 96px; min-height: 64px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px;
    border: 2px solid #e4d8c4; background: #fff; border-radius: 14px; font-size: 28px; font-weight: 700;
    font-variant-numeric: tabular-nums; color: inherit; cursor: pointer; padding: 6px 14px;
}
.tj-other small { font-size: 12px; font-weight: 500; color: #625b52; }
.tj-other:disabled { opacity: 0.6; cursor: default; }
.tj-type { font-size: 15px; color: #625b52; text-decoration: underline; text-underline-offset: 3px; }
</style>
