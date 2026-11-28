import { fileURLToPath, URL } from 'node:url'

import tailwindcss from '@tailwindcss/vite'
import vue from '@vitejs/plugin-vue'
import { defineConfig } from 'vite'
import vueDevTools from 'vite-plugin-vue-devtools'

// The panel and its API share one origin (ADR-0006). In development the Vite server
// proxies /admin-api to the backend, so cookies and CSRF behave as in production.
export default defineConfig({
  plugins: [vue(), tailwindcss(), vueDevTools()],
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  server: {
    proxy: {
      '/admin-api': {
        target: process.env.ADMIN_API_TARGET ?? 'http://localhost:8080',
        changeOrigin: false,
      },
    },
  },
})
