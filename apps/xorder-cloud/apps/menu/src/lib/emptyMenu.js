/**
 * What to say when no item shows. Only a guest who typed something can be told
 * to try another word; otherwise the restaurant has nothing to show yet.
 */
export function emptyMenuState(search) {
    return (search || '').trim()
        ? { icon: 'search', title: 'no_results_title', hint: 'no_results_hint' }
        : { icon: 'utensils', title: 'menu_empty_title', hint: 'menu_empty_hint' }
}
