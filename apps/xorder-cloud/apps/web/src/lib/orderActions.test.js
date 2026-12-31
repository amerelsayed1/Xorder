import { describe, expect, it } from 'vitest'
import { advanceActions, completedAtTable } from './orderActions.js'

describe('advanceActions', () => {
    it('offers complete and cancel on a new counter order', () => {
        expect(advanceActions({ status: 'NEW', table_visit_id: null })).toEqual(['COMPLETED', 'CANCELLED'])
    })
    it('offers nothing on a table order, whose visit owns it', () => {
        expect(advanceActions({ status: 'NEW', table_visit_id: 7 })).toEqual([])
    })
    it('offers nothing once an order is finished', () => {
        expect(advanceActions({ status: 'COMPLETED', table_visit_id: null })).toEqual([])
    })
})

describe('completedAtTable (XORD-049)', () => {
    it('explains a running table order, which has no buttons here', () => {
        expect(completedAtTable({ status: 'NEW', table_visit_id: 7 })).toBe(true)
    })
    it('says nothing on a counter order or a finished table order', () => {
        expect(completedAtTable({ status: 'NEW', table_visit_id: null })).toBe(false)
        expect(completedAtTable({ status: 'COMPLETED', table_visit_id: 7 })).toBe(false)
        expect(completedAtTable({ status: 'CANCELLED', table_visit_id: 7 })).toBe(false)
        expect(completedAtTable({ status: 'PENDING', table_visit_id: 7 })).toBe(false)
    })
})
