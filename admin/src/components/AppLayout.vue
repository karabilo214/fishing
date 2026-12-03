<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'

import type { AdminPermission } from '@/api/types'
import { setLocale } from '@/i18n'
import { useAuthStore } from '@/stores/auth'

const auth = useAuthStore()
const router = useRouter()
const { t, locale } = useI18n()

const items = computed(() =>
  (
    [
      { to: '/', label: t('nav.dashboard') },
      { to: '/users', label: t('nav.users'), permission: 'users.view' },
      { to: '/admins', label: t('nav.admins'), permission: 'admins.manage' },
      { to: '/providers', label: t('nav.providers'), permission: 'data.view' },
      { to: '/data', label: t('nav.data'), permission: 'data.view' },
      ...(auth.can('catalogues.view') &&
      auth.admin?.roles.some((r) => r === 'super_admin' || r === 'data_manager')
        ? [{ to: '/catalogues', label: t('catalogues.title') }]
        : []),
      ...(auth.admin?.roles.includes('super_admin') ? [{ to: '/ai', label: t('ai.title') }] : []),
      { to: '/audit', label: t('nav.audit'), permission: 'audit.view' },
      { to: '/account', label: t('nav.account') },
    ] as { to: string; label: string; permission?: AdminPermission }[]
  ).filter((item) => !item.permission || auth.can(item.permission)),
)

async function signOut(): Promise<void> {
  await auth.logout()
  await router.push('/login')
}
</script>

<template>
  <div class="flex min-h-screen">
    <aside class="flex w-60 shrink-0 flex-col bg-night p-4 text-slate-200">
      <div class="mb-6 text-lg font-bold text-white">{{ t('app.title') }}</div>
      <nav class="flex flex-1 flex-col gap-1">
        <RouterLink
          v-for="item in items"
          :key="item.to"
          :to="item.to"
          class="rounded-lg px-3 py-2 hover:bg-night-surface"
          exact-active-class="bg-night-surface text-brand"
        >
          {{ item.label }}
        </RouterLink>
      </nav>
      <div class="mt-4 border-t border-white/10 pt-4 text-sm">
        <div class="mb-2 truncate">{{ auth.admin?.name }}</div>
        <div class="mb-3 flex gap-2" :aria-label="t('app.language')">
          <button
            v-for="code in ['ru', 'en'] as const"
            :key="code"
            class="rounded px-2 py-1 uppercase"
            :class="locale === code ? 'bg-brand text-ink' : 'bg-night-surface'"
            @click="setLocale(code)"
          >
            {{ code }}
          </button>
        </div>
        <button class="text-brand hover:underline" @click="signOut">{{ t('app.signOut') }}</button>
      </div>
    </aside>
    <main class="min-w-0 flex-1 p-8">
      <RouterView />
    </main>
  </div>
</template>
