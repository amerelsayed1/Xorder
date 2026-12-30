import { describe, expect, it } from 'vitest'
import { auditChangeLines } from './auditChanges.js'

describe('auditChangeLines', () => {
    it('reads old/new and from/to', () => {
        expect(auditChangeLines({ status: { old: 'ACTIVE', new: 'SUSPENDED' } })).toEqual(['status: ACTIVE → SUSPENDED'])
        expect(auditChangeLines({ expires_at: { from: '2027-01-01', to: null } })).toEqual(['expires_at: 2027-01-01 → —'])
    })

    it('counts order lines and lists plain values', () => {
        expect(auditChangeLines({ items: { old: [], new: [{ kind: 'item' }, { kind: 'item' }] } })).toEqual(['items: — → (2)'])
        expect(auditChangeLines({ modes: { from: ['cloud'], to: ['cloud', 'offline'] } })).toEqual(['modes: cloud → cloud, offline'])
    })

    it('keeps 0 and false, and survives nothing', () => {
        expect(auditChangeLines({ is_active: { old: true, new: false }, max: { from: 0, to: 6 } })).toEqual(['is_active: true → false', 'max: 0 → 6'])
        expect(auditChangeLines(undefined)).toEqual([])
    })
})
