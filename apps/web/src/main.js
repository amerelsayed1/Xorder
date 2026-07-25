import { createApp } from 'vue'
import { createPinia } from 'pinia'
import PrimeVue from 'primevue/config'
import { definePreset } from '@primeuix/themes'
import Aura from '@primeuix/themes/aura'
import 'primeicons/primeicons.css'
import './app.css'
import router from './router'
import { useAuth } from '@xorder/api-client/auth.js'
import { i18n, setLocale } from '@xorder/ui/i18n'
import App from './App.vue'

// Xorder-branded Aura preset: primary = brand orange (#f89a06).
const XorderAura = definePreset(Aura, {
    semantic: {
        primary: {
            50: '#fff8ec',
            100: '#feecc8',
            200: '#fdd88a',
            300: '#fbc44d',
            400: '#faab1f',
            500: '#f89a06',
            600: '#d9850a',
            700: '#b46a08',
            800: '#8f540f',
            900: '#764511',
            950: '#442304',
        },
    },
})

setLocale(localStorage.getItem('locale') || 'ar')

const app = createApp(App)
app.use(createPinia())
app.use(router)

// A 401 anywhere (expired/revoked token) bounces to login. Clearing the
// in-memory user keeps the guest guard from redirecting straight back, and the
// redirect query lets login return the user to where they were. Skip when
// already on the login page so a failed sign-in keeps its inline error.
window.addEventListener('xorder:unauthorized', () => {
    const auth = useAuth()
    auth.user = null
    const current = router.currentRoute.value
    if (current.name !== 'login') {
        router.replace({ name: 'login', query: { redirect: current.fullPath } })
    }
})

app
    .use(i18n)
    .use(PrimeVue, {
        theme: {
            preset: XorderAura,
            options: {
                darkModeSelector: '.app-dark',
                cssLayer: { name: 'primevue', order: 'theme, base, primevue' },
            },
        },
    })
    .mount('#app')
