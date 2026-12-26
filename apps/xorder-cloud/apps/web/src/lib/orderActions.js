// What the Orders page may do to an order, and what it says when it may not.

// A new order can be completed or cancelled from the list.
const NEXT_ACTIONS = { NEW: ['COMPLETED', 'CANCELLED'] }

// The dine-in bill is owned by the table visit, so its rows carry no advance
// buttons here: the server refuses them while the visit is open
// (close_table_visit_instead) and the visit is closed when the till settles
// or voids the table's check (PosTableCheckService).
export function advanceActions(order) {
    return order.table_visit_id ? [] : (NEXT_ACTIONS[order.status] || [])
}

// XORD-049: a running table order would have had buttons if it were a counter
// order; say where it is finished instead of showing nothing.
export function completedAtTable(order) {
    return !!order.table_visit_id && (NEXT_ACTIONS[order.status] || []).length > 0
}
