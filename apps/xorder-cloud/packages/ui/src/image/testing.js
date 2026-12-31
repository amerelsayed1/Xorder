// Test helper only. The shared vitest config has no Vue plugin and we add no
// packages, so a component is compiled here with the compiler Vue ships.
import * as Vue from 'vue'
import { compileScript, parse } from 'vue/compiler-sfc'

/**
 * @param {string} code the .vue file
 * @param {Record<string, any>} modules what its imports resolve to, by path as
 *   written; give a module's exports, or `{ default }` for a component
 */
export function component(code, modules) {
    const { descriptor } = parse(code)
    const script = compileScript(descriptor, { id: 'test', inlineTemplate: true, genDefaultAs: '__component' })
    const all = { vue: Vue, ...modules }
    const body = script.content.replace(/^import\s+(.+?)\s+from\s+['"](.+?)['"];?$/gm, (_, what, from) => {
        if (!(from in all)) throw new Error(`testing.js: no module given for ${from}`)
        const source = `__modules[${JSON.stringify(from)}]`
        return what.startsWith('{')
            ? `const ${what.replace(/\s+as\s+/g, ': ')} = ${source}`
            : `const ${what} = ${source}.default`
    })
    return new Function('__modules', `${body}\nreturn __component`)(all)
}
