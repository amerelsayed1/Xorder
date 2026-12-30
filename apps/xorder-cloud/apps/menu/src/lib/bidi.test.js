import { describe, expect, it } from 'vitest'
import { isolate, isolateLtr } from './bidi.js'

describe('isolate', () => {
    it('closes what it opens and leaves the text itself alone', () => {
        expect(isolate('T3')).toBe('\u2068T3\u2069')
        expect(isolate('$& (A) شرفة')).toBe('\u2068$& (A) شرفة\u2069')
    })

    it('adds nothing around nothing', () => {
        for (const empty of ['', null, undefined]) {
            expect(isolate(empty)).toBe('')
            expect(isolateLtr(empty)).toBe('')
        }
        expect(isolate(0)).toBe('\u20680\u2069')
    })
})

describe('isolateLtr', () => {
    it('fixes the direction to left to right', () => {
        expect(isolateLtr('30–45')).toBe('\u206630–45\u2069')
    })
})
