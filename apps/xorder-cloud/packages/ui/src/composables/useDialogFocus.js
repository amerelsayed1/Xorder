import { nextTick, onBeforeMount, onBeforeUnmount, onMounted, watch } from 'vue'

// Keyboard focus for every window that covers the page: it moves in when the
// window opens, Tab stays inside, Escape closes only the top window, and focus
// goes back to the control that opened it.
//
//   const card = ref(null)
//   useDialogFocus(card, { onEscape: () => emit('close') })            // its own component, under v-if
//   useDialogFocus(card, { active: () => open.value, onEscape: ... })  // window written inside a page
//
// The window itself takes the focus, not its first field: on a phone that would
// open the keyboard. `initial` may return another element. A field the content
// focuses by itself is left alone.

// Open windows, the top one last.
const stack = []
const topOf = () => stack[stack.length - 1]
const outside = () => !document.activeElement || document.activeElement === document.body

const FOCUSABLE = 'a[href], button, input, select, textarea, summary, [contenteditable="true"], [tabindex]'

// Safari does not focus a button that is clicked, so the last pressed control is remembered.
let pressed = null

function visible(el) {
    return el.checkVisibility ? el.checkVisibility({ visibilityProperty: true }) : true
}
function stopsIn(root) {
    return [...root.querySelectorAll(FOCUSABLE)].filter((el) => el.tabIndex >= 0 && !el.matches(':disabled, input[type="hidden"]') && visible(el))
}
// Radio buttons with one name are a single Tab stop.
function sameStop(a, b) {
    return a === b || (a.type === 'radio' && b.type === 'radio' && Boolean(a.name) && a.name === b.name && a.form === b.form)
}

function keepTabInside(e, root) {
    const stops = stopsIn(root)
    const at = document.activeElement
    if (at !== root && root.contains(at)) {
        const side = e.shiftKey ? Node.DOCUMENT_POSITION_PRECEDING : Node.DOCUMENT_POSITION_FOLLOWING
        if (stops.some((el) => !sameStop(el, at) && at.compareDocumentPosition(el) & side)) return
    }
    e.preventDefault()
    const edge = e.shiftKey ? stops[stops.length - 1] : stops[0]
    const target = edge && (stops.find((el) => sameStop(el, edge) && el.checked) || edge)
    ;(target || root).focus()
}

function onKey(e) {
    const top = topOf()
    // A native <dialog> (the image editor) looks after its own keys.
    if (!top?.el || e.defaultPrevented || e.isComposing || document.querySelector('dialog[open]')) return
    if (e.key === 'Tab') keepTabInside(e, top.el)
    else if (e.key === 'Escape') {
        e.preventDefault()
        // Holding the key down must not close the window behind as well.
        if (!e.repeat) top.onEscape?.()
    }
}

if (typeof document !== 'undefined') {
    document.addEventListener('pointerdown', (e) => { pressed = e.target.closest?.(FOCUSABLE) ?? null }, true)
    document.addEventListener('keydown', onKey)
}

// The control that opens the window, then everything around it, nearest first:
// if the control is gone later (a deleted row), focus lands as near as possible.
function wayBack() {
    const path = []
    for (let el = outside() ? pressed : document.activeElement; el && el !== document.body && el !== document.documentElement; el = el.parentElement) path.push(el)
    const main = document.querySelector('main')
    if (main && !path.includes(main)) path.push(main)
    return path
}

function take(el) {
    // A plain container needs a tabindex to be focused; it is lent only meanwhile.
    const borrowed = !el.matches(FOCUSABLE) && !el.hasAttribute('tabindex')
    if (borrowed) {
        el.setAttribute('tabindex', '-1')
        el.style.outline = 'none'
    }
    const give = () => {
        if (!borrowed) return
        el.removeAttribute('tabindex')
        el.style.outline = ''
    }
    el.focus({ preventScroll: true })
    if (document.activeElement !== el) { give(); return false }
    el.addEventListener('blur', give, { once: true })
    return true
}

let stopWatching = null
function goBack(path) {
    stopWatching?.()
    const under = topOf()?.el
    const el = path.find((node) => node.isConnected && (!under || under.contains(node)) && take(node))
    if (!el) { under?.focus({ preventScroll: true }); return }
    // The list often reloads just after the window closes and takes the control
    // with it. Until focus moves on, follow that to the nearest thing left.
    const observer = new MutationObserver(() => {
        if (el.isConnected) return
        stopWatching?.()
        if (outside()) goBack(path)
    })
    const timer = setTimeout(() => stopWatching?.(), 10000)
    stopWatching = () => {
        observer.disconnect()
        clearTimeout(timer)
        document.removeEventListener('focusin', stopWatching)
        stopWatching = null
    }
    observer.observe(document.body, { childList: true, subtree: true })
    document.addEventListener('focusin', stopWatching)
}

export function useDialogFocus(root, { active, onEscape, initial } = {}) {
    let entry = null

    function open() {
        if (entry) return
        entry = { el: null, path: wayBack(), onEscape }
        stack.push(entry)
    }
    function enter() {
        const el = root.value
        if (!entry || !el) return
        entry.el = el
        if (!el.hasAttribute('tabindex')) el.setAttribute('tabindex', '-1')
        el.style.outline = 'none'
        if (topOf() !== entry || el.contains(document.activeElement)) return
        initial?.()?.focus({ preventScroll: true })
        if (!el.contains(document.activeElement)) el.focus({ preventScroll: true })
    }
    function close() {
        if (!entry) return
        const { el, path } = entry
        const wasTop = topOf() === entry
        stack.splice(stack.indexOf(entry), 1)
        entry = null
        // A window opened from this one now goes back to where this one came from.
        for (const other of stack) if (el && other.path[0] && el.contains(other.path[0])) other.path = path
        if (wasTop && (outside() || el?.contains(document.activeElement))) goBack(path)
    }

    if (active) {
        watch(active, (on) => {
            if (!on) return close()
            open()
            nextTick(enter)
        }, { immediate: true })
    } else {
        // Before the content mounts, so a window inside this one lands above it.
        onBeforeMount(open)
        onMounted(enter)
    }
    onBeforeUnmount(close)

    return { isTop: () => Boolean(entry) && topOf() === entry }
}
