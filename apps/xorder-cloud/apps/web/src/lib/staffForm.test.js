import { describe, expect, it } from 'vitest'
import { newStaffForm, saveFailure } from './staffForm.js'

const t = (key) => key
const refused = (status, data) => ({ response: { status, data } })

describe('newStaffForm', () => {
    it('starts with no role, so nobody gets Admin by default', () => {
        expect(newStaffForm().role_id).toBe('')
    })
})

describe('saveFailure', () => {
    it('shows the plan limit message, which belongs to no field', () => {
        const message = 'Your plan allows up to 3 staff accounts. Upgrade to add more.'
        expect(saveFailure(refused(422, { message }), { roleId: 2, t })).toEqual({ errors: {}, message })
    })

    it('leaves field errors to their fields', () => {
        const errors = { username: ['Taken.'] }
        expect(saveFailure(refused(422, { message: 'Taken.', errors }), { roleId: 2, t })).toEqual({ errors, message: '' })
    })

    it('asks for a role in plain words when none was chosen', () => {
        const errors = { role_id: ['The role id field is required.'] }
        const out = saveFailure(refused(422, { errors }), { roleId: '', t })
        expect(out).toEqual({ errors: { role_id: ['team.select_role'] }, message: '' })
    })

    it('keeps the server reason when the chosen role is refused', () => {
        const errors = { role_id: ['You cannot grant this role.'] }
        expect(saveFailure(refused(422, { errors }), { roleId: 2, t }).errors).toEqual(errors)
    })

    it('shows the message when the error is on a field the form does not show', () => {
        const out = saveFailure(refused(422, { message: 'Bad status.', errors: { status: ['Bad status.'] } }), { roleId: 2, t })
        expect(out.message).toBe('Bad status.')
    })

    it('never stays silent: server faults and lost connections get a general message', () => {
        expect(saveFailure(refused(500, { message: 'SQLSTATE[42]' }), { roleId: 2, t }).message).toBe('team.action_failed')
        expect(saveFailure(new Error('Network Error'), { roleId: 2, t }).message).toBe('team.action_failed')
    })
})
