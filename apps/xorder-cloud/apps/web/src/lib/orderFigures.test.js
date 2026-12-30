import { describe, expect, it } from 'vitest'
import { isWhatsappOnly, orderArrivals, waitingOrders } from './orderFigures.js'

describe('isWhatsappOnly', () => {
    it('is true for a WhatsApp plan without a till or system ordering', () => {
        expect(isWhatsappOnly(['qr_menu', 'whatsapp_ordering', 'delivery'])).toBe(true)
    })

    it('is false once the platform can see completed or paid orders', () => {
        expect(isWhatsappOnly(['whatsapp_ordering', 'pos'])).toBe(false)
        expect(isWhatsappOnly(['whatsapp_ordering', 'system_ordering'])).toBe(false)
    })

    it('is false without WhatsApp ordering', () => {
        expect(isWhatsappOnly(['qr_menu'])).toBe(false)
        expect(isWhatsappOnly()).toBe(false)
    })
})

describe('waitingOrders', () => {
    it('adds orders awaiting acceptance to the new ones', () => {
        expect(waitingOrders({ new_orders: 2, pending_orders: 3 })).toBe(5)
    })

    it('copes with an API that does not send pending_orders yet', () => {
        expect(waitingOrders({ new_orders: 2 })).toBe(2)
        expect(waitingOrders(null)).toBe(0)
    })
})

describe('orderArrivals', () => {
    const at = (new_orders, pending_orders) => ({ new_orders, pending_orders })

    it('counts a new order and a new WhatsApp order', () => {
        expect(orderArrivals(at(1, 0), at(2, 0))).toBe(1)
        expect(orderArrivals(at(1, 0), at(1, 2))).toBe(2)
        expect(orderArrivals(at(1, 0), at(2, 1))).toBe(2)
    })

    it('stays silent when a WhatsApp order is accepted, rejected or completed', () => {
        expect(orderArrivals(at(1, 2), at(2, 1))).toBe(0)
        expect(orderArrivals(at(1, 2), at(1, 1))).toBe(0)
        expect(orderArrivals(at(2, 0), at(1, 0))).toBe(0)
    })

    it('still counts an order that arrives while another is completed', () => {
        expect(orderArrivals(at(2, 0), at(1, 1))).toBe(1)
    })

    it('is silent on the first pulse and for counts the plan does not have', () => {
        expect(orderArrivals(null, at(3, 2))).toBe(0)
        expect(orderArrivals(at(null, 1), at(null, 2))).toBe(1)
        expect(orderArrivals(at(null, null), at(4, null))).toBe(0)
    })
})
