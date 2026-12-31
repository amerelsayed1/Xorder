/**
 * Key for a layout's <RouterView>: the ids in the address of the page it shows.
 *
 * Vue Router keeps a page mounted when only its id changes (item 1 to item 2,
 * or "create" to "edit" with one form for both), and our pages load their
 * record once, when they open. With this key another record is another page.
 *
 * Only the page's own path counts: a query (filters, tab, page number) never
 * remounts, and a shell with pages inside it stays when a page inside changes.
 * `depth` is the page's place in route.matched: 1 under a layout, 2 in a shell.
 */
export function recordKey(route, depth) {
    const names = [...(route.matched[depth]?.path || '').matchAll(/:(\w+)/g)].map((m) => m[1])
    return names.map((name) => route.params[name] ?? '').join('/')
}
