import { describe, expect, it } from 'vitest'
import { durationMessage } from './duration.js'

describe('durationMessage (XORD-093)', () => {
    it('keeps minutes under an hour', () => {
        expect(durationMessage(0)).toEqual({ key: 'minutes', params: { n: 0 } })
        expect(durationMessage(59)).toEqual({ key: 'minutes', params: { n: 59 } })
    })

    it('reads hours and minutes under a day', () => {
        expect(durationMessage(60)).toEqual({ key: 'hours', params: { h: 1, m: 0 } })
        // 1173 min, seen in the audit as "1173 د"
        expect(durationMessage(1173)).toEqual({ key: 'hours', params: { h: 19, m: 33 } })
    })

    it('reads days and hours from a day up', () => {
        expect(durationMessage(1440)).toEqual({ key: 'days', params: { d: 1, h: 0 } })
        // 10560 min, seen in the audit as "10560 د": 7 days 8 hours
        expect(durationMessage(10560)).toEqual({ key: 'days', params: { d: 7, h: 8 } })
    })

    it('treats a negative or non-numeric value as zero minutes', () => {
        expect(durationMessage(-5)).toEqual({ key: 'minutes', params: { n: 0 } })
        expect(durationMessage('x')).toEqual({ key: 'minutes', params: { n: 0 } })
    })
})
