// Text that mixes Arabic with Latin letters, numbers and signs. Plain strings
// only (invisible Unicode marks), for text that is built in script; in a
// template use <bdi>. Never v-html: these are names the restaurant typed.

const wrap = (open, text) => (text === null || text === undefined || text === '' ? '' : `${open}${text}\u2069`)

/** A name or label that keeps its own direction and does not disturb the text around it. */
export const isolate = (text) => wrap('\u2068', text)

/** Always read left to right: a range such as 30–45, a code, a phone number. */
export const isolateLtr = (text) => wrap('\u2066', text)
