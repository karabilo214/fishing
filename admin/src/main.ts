import './style.css'

import { createPinia } from 'pinia'
import { createApp } from 'vue'

import App from './App.vue'
import { i18n } from './i18n'
import { initErrorReporting } from './observability'
import router from './router'

const app = createApp(App)
initErrorReporting(app, router)
app.use(createPinia()).use(i18n).use(router).mount('#app')
