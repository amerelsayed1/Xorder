// The diner menu's scroll-spy: which category pill is highlighted while the
// diner scrolls.

// The last section whose top has passed the activation line (a little below
// the sticky toolbar), or the first section when none has. sections: [{ id, top }]
// in page order, top in viewport pixels.
export function pickActiveSection(sections, line) {
    if (!sections.length) return ''
    let current = sections[0].id
    for (const section of sections) {
        if (section.top > line) break
        current = section.id
    }
    return current
}

// The id to report, or null when there is nothing to change. It is compared
// with the pill actually highlighted (`current`), not with the spy's own last
// report: a tap sets the pill directly, so the spy's memory can be stale
// (XORD-051 / XORD-095). Quiet while a tap-jump animates (`locked`).
export function nextActiveSection({ sections, line, locked, current }) {
    if (locked) return null
    const id = pickActiveSection(sections, line)
    return id && id !== current ? id : null
}
