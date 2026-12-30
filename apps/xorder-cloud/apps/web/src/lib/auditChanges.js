// The "what changed" lines of an audit row. Most rows store {old, new}; the
// licence and purchasing services store {from, to}.
export function auditChangeLines(changes) {
    if (!changes || typeof changes !== 'object') return []
    return Object.entries(changes).map(([field, change]) => {
        const c = change ?? {}
        return `${field}: ${shown('from' in c ? c.from : c.old)} → ${shown('to' in c ? c.to : c.new)}`
    })
}

function shown(v) {
    if (v === null || v === undefined || v === '') return '—'
    if (Array.isArray(v)) {
        // A list of records (order lines) is counted, never printed as code.
        return v.some((x) => x !== null && typeof x === 'object') ? `(${v.length})` : v.join(', ') || '—'
    }
    return typeof v === 'object' ? '(…)' : String(v)
}
