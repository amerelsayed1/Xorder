// Quick roles: starting points for the Add role page. Choosing one only fills
// the form; what gets saved is an ordinary custom role, and the server still
// decides what may be granted (TenantRoleService::grantable).
//
// Names follow the till's own SystemRoles (xorder-pos permissions.dart). Keep
// them narrow: a missing permission is added knowingly, an extra one is not
// noticed. None of them grants staff.*, finance.accounts, pos.provision or
// pos.settings.order_types.manage.
const MENU_ALL = ['menu.view', 'menu.create', 'menu.update', 'menu.delete']

const SUPERVISOR = [
    'orders.view', 'orders.update', 'bills.view', 'bills.update',
    'menu.view', 'tables.view', 'customers.view', 'customers.create', 'reports.view',
    'pos.operate', 'pos.discount', 'pos.price_override', 'pos.void', 'pos.refund',
    'pos.shift_open', 'pos.shift_close', 'pos.cash_movement', 'pos.reprint',
]

export const ROLE_PRESETS = [
    {
        key: 'manager', name: 'Manager', name_ar: 'مدير',
        capabilities: [
            ...new Set([
                ...SUPERVISOR, ...MENU_ALL,
                'tables.create', 'tables.update', 'tables.delete', 'branches.view',
                'reviews.view', 'reviews.update', 'analytics.view',
                'settings.view', 'settings.update',
            ]),
        ],
    },
    { key: 'supervisor', name: 'Supervisor', name_ar: 'مشرف', capabilities: SUPERVISOR },
    {
        key: 'cashier', name: 'Cashier', name_ar: 'كاشير',
        capabilities: [
            'menu.view', 'customers.view', 'customers.create',
            'pos.operate', 'pos.shift_open', 'pos.shift_close', 'pos.reprint',
        ],
    },
    { key: 'waiter', name: 'Waiter', name_ar: 'نادل', capabilities: ['pos.operate'] },
    {
        key: 'inventory', name: 'Inventory manager', name_ar: 'مسؤول المخزون',
        capabilities: [...MENU_ALL, 'purchase.manage', 'reports.view'],
    },
    {
        key: 'accountant', name: 'Accountant', name_ar: 'محاسب',
        capabilities: ['menu.view', 'orders.view', 'reports.view'],
    },
]

// The preset's permissions plus every view they imply, as the server would
// expand them on save.
export function presetCapabilities(preset, catalogue) {
    const implies = new Map(catalogue.map((c) => [c.value, c.implies]))
    const out = new Set()
    for (const value of preset.capabilities) {
        out.add(value)
        if (implies.get(value)) out.add(implies.get(value))
    }
    return [...out]
}

// Only presets the signed-in user can grant in full: a partly granted "Cashier"
// would be a different role under the same name.
export function availablePresets(catalogue, can) {
    const known = new Set(catalogue.map((c) => c.value))
    return ROLE_PRESETS.filter((p) => presetCapabilities(p, catalogue).every((v) => known.has(v) && can(v)))
}

// A name the user typed is theirs; a blank one, or one left by another preset,
// is replaced.
export function presetName(current, preset, field) {
    const value = (current || '').trim()
    return value === '' || ROLE_PRESETS.some((p) => p[field] === value) ? preset[field] : current
}

export function matchesPreset(selected, preset, catalogue) {
    const wanted = presetCapabilities(preset, catalogue)
    return selected.length === wanted.length && wanted.every((v) => selected.includes(v))
}
