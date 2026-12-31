// tax-change-safety (BR-1, BR-2b): what a tax or fee change does, said before
// it is saved. Pure functions; the page turns them into words.
//
// The worked example mirrors the platform's PosPricingEngine for one dish
// with no discount: each charge on the price (half-up), each exclusive tax on
// the price plus the taxable charges, added; an inclusive tax is already in
// the price and adds nothing. Only rules that apply everywhere to a dine-in
// order count: a rule limited to some branches, categories or items does not
// apply to "a dish" in general, so the example leaves it out.

const halfUp = (minor, bp) => Math.floor((minor * bp + 5000) / 10000)

function appliesToAnyDineInDish(row) {
    const a = row.applies_to || {}
    const types = a.order_types || []
    return (types.length === 0 || types.includes('dine_in'))
        && !(a.branch_ids || []).length
        && !(a.category_ids || []).length
        && !(a.item_ids || []).length
}

/** What a dine-in dish priced `base` (minor units) costs with these rules. */
export function sampleTotal({ taxes = [], charges = [], base }) {
    let chargesMinor = 0
    let taxable = 0
    for (const c of charges.filter(appliesToAnyDineInDish)) {
        const amount = c.kind === 'percent' ? halfUp(base, Number(c.rate_bp) || 0) : Number(c.amount_minor) || 0
        chargesMinor += amount
        if (c.taxable) taxable += amount
    }
    let exclusive = 0
    for (const r of taxes.filter(appliesToAnyDineInDish)) {
        if (r.mode !== 'inclusive') exclusive += halfUp(base + taxable, Number(r.rate_bp) || 0)
    }
    return base + chargesMinor + exclusive
}

/**
 * The list after a save: `row` added (no id), replacing the row with its id,
 * or, with `remove`, the row with its id taken out.
 */
export function listAfter(list, row, { remove = false } = {}) {
    if (remove) return list.filter((x) => x.id !== row.id)
    if (row.id == null) return [...list, row]
    return list.map((x) => (x.id === row.id ? { ...x, ...row } : x))
}

/**
 * Tills grouped by what a change will do to them, from
 * GET dashboard/pos/money-status. Before a save: `open` keep the current
 * settings until their shift ends; `older` run a build from before this
 * feature and switch at their next sync. After: `behind` still sell with
 * earlier settings.
 */
export function tillGroups(tills = []) {
    return {
        open: tills.filter((x) => x.shift_open && x.reason !== 'not_reporting'),
        older: tills.filter((x) => x.reason === 'not_reporting'),
        behind: tills.filter((x) => x.reason === 'older_settings'),
    }
}
