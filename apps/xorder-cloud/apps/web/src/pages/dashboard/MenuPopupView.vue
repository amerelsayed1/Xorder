<script setup>
import { computed, nextTick, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import api, { ensureCsrf } from '@xorder/api-client/api.js'
import { useAuth } from '@xorder/api-client/auth.js'
import { pickLocalized } from '@xorder/ui/localize.js'
import Modal from '@xorder/ui/Modal.vue'
import ListSkeleton from '@xorder/ui/ListSkeleton.vue'
import ErrorState from '@xorder/ui/ErrorState.vue'
import FormError from '@xorder/ui/FormError.vue'
import ImageUploader from '@xorder/ui/ImageUploader.vue'
import Icon from '@xorder/ui/Icon.vue'
import { confirm } from '@xorder/ui/confirm.js'
import { alert } from '@xorder/ui/alert.js'
import MenuItemPicker from '../../components/MenuItemPicker.vue'
import { withMinDuration } from '../../lib/minLoading.js'
import { useCaps } from '../../lib/useCaps.js'
import { currencyLabel } from '../../lib/currency.js'
import { useMenuLang } from '../../lib/menuLang.js'
import { CARD_TYPES, LINE_ROLES, formFromCard, hasGoneItem, hiddenBySwitch, lineErrors, linesOf, movedOrder, newForm, newLine, payloadFrom } from '../../lib/menuPopupForm.js'

// The popup guests see when the menu opens. View only: a card changes no price
// anywhere, so this page keeps telling the owner who has to apply the offer.
const { t, locale } = useI18n()
const { langs, bilingual } = useMenuLang()
const auth = useAuth()
const { canCreate, canUpdate, canDelete } = useCaps('menu')

const URL = 'api/dashboard/menu-popup'
const BADGES = { live: 'badge-green', ready: 'badge-amber', scheduled: 'badge-indigo', off: 'badge-gray', ended: 'badge-gray', item_unavailable: 'badge-amber' }

const popup = ref(null)
const items = ref([])
const loading = ref(true)
const failed = ref(false)
const busy = ref(false) // one write at a time: every answer replaces the page's data
const form = ref(null)
const editingId = ref(null)
const errors = ref({})
const lineProblems = ref({})
const formMessage = ref('')
const mainSwitch = ref(null)

const cards = computed(() => popup.value?.cards || [])
const hasOffers = computed(() => cards.value.some((c) => c.type !== 'best_seller'))
const cur = computed(() => currencyLabel(auth.restaurant?.currency, locale.value, auth.restaurant?.currency_symbol))
const nameOf = (record, field = 'name') => pickLocalized(record, field, locale.value)

async function load() {
    loading.value = true
    failed.value = false
    try {
        const [p, i] = await withMinDuration(Promise.all([api.get(URL), api.get('api/dashboard/items')]))
        popup.value = p.data.data
        items.value = i.data.data
    } catch {
        failed.value = true
    } finally {
        loading.value = false
    }
}
onMounted(load)

/** Every write answers with the whole popup; show that instead of guessing. */
async function write(method, path, body) {
    busy.value = true
    try {
        await ensureCsrf()
        const { data } = await api[method](URL + path, body)
        popup.value = data.data
    } finally {
        busy.value = false
    }
}
async function act(method, path, body) {
    if (busy.value) return
    try {
        await write(method, path, body)
    } catch (err) {
        alert(err.response?.data?.message || t('common.save_failed'))
    }
}

const toggleAll = () => act('patch', '', { enabled: !popup.value.enabled })
/** From the notice, which goes away with its button: the focus moves to the switch. */
async function turnOn() {
    await act('patch', '', { enabled: true })
    await nextTick()
    if (popup.value.enabled) mainSwitch.value?.focus()
}
const toggleCard = (card) => act('patch', `/cards/${card.id}/status`, { is_active: !card.is_active })
const move = (index, step) => act('patch', '/cards/reorder', { order: movedOrder(cards.value, index, step) })
async function remove(card) {
    const ok = await confirm({
        title: t('common.delete'), message: t('menu_popup.confirm_delete', { name: cardTitle(card) }),
        confirmText: t('common.delete'), cancelText: t('common.cancel'), danger: true,
    })
    if (ok) await act('delete', `/cards/${card.id}`)
}

function cardTitle(card) {
    return (card.type === 'best_seller' ? nameOf(card.lines[0]) : nameOf(card, 'title')) || t(`menu_popup.type_${card.type}`)
}
const cardImage = (card) => (card.type === 'best_seller' ? card.lines[0]?.image_url : card.image_url)
const lineText = (l) => (l.quantity > 1 ? `${l.quantity} × ${nameOf(l)}` : nameOf(l))
function cardSummary(card) {
    const list = (role) => card.lines.filter((l) => l.role === role).map(lineText).join(' + ')
    if (card.type === 'deal') return t('menu_popup.summary_deal', { buy: list('buy'), get: list('get') })
    if (card.type === 'combo') return `${list('item')} · ${Number(card.price).toFixed(2)} ${cur.value}`
    return ''
}
/** "2027-01-05T09:00" is already the restaurant's own time: show it, don't convert it. */
const when = (local) => local.replace('T', ' ')
function cardDates(card) {
    if (card.starts_at && card.ends_at) return t('menu_popup.dates_between', { from: when(card.starts_at), to: when(card.ends_at) })
    if (card.starts_at) return t('menu_popup.dates_from', { from: when(card.starts_at) })
    return card.ends_at ? t('menu_popup.dates_until', { to: when(card.ends_at) }) : ''
}
/** Names the item to fix when that is what hides the card. */
function hiddenBy(card) {
    if (card.status !== 'item_unavailable') return ''
    if (hasGoneItem(card)) return t('menu_popup.hidden_by_gone')
    return t('menu_popup.hidden_by', { names: card.lines.filter((l) => !l.is_available).map((l) => nameOf(l)).join(', ') })
}
/** With the popup switched off nothing is showing, whatever the card says. */
const shownStatus = (card) => (card.status === 'live' && !popup.value.enabled ? 'ready' : card.status)

function clearErrors() {
    errors.value = {}
    lineProblems.value = {}
    formMessage.value = ''
}
function open(next, id) {
    form.value = next
    editingId.value = id
    clearErrors()
}
const openCreate = () => open(newForm('best_seller'), null)
const openEdit = (card) => open(formFromCard(card, langs.value), card.id)
function setType(type) {
    // The lines change with the kind; what was written stays for the new one.
    if (form.value.type !== type) Object.assign(form.value, { type, lines: LINE_ROLES[type].map(newLine) })
    clearErrors()
}
const addLine = (role) => form.value.lines.push(newLine(role))
const removeLine = (line) => form.value.lines.splice(form.value.lines.indexOf(line), 1)

async function save() {
    if (busy.value) return // guard against a double click
    clearErrors()
    const saving = form.value
    try {
        if (editingId.value) await write('put', `/cards/${editingId.value}`, payloadFrom(form.value))
        else await write('post', '/cards', payloadFrom(form.value))
        if (form.value === saving) form.value = null
    } catch (err) {
        // The sheet was closed, or another card opened, while this one was saving.
        if (form.value !== saving) return alert(err.response?.data?.message || t('common.save_failed'))
        errors.value = err.response?.data?.errors || {}
        lineProblems.value = lineErrors(errors.value, saving)
        formMessage.value = Object.keys(errors.value).length ? t('menu_popup.fix_errors') : (err.response?.data?.message || t('common.save_failed'))
    }
}
</script>

<template>
    <div class="space-y-6">
        <div class="page-head">
            <div class="page-head-titles">
                <h1 class="page-title">{{ t('menu_popup.title') }}</h1>
                <p class="page-sub" style="color:var(--body)">{{ t('menu_popup.subtitle') }}</p>
            </div>
            <div class="page-head-actions">
                <button v-if="canCreate && popup" class="btn btn-accent head-btn" @click="openCreate"><Icon name="plus" :size="16" />{{ t('menu_popup.new') }}</button>
            </div>
        </div>

        <div v-if="loading" class="card overflow-hidden"><ListSkeleton /></div>
        <ErrorState v-else-if="failed" @retry="load" />

        <template v-else>
            <div class="live" role="status">
                <div v-if="hiddenBySwitch(popup)" class="notice notice-off">
                    <Icon name="info" :size="18" />
                    <div class="notice-text"><strong>{{ t('menu_popup.off_title') }}</strong><p>{{ t('menu_popup.off_body') }}</p></div>
                    <button v-if="canUpdate" type="button" class="btn btn-accent head-btn" :disabled="busy" @click="turnOn">{{ t('menu_popup.turn_on') }}</button>
                </div>
            </div>

            <section class="card p-4 master">
                <div class="min-w-0">
                    <h2 id="popup-switch" class="h-card">{{ t('menu_popup.show_popup') }}</h2>
                    <p v-if="!hiddenBySwitch(popup)" class="help">{{ popup.enabled ? t('menu_popup.on_hint') : t('menu_popup.off_hint') }}</p>
                </div>
                <button ref="mainSwitch" type="button" class="switch" role="switch" :class="{ on: popup.enabled }" :aria-checked="popup.enabled"
                    aria-labelledby="popup-switch" :disabled="!canUpdate || busy" @click="toggleAll"></button>
            </section>

            <p v-if="hasOffers" class="notice"><Icon name="info" :size="18" /><span>{{ t('menu_popup.cashier_notice') }}</span></p>

            <div class="card overflow-hidden">
                <div v-if="!cards.length" class="empty-card">
                    <h2 class="h-card">{{ t('menu_popup.empty_title') }}</h2>
                    <p class="help">{{ t('menu_popup.empty_body') }}</p>
                    <button v-if="canCreate" class="btn btn-accent head-btn" @click="openCreate"><Icon name="plus" :size="16" />{{ t('menu_popup.new') }}</button>
                </div>

                <ul v-else>
                    <li v-for="(card, i) in cards" :key="card.id" class="row">
                        <div v-if="canUpdate" class="order">
                            <button class="icon-btn" :disabled="i === 0 || busy" :aria-label="t('menu_popup.move_up', { name: cardTitle(card) })" @click="move(i, -1)"><Icon name="chevronUp" :size="17" /></button>
                            <button class="icon-btn" :disabled="i === cards.length - 1 || busy" :aria-label="t('menu_popup.move_down', { name: cardTitle(card) })" @click="move(i, 1)"><Icon name="chevronDown" :size="17" /></button>
                        </div>
                        <img v-if="cardImage(card)" :src="cardImage(card)" alt="" class="thumb" />
                        <div v-else class="thumb thumb-empty"><Icon :name="card.type === 'best_seller' ? 'star' : 'tag'" :size="18" /></div>
                        <div class="row-main">
                            <div class="row-name">{{ cardTitle(card) }}</div>
                            <div class="row-sub">{{ t(`menu_popup.type_${card.type}`) }}<template v-if="cardSummary(card)"> · {{ cardSummary(card) }}</template></div>
                            <div v-if="cardDates(card)" class="row-sub">{{ cardDates(card) }}</div>
                            <div v-if="hiddenBy(card)" class="row-warn">{{ hiddenBy(card) }}</div>
                        </div>
                        <div class="row-end">
                            <span class="badge" :class="BADGES[shownStatus(card)]">{{ t(`menu_popup.status_${shownStatus(card)}`) }}</span>
                            <button type="button" class="switch" role="switch" :class="{ on: card.is_active }" :aria-checked="card.is_active"
                                :aria-label="t('menu_popup.card_switch', { name: cardTitle(card) })" :disabled="!canUpdate || busy" @click="toggleCard(card)"></button>
                            <button v-if="canUpdate" class="icon-btn" :aria-label="t('common.edit')" :title="t('common.edit')" @click="openEdit(card)"><Icon name="edit" :size="17" /></button>
                            <button v-if="canDelete" class="icon-btn icon-btn-danger" :disabled="busy" :aria-label="t('common.delete')" :title="t('common.delete')" @click="remove(card)"><Icon name="trash" :size="17" /></button>
                        </div>
                    </li>
                </ul>
            </div>
        </template>

        <Modal v-if="form" :title="editingId ? t('menu_popup.edit') : t('menu_popup.new')" @close="form = null">
            <div class="space-y-4">
                <section v-if="!editingId" class="types" role="group" :aria-label="t('menu_popup.kind')">
                    <button v-for="type in CARD_TYPES" :key="type" type="button" class="type" :class="{ on: form.type === type }"
                        :aria-pressed="form.type === type" @click="setType(type)">
                        <strong>{{ t(`menu_popup.type_${type}`) }}</strong>
                        <span>{{ t(`menu_popup.type_${type}_hint`) }}</span>
                    </button>
                </section>

                <p v-if="form.type !== 'best_seller'" class="notice"><Icon name="info" :size="18" /><span>{{ t('menu_popup.cashier_notice') }}</span></p>

                <section v-if="form.type !== 'best_seller'" class="card p-4 space-y-3">
                    <label v-for="lng in langs" :key="'t' + lng" class="block" :dir="lng === 'ar' ? 'rtl' : 'ltr'">
                        <span class="label">{{ t(bilingual ? `menu_popup.offer_title_${lng}` : 'menu_popup.offer_title') }}</span>
                        <input v-model="form['title_' + lng]" class="input" maxlength="150" />
                        <FormError :errors="errors" :field="'title_' + lng" />
                    </label>
                    <label v-for="lng in langs" :key="'x' + lng" class="block" :dir="lng === 'ar' ? 'rtl' : 'ltr'">
                        <span class="label">{{ t(bilingual ? `menu_popup.offer_text_${lng}` : 'menu_popup.offer_text') }}</span>
                        <textarea v-model="form['text_' + lng]" class="input" rows="2" maxlength="500"></textarea>
                        <FormError :errors="errors" :field="'text_' + lng" />
                    </label>
                    <p class="help">{{ t('menu_popup.offer_text_hint') }}</p>
                </section>

                <section v-for="role in LINE_ROLES[form.type]" :key="role" class="card p-4 space-y-3">
                    <h3 class="h-card">{{ t(`menu_popup.lines_${form.type}_${role}`) }}</h3>
                    <div v-for="line in linesOf(form, role)" :key="line.key" class="line">
                        <p v-if="line.gone && line.menu_item_id === null && !line.typed" class="row-warn">{{ t('menu_popup.replace_gone', { name: nameOf(line.gone) }) }}</p>
                        <div v-if="line.typed" class="grid gap-2" :class="{ 'sm:grid-cols-2': bilingual }">
                            <input v-for="lng in langs" :key="lng" v-model="line['name_' + lng]" class="input typed" maxlength="150" :dir="lng === 'ar' ? 'rtl' : 'ltr'"
                                :placeholder="t(bilingual ? `menu_popup.typed_name_${lng}` : 'menu_popup.typed_name')" :aria-label="t(bilingual ? `menu_popup.typed_name_${lng}` : 'menu_popup.typed_name')" />
                        </div>
                        <MenuItemPicker v-else v-model="line.menu_item_id" :items="items" />
                        <p v-if="lineProblems[line.key]" class="text-xs text-red-600">{{ lineProblems[line.key] }}</p>
                        <div v-if="form.type !== 'best_seller'" class="line-foot">
                            <label class="qty">{{ t('menu_popup.quantity') }}
                                <input v-model.number="line.quantity" type="number" min="1" max="99" inputmode="numeric" class="input" />
                            </label>
                            <button type="button" class="link" @click="line.typed = !line.typed">{{ line.typed ? t('menu_popup.pick_from_menu') : t('menu_popup.type_name') }}</button>
                            <button v-if="linesOf(form, role).length > 1" type="button" class="link link-danger" @click="removeLine(line)">{{ t('menu_popup.remove_line') }}</button>
                        </div>
                    </div>
                    <p v-if="form.type !== 'best_seller' && linesOf(form, role).some((l) => l.typed)" class="help">{{ t('menu_popup.typed_hint') }}</p>
                    <button v-if="form.type !== 'best_seller' && form.lines.length < 10" type="button" class="btn btn-ghost btn-sm" @click="addLine(role)">+ {{ t('menu_popup.add_line') }}</button>

                    <template v-if="role === 'get'">
                        <label v-for="lng in langs" :key="'b' + lng" class="block" :dir="lng === 'ar' ? 'rtl' : 'ltr'">
                            <span class="label">{{ t(bilingual ? `menu_popup.benefit_${lng}` : 'menu_popup.benefit') }}</span>
                            <input v-model="form['benefit_' + lng]" class="input" maxlength="120" :placeholder="lng === 'ar' ? 'مجانًا' : 'Free'" />
                            <FormError :errors="errors" :field="'benefit_' + lng" />
                        </label>
                        <p class="help">{{ t('menu_popup.benefit_hint') }}</p>
                    </template>
                </section>
                <FormError :errors="errors" field="lines" />

                <section v-if="form.type === 'combo'" class="card p-4">
                    <label class="block"><span class="label">{{ t('menu_popup.combo_price') }} ({{ cur }})</span>
                        <input v-model="form.price" type="number" min="0.01" step="0.01" inputmode="decimal" class="input" />
                    </label>
                    <FormError :errors="errors" field="price" />
                </section>

                <section v-if="form.type !== 'best_seller'" class="card p-4">
                    <ImageUploader v-model="form.image_url" folder="items" placement="popup" :label="t('menu_popup.photo')" />
                    <FormError :errors="errors" field="image_url" />
                </section>

                <section class="card p-4 space-y-3">
                    <h3 class="h-card">{{ t('menu_popup.when') }}</h3>
                    <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
                        <label class="block min-w-0"><span class="label">{{ t('menu_popup.starts_at') }}</span>
                            <input v-model="form.starts_at" type="datetime-local" class="input" />
                            <FormError :errors="errors" field="starts_at" />
                        </label>
                        <label class="block min-w-0"><span class="label">{{ t('menu_popup.ends_at') }}</span>
                            <input v-model="form.ends_at" type="datetime-local" class="input" />
                            <FormError :errors="errors" field="ends_at" />
                        </label>
                    </div>
                    <p class="help">{{ t('menu_popup.when_hint') }} <bdi dir="ltr">{{ popup.timezone }}</bdi></p>
                    <div class="flex items-center gap-3">
                        <button type="button" class="switch" role="switch" :class="{ on: form.is_active }" :aria-checked="form.is_active" aria-labelledby="card-active" @click="form.is_active = !form.is_active"></button>
                        <span id="card-active" class="label">{{ t('menu_popup.card_active') }}</span>
                    </div>
                    <FormError :errors="errors" field="is_active" />
                </section>

                <p v-if="formMessage" class="text-sm text-red-600" role="alert">{{ formMessage }}</p>
                <div class="actions">
                    <button class="btn btn-ghost" :disabled="busy" @click="form = null">{{ t('common.cancel') }}</button>
                    <button class="btn btn-accent" :disabled="busy" @click="save">{{ busy ? t('common.saving') : t('common.save') }}</button>
                </div>
            </div>
        </Modal>
    </div>
</template>

<style scoped>
/* Colours come from the shared theme variables only. */
.head-btn { min-height: 44px; }
.help { font-size: 13.5px; color: var(--body); margin: 0; }
.master { display: flex; align-items: center; justify-content: space-between; gap: 16px; }
.switch { flex: none; }
.switch:disabled { opacity: .55; cursor: not-allowed; }
.notice { display: flex; gap: 10px; align-items: flex-start; padding: 12px 14px; border-radius: 10px;
    background: var(--amber-soft); color: var(--ink); font-size: 14px; line-height: 1.6; }
.notice :deep(svg) { flex: none; margin-top: 2px; color: var(--amber); }
/* Always in the page, so a screen reader hears the notice arrive; no gap while empty. */
.live:empty { margin: 0; }
.notice-off { flex-wrap: wrap; align-items: center; border: 1px solid var(--amber); }
.notice-off :deep(svg) { margin-top: 0; }
.notice-text { flex: 1 1 200px; min-width: 0; }
.notice-text strong { font-size: 15.5px; }
.notice-text p { margin: 0; }
.empty-card { padding: 48px 24px; display: flex; flex-direction: column; align-items: center; text-align: center; gap: 10px; }
.empty-card .help { max-width: 420px; }

.row { display: flex; align-items: center; gap: 12px; padding: 12px 16px; border-top: 1px solid var(--line); }
.row:first-child { border-top: 0; }
.order { display: flex; flex-direction: column; flex: none; }
.order .icon-btn:disabled { opacity: .3; }
.thumb { width: 48px; height: 48px; border-radius: 10px; object-fit: cover; flex: none; }
.thumb-empty { display: grid; place-items: center; background: var(--accent-soft); color: var(--p-primary-700); }
.row-main { flex: 1; min-width: 0; overflow-wrap: anywhere; }
.row-name { font-size: 15.5px; font-weight: 600; color: var(--ink); }
.row-sub { font-size: 13px; color: var(--body); }
.row-warn { font-size: 13px; color: var(--amber); font-weight: 600; margin: 0; }
.row-end { display: flex; align-items: center; gap: 8px; flex: none; }
@media (max-width: 639px) {
    .row { flex-wrap: wrap; padding: 12px; }
    .row-main { flex-basis: 55%; }
    .row-end { width: 100%; }
    .row-end .badge { margin-inline-end: auto; }
    .row .icon-btn { width: 44px; height: 44px; }
}

.types { display: grid; gap: 8px; }
.type { text-align: start; padding: 12px 14px; border: 1px solid var(--line); border-radius: 10px; background: var(--card); display: grid; gap: 2px; }
.type strong { color: var(--ink); font-size: 15px; }
.type span { color: var(--body); font-size: 13.5px; }
.type.on { border-color: var(--accent); background: var(--accent-soft); }
.line { display: grid; gap: 8px; }
.line + .line { border-top: 1px solid var(--line); padding-top: 12px; }
.typed { margin-top: 0; }
.line-foot { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 16px; }
.qty { display: flex; align-items: center; gap: 8px; font-size: 14px; color: var(--ink); }
.qty .input { width: 76px; margin-top: 0; }
.link { min-height: 40px; font-size: 14px; font-weight: 600; color: var(--p-primary-700); }
.link:hover { text-decoration: underline; }
.link-danger { color: var(--red, #c0392b); }
.actions { display: flex; justify-content: flex-end; gap: 10px; }
.actions .btn { min-height: 44px; }
</style>
