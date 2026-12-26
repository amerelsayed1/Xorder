<script setup>
// Counter QR (guest paging, shared QR): the restaurant's ONE standing QR. Print it
// once and put it where customers wait. A customer scans it, types the number on
// their slip, and follows their order on their phone. Read-only: nothing here is
// edited, only shown and downloaded, so it stays usable on a lapsed plan.
import { ref, computed, onMounted } from 'vue'
import { useI18n } from 'vue-i18n'
import api from '@xorder/api-client/api.js'
import ListSkeleton from '@xorder/ui/ListSkeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import Icon from '@xorder/ui/Icon.vue'
import { useAuth } from '@xorder/api-client/auth.js'
import SettingsHeader from './SettingsHeader.vue'

const { t, locale } = useI18n()
// The counter code prints in the restaurant's QR design (dynamic-qr D11), on the
// same Brand hero print page as the menu and table codes. That page needs the
// QR builder's plan feature.
const auth = useAuth()
const canPrintQr = computed(() => auth.hasFeature('qr_menu'))
const PRINTS = ['poster_a4', 'poster_a5', 'sticker_8']

const loading = ref(true)
const failed = ref(false)
const svg = ref('')
const url = ref('')
const slug = ref('')
// Guest paging per till (docs/features/guest-paging-per-terminal): each active
// till's own counter QR. The restaurant-wide code below stays as the fallback.
const tills = ref([])
const allTillIds = computed(() => tills.value.map((t) => t.id).join(','))
const branchName = (b) => (b ? (locale.value === 'ar' ? (b.name_ar || b.name_en) : (b.name_en || b.name_ar)) : '')

async function load() {
    loading.value = true
    failed.value = false
    try {
        const [{ data }, tillRes] = await Promise.all([
            api.get('api/dashboard/pager-qr'),
            api.get('api/dashboard/pager-qr/terminals'),
        ])
        tills.value = tillRes.data.data
        svg.value = data.data.svg
        url.value = data.data.join_url
        slug.value = new URL(data.data.join_url, window.location.origin).hostname.split('.')[0]
    } catch {
        failed.value = true
    } finally {
        loading.value = false
    }
}

async function download() {
    const res = await api.get('api/dashboard/pager-qr/download', { responseType: 'blob' })
    const blobUrl = URL.createObjectURL(res.data)
    const a = document.createElement('a')
    a.href = blobUrl
    a.download = `qr-counter-${slug.value || 'restaurant'}.png`
    a.click()
    URL.revokeObjectURL(blobUrl)
}

async function downloadTill(till) {
    const res = await api.get(`api/dashboard/pager-qr/terminals/${till.id}/download`, { responseType: 'blob' })
    const blobUrl = URL.createObjectURL(res.data)
    const a = document.createElement('a')
    a.href = blobUrl
    a.download = `qr-counter-${slug.value || 'restaurant'}-till-${till.id}.png`
    a.click()
    URL.revokeObjectURL(blobUrl)
}

onMounted(load)
</script>

<template>
    <SettingsHeader :title="t('pagerQr.title')" :desc="t('pagerQr.intro')" />

    <div class="set-card">
        <ListSkeleton v-if="loading" :rows="3" />
        <ErrorState v-else-if="failed" @retry="load" />

        <div v-else class="pq">
            <section class="pq-tills">
                <strong>{{ t('pagerQr.tills_title') }}</strong>
                <p class="set-inset-hint">{{ t('pagerQr.tills_intro') }}</p>
                <p v-if="!tills.length" class="pq-empty">{{ t('pagerQr.tills_empty') }}</p>
                <template v-else>
                    <div class="pq-till-grid">
                        <div v-for="till in tills" :key="till.id" class="pq-till">
                            <div class="pq-box pq-box-sm" v-html="till.svg"></div>
                            <strong><bdi>{{ till.name }}</bdi></strong>
                            <span v-if="till.branch" class="pq-branch"><bdi>{{ branchName(till.branch) }}</bdi></span>
                            <div class="pq-print-row">
                                <button type="button" class="btn btn-ghost act-btn" @click="downloadTill(till)">{{ t('pagerQr.till_download') }}</button>
                                <RouterLink v-if="canPrintQr" class="btn btn-ghost act-btn" target="_blank"
                                            :to="{ name: 'dashboard.qr_print', query: { template: 'poster_a5', source: 'counter', tills: String(till.id) } }">
                                    <Icon name="qr" :size="16" />{{ t('pagerQr.till_print') }}
                                </RouterLink>
                            </div>
                        </div>
                    </div>
                    <div v-if="canPrintQr" class="pq-print-row">
                        <RouterLink v-for="p in PRINTS" :key="p" class="btn btn-ghost act-btn" target="_blank"
                                    :to="{ name: 'dashboard.qr_print', query: { template: p, source: 'counter', tills: allTillIds } }">
                            <Icon name="qr" :size="16" />{{ t('pagerQr.tills_print_all') }} · {{ t(`qrb.t_${p}`) }}
                        </RouterLink>
                    </div>
                </template>
            </section>

            <strong>{{ t('pagerQr.shared_title') }}</strong>
            <p class="set-inset-hint pq-shared-intro">{{ t('pagerQr.shared_intro') }}</p>
            <div class="pq-code">
                <div class="pq-box" v-html="svg"></div>
                <button type="button" class="btn btn-dark" @click="download">{{ t('pagerQr.download') }}</button>
                <p class="pq-url" dir="ltr">{{ url }}</p>
            </div>

            <div v-if="canPrintQr" class="pq-print">
                <strong>{{ t('pagerQr.print_title') }}</strong>
                <div class="pq-print-row">
                    <RouterLink v-for="p in PRINTS" :key="p" class="btn btn-ghost act-btn" target="_blank"
                                :to="{ name: 'dashboard.qr_print', query: { template: p, source: 'counter' } }">
                        <Icon name="qr" :size="16" />{{ t(`qrb.t_${p}`) }}
                    </RouterLink>
                </div>
                <RouterLink class="pq-design-link" :to="{ name: 'dashboard.qr_builder' }">{{ t('pagerQr.design_link') }}</RouterLink>
            </div>

            <ol class="pq-steps">
                <li>{{ t('pagerQr.step1') }}</li>
                <li>{{ t('pagerQr.step2') }} <bdi class="pq-example" dir="ltr">MAIN-2026-000042</bdi></li>
                <li>{{ t('pagerQr.step3') }}</li>
            </ol>

            <p class="set-inset-hint">{{ t('pagerQr.note') }}</p>
        </div>
    </div>
</template>

<style scoped>
.pq { display: grid; gap: 24px; justify-items: start; }
.pq-code { display: grid; gap: 12px; justify-items: center; }
.pq-box { width: 15rem; height: 15rem; max-width: 100%; background: #fff; padding: 8px; border-radius: 12px; border: 1px solid var(--line); }
.pq-box > :deep(svg) { width: 100%; height: 100%; display: block; }
.pq-print { display: grid; gap: 8px; }
.pq-print-row { display: flex; flex-wrap: wrap; gap: 8px; }
.pq-design-link { font-size: 13px; color: var(--accent); text-decoration: underline; justify-self: start; }
.pq-url { margin: 0; font-size: 13px; color: var(--muted); word-break: break-all; text-align: center; }
.pq-tills { display: grid; gap: 10px; width: 100%; padding-bottom: 20px; border-bottom: 1px solid var(--line); }
.pq-till-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(11rem, 1fr)); gap: 16px; }
.pq-till { display: grid; gap: 6px; justify-items: center; text-align: center; }
.pq-box-sm { width: 9rem; height: 9rem; }
.pq-branch { font-size: 13px; color: var(--muted); }
.pq-empty { margin: 0; color: var(--muted); }
.pq-shared-intro { margin-top: -18px; }
.pq-steps { margin: 0; padding-inline-start: 1.25rem; display: grid; gap: 10px; max-width: 46ch; line-height: 1.55; }
.pq-example { white-space: nowrap; font-weight: 700; }
</style>
