// Test helper: a .vue page as a live component, children stubbed
// (vitest.config.js has no Vue plugin).
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import * as Vue from 'vue'
import { compileScript, parse } from 'vue/compiler-sfc'
import { vi } from 'vitest'

export const flush = async () => { for (let i = 0; i < 5; i++) await new Promise((r) => setTimeout(r, 0)) }
export const box = (name) => ({ render() { return Vue.h('div', { 'data-stub': name }, this.$slots.default?.()) } })
const ErrorState = {
    emits: ['retry'],
    render() { return Vue.h('button', { type: 'button', 'data-stub': 'ErrorState', onClick: () => this.$emit('retry') }) },
}

// One .vue file as a live component; `extra` replaces or adds imports.
export async function component(file, { get, put = vi.fn(async () => ({ data: {} })), readOnly = false, extra = {} }) {
    const path = resolve(import.meta.dirname, file)
    const { descriptor } = parse(readFileSync(path, 'utf8'), { filename: path })
    const { content } = compileScript(descriptor, { id: 'test', inlineTemplate: true })
    const auth = Vue.reactive({ isReadOnly: readOnly, can: () => true, hasFeature: () => true, restaurant: {}, user: {}, homeRoute: () => '/admin' })
    const writable = Vue.computed(() => !auth.isReadOnly)
    const fakes = {
        vue: Vue,
        'vue-i18n': { useI18n: () => ({ t: (k) => k, te: () => true, locale: Vue.ref('en') }) },
        '@xorder/api-client/api.js': { default: { get, put, post: put, patch: put }, ensureCsrf: async () => {} },
        '@xorder/api-client/auth.js': { useAuth: () => auth },
        '@xorder/ui/ErrorState.vue': { default: ErrorState },
        '../../lib/useCaps.js': { useCaps: () => ({ canCreate: writable, canUpdate: writable }) },
        '../../lib/menuLang.js': { useMenuLang: () => ({ langs: Vue.ref(['en', 'ar']), bilingual: Vue.ref(true) }) },
        ...extra,
    }
    const mods = {}
    for (const [, from] of content.matchAll(/from\s+['"]([^'"]+)['"]/g)) {
        if (fakes[from]) mods[from] = fakes[from]
        else if (from.endsWith('.vue')) mods[from] = { default: box(from) }
        else mods[from] = await import(/* @vite-ignore */ from.startsWith('.') ? resolve(path, '..', from) : resolve(import.meta.dirname, '../../../../packages/ui/src', from.replace('@xorder/ui/', '')))
    }
    const code = content
        .replace(/import\s+['"][^'"]+['"];?/g, '')
        .replace(/import\s+([\s\S]*?)\s+from\s+['"]([^'"]+)['"];?/g, (_, names, from) => {
            const parts = names.match(/^(\w+)?\s*,?\s*(\{[\s\S]*\})?$/)
            const m = `mods[${JSON.stringify(from)}]`
            return (parts[1] ? `const ${parts[1]} = ${m}.default;` : '') + (parts[2] ? `const ${parts[2].replace(/ as /g, ': ')} = ${m};` : '')
        })
        .replace('export default', 'return')
    return new Function('mods', code)(mods)
}

export function start(root, ...plugins) {
    const el = document.body.appendChild(document.createElement('div'))
    const app = Vue.createApp(root)
    app.config.errorHandler = () => {} // the old pages let the refusal escape
    app.config.warnHandler = () => {}
    plugins.forEach((p) => app.use(p))
    app.mount(el)
    return el
}
