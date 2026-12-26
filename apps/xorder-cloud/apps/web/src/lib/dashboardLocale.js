// XORD-023 (owner decision 2026-12-14): the dashboard's interface language is
// the person's own choice, independent of the restaurant's content languages.
// A single-language restaurant still gets one content field per form (see
// `menuLang.js`), but its staff may read the dashboard in either language.
//
// Returns the locale to seed for a restaurant, or null to leave the person's
// saved choice alone. Only a browser with no saved choice is seeded, with the
// restaurant's default language.
export function initialDashboardLocale(restaurant, savedLocale) {
    if (!restaurant) return null
    if (savedLocale === 'ar' || savedLocale === 'en') return null
    return restaurant.default_language === 'en' ? 'en' : 'ar'
}
