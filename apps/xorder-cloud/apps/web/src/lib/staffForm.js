// The Add user form's starting values and how a refused save is shown.

// role_id starts empty on purpose: the first role in the list is the built-in
// Admin, so a preselected one would hand full access to whoever is added in a
// hurry. The server requires a role.
export const newStaffForm = () => ({ name: '', username: '', email: '', role_id: '', status: 'ACTIVE', password: '' })

const SHOWN_FIELDS = ['name', 'username', 'email', 'role_id', 'password']

// What to show after a failed save: messages under their fields, and one
// message for the form when no field explains it (the plan's staff limit, a
// refused permission, no connection).
export function saveFailure(err, { roleId, t }) {
    const { status, data } = err?.response ?? {}
    const errors = { ...(data?.errors ?? {}) }
    // The server words this one after its column ("role id").
    if (errors.role_id && !roleId) errors.role_id = [t('team.select_role')]

    if (SHOWN_FIELDS.some((field) => errors[field])) return { errors, message: '' }

    // A 5xx message is written for developers, not for the owner.
    const explained = status >= 400 && status < 500 && data?.message
    return { errors, message: explained || t('team.action_failed') }
}
