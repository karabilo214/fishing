<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import type { DataProvider } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'

const { t, te } = useI18n()
const auth = useAuthStore()
const errorMessage = useErrorMessage()

const providers = ref<DataProvider[]>([])
const busy = ref(false)
const error = ref<string | null>(null)
const canManage = computed(() => auth.can('providers.manage'))

/** Providers grouped by kind, in the registry's priority order. */
const groups = computed(() => {
  const byKind = new Map<string, DataProvider[]>()
  for (const p of providers.value) {
    byKind.set(p.kind, [...(byKind.get(p.kind) ?? []), p])
  }
  return [...byKind.entries()]
})

function kindLabel(kind: string): string {
  return te(`providers.kinds.${kind}`) ? t(`providers.kinds.${kind}`) : kind
}

function coverage(p: DataProvider): string {
  return p.coverage
    .map((c) => c.country_code ?? (c.regional ? t('providers.region') : t('providers.world')))
    .join(', ')
}

async function load(): Promise<void> {
  busy.value = true
  error.value = null
  try {
    providers.value = await adminApi.providers()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

async function toggle(p: DataProvider): Promise<void> {
  const reason = window.prompt(t('providers.reasonPrompt'))
  if (!reason || reason.trim().length < 3) {
    return
  }
  error.value = null
  try {
    const updated = await adminApi.setProviderEnabled(p.id, !p.enabled, reason.trim())
    providers.value = providers.value.map((x) => (x.id === updated.id ? updated : x))
  } catch (e) {
    error.value = errorMessage(e)
  }
}

onMounted(load)
</script>

<template>
  <h1 class="mb-2 text-2xl font-bold">{{ t('nav.providers') }}</h1>
  <p class="mb-4 text-sm">{{ t('providers.hint') }}</p>
  <ErrorBanner :message="error" class="mb-4" />
  <section v-for="[kind, list] in groups" :key="kind" class="mb-6">
    <h2 class="mb-2 text-lg font-semibold">{{ kindLabel(kind) }}</h2>
    <table class="w-full rounded-xl bg-white text-left text-sm shadow">
      <thead class="bg-surface">
        <tr>
          <th class="p-3">{{ t('providers.name') }}</th>
          <th class="p-3">{{ t('providers.licence') }}</th>
          <th class="p-3">{{ t('providers.coverage') }}</th>
          <th class="p-3">{{ t('providers.use') }}</th>
          <th class="p-3">{{ t('providers.state') }}</th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="p in list" :key="p.id" class="border-t border-line align-top">
          <td class="p-3">
            <div class="font-medium">{{ p.name }}</div>
            <code class="text-xs">{{ p.id }}</code>
          </td>
          <td class="p-3">
            <div>{{ p.licence }} · {{ t(`providers.cost.${p.cost_model}`) }}</div>
            <div :class="p.commercial_use ? '' : 'text-danger'" class="text-xs">
              {{ p.commercial_use ? t('providers.commercial') : t('providers.noCommercial') }}
            </div>
            <div v-if="p.cost_note" class="text-xs">{{ p.cost_note }}</div>
            <a
              v-if="p.terms_url"
              :href="p.terms_url"
              target="_blank"
              rel="noopener noreferrer"
              class="text-xs text-brand hover:underline"
              >{{ t('providers.terms') }}</a
            >
          </td>
          <td class="p-3">{{ coverage(p) }}</td>
          <td class="whitespace-nowrap p-3">
            <div>{{ p.today.requests }} / {{ p.week.requests }}</div>
            <div v-if="p.week.failures" class="text-xs text-danger">
              {{ t('providers.failures', { n: p.week.failures }) }}
            </div>
            <div v-if="p.daily_quota" class="text-xs">
              {{ t('providers.quota', { n: p.daily_quota }) }}
            </div>
          </td>
          <td class="p-3">
            <div :class="p.enabled ? 'text-success' : 'text-danger'" class="font-medium">
              {{ p.enabled ? t('providers.enabled') : t('providers.disabled') }}
            </div>
            <div v-if="p.circuit_open" class="text-xs text-danger">
              {{ t('providers.circuit') }}
            </div>
            <button
              v-if="canManage"
              class="mt-1 text-brand hover:underline"
              :disabled="busy"
              @click="toggle(p)"
            >
              {{ p.enabled ? t('providers.disable') : t('providers.enable') }}
            </button>
          </td>
        </tr>
      </tbody>
    </table>
  </section>
</template>
