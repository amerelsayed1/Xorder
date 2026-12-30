import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { createApp, h, nextTick, reactive, ref } from 'vue'
import * as vueI18n from 'vue-i18n'
import { i18n } from '../i18n/index.js'
import * as focusModule from './useDialogFocus.js'
import * as confirmModule from '../confirm.js'
import * as alertModule from '../alert.js'
import { component } from '../image/testing.js'
import modalCode from '../Modal.vue?raw'
import dialogCode from '../Dialog.vue?raw'
import confirmCode from '../ConfirmDialog.vue?raw'
import alertCode from '../AlertDialog.vue?raw'

const modules = {
    'vue-i18n': vueI18n, './Icon.vue': { default: { render: () => h('i') } },
    './composables/useDialogFocus.js': focusModule, './confirm': confirmModule, './alert': alertModule,
}
const [Modal, Dialog, ConfirmDialog, AlertDialog] = [modalCode, dialogCode, confirmCode, alertCode].map((c) => component(c, modules))

const { confirm, confirmWithInput, resolveConfirm } = confirmModule
const settle = async () => { for (let i = 0; i < 6; i++) { await Promise.resolve(); await nextTick() } }
const $ = (s) => document.querySelector(s)
const at = () => document.activeElement
const press = (key, more = {}) => {
    const e = new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true, ...more })
    at().dispatchEvent(e)
    return e
}

let app
let page
// A list with an opener per row, a sheet, a dialog inside the sheet, and the two global windows.
beforeEach(async () => {
    i18n.global.locale.value = 'en'
    page = reactive({ rows: [1, 2], sheet: false, inner: false, dialog: false, field: false })
    const host = document.body.appendChild(document.createElement('div'))
    app = createApp({
        render: () => [
            h('main', [
                h('ul', { id: 'list' }, page.rows.map((r) => h('li', { key: r }, [h('button', { id: `open${r}` }, 'open')]))),
                page.sheet && h(Modal, { title: 'Sheet', onClose: () => { page.sheet = false } }, () => [
                    h('input', { id: 'name', onVnodeMounted: (v) => page.field && v.el.focus() }),
                    h('button', { id: 'more' }, 'more'),
                    h('button', { id: 'off', disabled: true }, 'off'),
                    page.inner && h(Dialog, { title: 'Inner', onClose: () => { page.inner = false } }, () => h('button', { id: 'in' }, 'in')),
                ]),
                page.dialog && h(Dialog, { title: 'Dialog', onClose: () => { page.dialog = false } }, () => h('input', { id: 'dname' })),
            ]),
            h(ConfirmDialog), h(AlertDialog),
        ],
    })
    app.use(i18n)
    app.mount(host)
    await settle()
    $('#open1').focus()
})
afterEach(async () => {
    resolveConfirm(false)
    alertModule.resolveAlert()
    await settle()
    app.unmount()
    document.body.innerHTML = ''
    vi.unstubAllGlobals()
})
const set = async (changes) => { Object.assign(page, changes); await settle() }

describe.each([['sheet', '.sheet'], ['dialog', '.dialog-card']])('%s', (name, box) => {
    it('takes the focus itself, not its first field, and gives it back', async () => {
        await set({ [name]: true })
        expect(at()).toBe($(box))
        press('Escape')
        await settle()
        expect($(box)).toBeNull()
        expect(at()).toBe($('#open1'))
    })
})

describe('Tab', () => {
    it('goes round inside the window in both directions, past disabled controls', async () => {
        await set({ sheet: true })
        const close = $('.sheet .icon-btn')
        press('Tab', { shiftKey: true })
        expect(at()).toBe($('#more'))
        press('Tab')
        expect(at()).toBe(close)
        press('Tab', { shiftKey: true })
        expect(at()).toBe($('#more'))
        $('#name').focus()
        expect(press('Tab').defaultPrevented).toBe(false) // in the middle the browser moves it
    })

    it('comes back in when focus was lost, as when a pressed button is disabled', async () => {
        await set({ sheet: true })
        at().blur()
        press('Tab')
        expect(at()).toBe($('.sheet .icon-btn'))
    })
})

describe('a field that focuses itself', () => {
    it('keeps the focus', async () => {
        await set({ field: true, sheet: true })
        expect(at()).toBe($('#name'))
    })
})

describe('a window over a window', () => {
    it('Escape closes only the top one, and focus goes back one step at a time', async () => {
        await set({ sheet: true })
        $('#more').focus()
        await set({ inner: true })
        expect(at()).toBe($('.dialog-card'))
        press('Tab')
        press('Tab', { shiftKey: true })
        expect(at()).toBe($('#in'))
        press('Escape')
        await settle()
        expect($('.dialog-card')).toBeNull()
        expect($('.sheet')).not.toBeNull()
        expect(at()).toBe($('#more'))
        press('Escape', { repeat: true }) // the key is still held down
        await settle()
        expect($('.sheet')).not.toBeNull()
        press('Escape')
        await settle()
        expect($('.sheet')).toBeNull()
        expect(at()).toBe($('#open1'))
    })

    it('puts a window that opens together with its sheet on top', async () => {
        await set({ sheet: true, inner: true })
        expect(at()).toBe($('.dialog-card'))
        press('Escape')
        await settle()
        expect($('.sheet')).not.toBeNull()
        expect($('.sheet').contains(at())).toBe(true)
    })

    it('a confirm over a sheet is answered alone', async () => {
        await set({ sheet: true })
        $('#more').focus()
        const answer = confirm({ danger: true })
        await settle()
        expect(at()).toBe($('.cd-btn-cancel'))
        press('Escape')
        expect(await answer).toBe(false)
        await settle()
        expect($('.sheet')).not.toBeNull()
        expect(at()).toBe($('#more'))
    })

    it('one window replaced by another still leads back to the page', async () => {
        await set({ sheet: true })
        $('#more').focus()
        await set({ sheet: false, dialog: true })
        press('Escape')
        await settle()
        expect(at()).toBe($('#open1'))
    })

    it('leaves the keys to a native dialog, such as the image editor', async () => {
        await set({ sheet: true })
        const native = $('.sheet').appendChild(document.createElement('dialog'))
        native.setAttribute('open', '')
        press('Escape')
        await settle()
        expect($('.sheet')).not.toBeNull()
    })
})

describe('the way back', () => {
    it('lands beside a control that is already gone', async () => {
        await set({ sheet: true })
        await set({ rows: [2] })
        await set({ sheet: false })
        expect(at()).toBe($('#list'))
        $('#open2').focus()
        expect($('#list').hasAttribute('tabindex')).toBe(false)
    })

    it('follows a list that reloads after the window closed', async () => {
        confirm({ danger: true })
        await settle()
        resolveConfirm(true)
        await settle()
        expect(at()).toBe($('#open1'))
        await set({ rows: [2] })
        expect(at()).toBe($('#list'))
    })

    it('does not pull focus back once the person has moved on', async () => {
        await set({ sheet: true })
        await set({ sheet: false })
        $('#open2').focus()
        await set({ rows: [2] })
        expect(at()).toBe($('#open2'))
    })

    it('uses the pressed control when the browser did not focus it (Safari)', async () => {
        at().blur()
        $('#open2').dispatchEvent(new Event('pointerdown', { bubbles: true }))
        await set({ sheet: true })
        await set({ sheet: false })
        expect(at()).toBe($('#open2'))
    })
})

describe('the confirm and alert windows', () => {
    it('Enter on Cancel does not confirm', async () => {
        const answer = vi.fn()
        confirm({}).then(answer)
        await settle()
        expect(at()).toBe($('.cd-btn-accent'))
        $('.cd-btn-cancel').focus()
        expect(press('Enter').defaultPrevented).toBe(false) // the browser presses Cancel
        await settle()
        expect(answer).not.toHaveBeenCalled()
    })

    it('focuses its field with a keyboard, and the window on a touch screen', async () => {
        confirmWithInput({ inputLabel: 'Reason' })
        await settle()
        expect(at()).toBe($('.cd-textarea'))
        resolveConfirm(false)
        await settle()
        vi.stubGlobal('matchMedia', () => ({ matches: true }))
        confirmWithInput({ inputLabel: 'Reason' })
        await settle()
        expect(at()).toBe($('.cd-card'))
    })

    it('an alert takes and returns focus', async () => {
        alertModule.alert({ message: 'No' })
        await settle()
        expect(at()).toBe($('.ad-btn'))
        press('Escape')
        await settle()
        expect(at()).toBe($('#open1'))
    })
})

describe('radio buttons', () => {
    it('count as one stop at the end of a window', async () => {
        await set({ sheet: true })
        const body = $('.sheet-body')
        body.insertAdjacentHTML('beforeend', '<input type="radio" name="r" id="r1" checked><input type="radio" name="r" id="r2">')
        $('#r1').focus()
        press('Tab')
        expect(at()).toBe($('.sheet .icon-btn'))
        press('Tab', { shiftKey: true })
        expect(at()).toBe($('#r1'))
    })
})

describe('a window written inside a page', () => {
    it('works with `active`', async () => {
        const open = ref(false)
        const other = createApp({
            setup() {
                const box = ref(null)
                focusModule.useDialogFocus(box, { active: () => open.value, onEscape: () => { open.value = false } })
                return () => open.value && h('div', { ref: box, id: 'own' }, [h('button', 'x')])
            },
        })
        other.mount(document.body.appendChild(document.createElement('div')))
        open.value = true
        await settle()
        expect(at()).toBe($('#own'))
        press('Escape')
        await settle()
        expect($('#own')).toBeNull()
        expect(at()).toBe($('#open1'))
        other.unmount()
    })
})
