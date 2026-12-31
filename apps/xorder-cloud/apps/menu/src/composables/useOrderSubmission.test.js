import { beforeEach, describe, expect, it, vi } from 'vitest'
import { useOrderSubmission } from './useOrderSubmission.js'

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
const answer = { data: { id: 27, code: 'ORD-27' } }
const refusal = (status, data = {}) => Object.assign(new Error('http'), { response: { status, data } })
const lost = () => new Error('timeout of 20000ms exceeded')
const keys = (post) => post.mock.calls.map(([, body]) => body.client_key)

beforeEach(() => { localStorage.clear(); vi.useRealTimers() })

describe('sending an order', () => {
    it('says nothing but "sending" until the server answers', async () => {
        let land
        const o = useOrderSubmission('demo', () => new Promise((ok) => { land = ok }))
        const sent = o.send({ items: [] })
        expect(o.state.value).toBe('sending')
        land(answer)
        expect(await sent).toEqual(answer.data)
        expect(o.state.value).toBe('placed')
    })

    it('a second tap while sending sends nothing', async () => {
        const post = vi.fn(() => new Promise(() => {}))
        const o = useOrderSubmission('demo', post)
        o.send({})
        expect(await o.send({})).toBe(null)
        expect(post).toHaveBeenCalledOnce()
    })

    it.each([['no answer', lost()], ['a server fault', refusal(503)]])('%s is unknown, and the next try carries the same key', async (_n, err) => {
        const post = vi.fn().mockRejectedValueOnce(err).mockResolvedValueOnce(answer)
        const o = useOrderSubmission('demo', post)
        expect(await o.send({ total: 5 })).toBe(null)
        expect(o.state.value).toBe('unknown')
        await o.send({ total: 5 })
        expect(o.state.value).toBe('placed')
        const [a, b] = keys(post)
        expect(a).toMatch(UUID)
        expect(b).toBe(a)
    })

    it('keeps the key over a page reload, per restaurant', async () => {
        const post = vi.fn().mockRejectedValue(lost())
        await useOrderSubmission('demo', post).send({})
        await useOrderSubmission('demo', post).send({})
        await useOrderSubmission('other', post).send({})
        const [a, b, c] = keys(post)
        expect(b).toBe(a)
        expect(c).not.toBe(a)
    })

    it('a confirmed order ends its key, so the same dishes again are a new order', async () => {
        const post = vi.fn().mockResolvedValue(answer)
        const o = useOrderSubmission('demo', post)
        await o.send({})
        await o.send({})
        expect(new Set(keys(post)).size).toBe(2)
    })

    it('an unanswered key is not used for an order half an hour later', async () => {
        vi.useFakeTimers()
        const post = vi.fn().mockRejectedValue(lost())
        const o = useOrderSubmission('demo', post)
        await o.send({})
        vi.advanceTimersByTime(31 * 60 * 1000)
        await o.send({})
        expect(new Set(keys(post)).size).toBe(2)
    })

    it('a refusal shows the reason the server gave', async () => {
        const o = useOrderSubmission('demo', () => Promise.reject(refusal(422, { message: 'Latte is sold out' })))
        expect(await o.send({})).toBe(null)
        expect([o.state.value, o.message.value]).toEqual(['refused', 'Latte is sold out'])
    })

    it('a changed basket learns that the first order arrived, and starts a new key', async () => {
        const post = vi.fn().mockRejectedValueOnce(lost())
            .mockRejectedValueOnce(refusal(409, { message: 'ORD-27 arrived', data: answer.data }))
            .mockResolvedValueOnce(answer)
        const o = useOrderSubmission('demo', post)
        await o.send({})
        expect(await o.send({ more: 1 })).toEqual(answer.data)
        expect([o.state.value, o.message.value]).toEqual(['already', 'ORD-27 arrived'])
        await o.send({})
        const [a, b, c] = keys(post)
        expect(b).toBe(a)
        expect(c).not.toBe(a)
    })

    it('works without storage and without randomUUID', async () => {
        const set = vi.spyOn(Storage.prototype, 'setItem').mockImplementation(() => { throw new Error('full') })
        const real = globalThis.crypto
        vi.stubGlobal('crypto', { getRandomValues: (b) => real.getRandomValues(b) })
        const post = vi.fn().mockRejectedValue(lost())
        const o = useOrderSubmission('demo', post)
        await o.send({})
        await o.send({})
        set.mockRestore(); vi.unstubAllGlobals()
        const [a, b] = keys(post)
        expect(a).toMatch(UUID)
        expect(b).toBe(a)
    })
})
