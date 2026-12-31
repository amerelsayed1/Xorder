/** Egypt: EGP in English, ج.م in Arabic; other currencies keep the API symbol. */
export function currencySymbol(restaurant, isAr) {
    if (restaurant?.currency === 'EGP') return isAr ? 'ج.م' : 'EGP'
    return restaurant?.currency_symbol || restaurant?.currency || ''
}
