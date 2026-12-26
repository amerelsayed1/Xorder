// XORD-093: a duration in whole minutes, said the way staff read it —
// "45 min", "19 h 33 min", "7 d 8 h" — instead of "10560 min".
// Returns the i18n key (under the caller's namespace) and its parameters.
export function durationMessage(minutes) {
    const total = Math.max(0, Math.floor(Number(minutes) || 0))
    if (total < 60) return { key: 'minutes', params: { n: total } }
    if (total < 1440) return { key: 'hours', params: { h: Math.floor(total / 60), m: total % 60 } }
    return { key: 'days', params: { d: Math.floor(total / 1440), h: Math.floor((total % 1440) / 60) } }
}
