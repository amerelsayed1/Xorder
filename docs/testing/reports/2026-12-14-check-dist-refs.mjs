// Usage: node check-dist-refs.mjs <distDir>
// Lists every assets/*.js|*.css name referenced from index.html and every
// built JS chunk, and reports the ones that do not exist on disk.
import { readFileSync, readdirSync, existsSync } from 'node:fs'
import { join } from 'node:path'

const dist = process.argv[2]
const assets = join(dist, 'assets')
const sources = [join(dist, 'index.html'), ...readdirSync(assets).filter(f => f.endsWith('.js')).map(f => join(assets, f))]
const re = /[A-Za-z0-9_.-]+-[A-Za-z0-9_-]{8}\.(?:js|css)/g
const missing = new Set()
let refs = 0
for (const src of sources) {
    for (const name of readFileSync(src, 'utf8').match(re) ?? []) {
        refs++
        if (!existsSync(join(assets, name))) missing.add(`${name} (from ${src.replace(dist + '/', '')})`)
    }
}
console.log(`checked ${refs} references in ${sources.length} files`)
console.log(missing.size ? `MISSING:\n  ${[...missing].join('\n  ')}` : 'all referenced chunks exist')
process.exit(missing.size ? 1 : 0)
