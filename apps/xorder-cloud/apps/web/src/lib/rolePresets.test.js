import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { i18n } from '@xorder/ui/i18n/index.js'
import { ROLE_PRESETS, availablePresets, matchesPreset, presetCapabilities, presetName } from './rolePresets.js'

// The server's enum is the source of truth; read it so the presets cannot drift.
const php = readFileSync(resolve(process.cwd(), 'apps/api/app/Enums/TenantCapability.php'), 'utf8')
const values = [...php.matchAll(/^\s*case \w+ = '([^']+)';/gm)].map((m) => m[1]).filter((v) => v !== 'live.view')

const implied = (v) => {
    if (v.endsWith('.view') || v === 'pos.operate') return null
    if (v.startsWith('pos.')) return 'pos.operate'
    if (v === 'finance.accounts') return 'settings.view'
    const view = `${v.split('.')[0]}.view`
    return values.includes(view) ? view : null
}
const catalogue = values.map((value) => ({ value, implies: implied(value) }))
const preset = (key) => ROLE_PRESETS.find((p) => p.key === key)
const keys = (can) => availablePresets(catalogue, can).map((p) => p.key)

describe('quick role presets', () => {
    it('reads the server enum', () => expect(values).toContain('pos.operate'))

    it('offers the six approved roles to an owner', () => {
        expect(keys(() => true)).toEqual(['manager', 'supervisor', 'cashier', 'waiter', 'inventory', 'accountant'])
    })

    for (const p of ROLE_PRESETS) {
        it(`${p.key} uses only live server permissions and lists its own views`, () => {
            expect(p.capabilities.filter((v) => !values.includes(v))).toEqual([])
            expect(presetCapabilities(p, catalogue).sort()).toEqual([...p.capabilities].sort())
        })
        it(`${p.key} grants no staff, finance or device set-up permission`, () => {
            expect(p.capabilities.filter((v) => v.startsWith('staff.')
                || ['finance.accounts', 'pos.provision', 'pos.settings.order_types.manage'].includes(v))).toEqual([])
        })
        it(`${p.key} is described in both languages`, () => {
            for (const locale of ['en', 'ar']) {
                expect(i18n.global.getLocaleMessage(locale).team.quick_desc[p.key]).toBeTruthy()
            }
        })
    }

    // Owner-approved 2026-12-28 (tenant-roles TECHNICAL.md). Written out in full
    // so that widening a preset has to be done here too.
    const APPROVED = {
        manager: `orders.view orders.update bills.view bills.update menu.view menu.create menu.update menu.delete
            tables.view tables.create tables.update tables.delete branches.view customers.view customers.create
            reviews.view reviews.update analytics.view reports.view settings.view settings.update
            pos.operate pos.discount pos.price_override pos.void pos.refund pos.shift_open pos.shift_close
            pos.cash_movement pos.reprint`,
        supervisor: `orders.view orders.update bills.view bills.update menu.view tables.view customers.view
            customers.create reports.view pos.operate pos.discount pos.price_override pos.void pos.refund
            pos.shift_open pos.shift_close pos.cash_movement pos.reprint`,
        cashier: 'menu.view customers.view customers.create pos.operate pos.shift_open pos.shift_close pos.reprint',
        waiter: 'pos.operate',
        inventory: 'menu.view menu.create menu.update menu.delete purchase.manage reports.view',
        accountant: 'menu.view orders.view reports.view',
    }
    for (const [key, list] of Object.entries(APPROVED)) {
        it(`${key} is exactly the approved set`, () => {
            expect([...preset(key).capabilities].sort()).toEqual(list.split(/\s+/).sort())
        })
    }

    it('hides a preset the user could only grant in part', () => {
        expect(keys((v) => v !== 'pos.refund')).toEqual(['cashier', 'waiter', 'inventory', 'accountant'])
        expect(keys(() => false)).toEqual([])
    })

    it('hides a preset whose permission the server does not list', () => {
        const older = catalogue.filter((c) => c.value !== 'purchase.manage')
        expect(availablePresets(older, () => true).map((p) => p.key)).not.toContain('inventory')
    })

    it('adds implied views', () => {
        expect(presetCapabilities({ capabilities: ['menu.update'] }, catalogue)).toEqual(['menu.update', 'menu.view'])
    })

    it('fills a blank or preset name and keeps a typed one', () => {
        expect(presetName('', preset('cashier'), 'name')).toBe('Cashier')
        expect(presetName('Waiter', preset('cashier'), 'name')).toBe('Cashier')
        expect(presetName('نادل', preset('cashier'), 'name_ar')).toBe('كاشير')
        expect(presetName('Night cashier', preset('cashier'), 'name')).toBe('Night cashier')
    })

    it('marks a preset chosen only while the ticks still match it', () => {
        const caps = presetCapabilities(preset('cashier'), catalogue)
        expect(matchesPreset([...caps].reverse(), preset('cashier'), catalogue)).toBe(true)
        expect(matchesPreset([...caps, 'pos.refund'], preset('cashier'), catalogue)).toBe(false)
        expect(matchesPreset([], preset('waiter'), catalogue)).toBe(false)
    })
})
