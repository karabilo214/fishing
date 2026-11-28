<script setup lang="ts">
import { onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import type { AuditEntry } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import { formatDateTime } from '@/composables/format'
import { useErrorMessage } from '@/composables/useErrorMessage'

const { t, locale } = useI18n()
const errorMessage = useErrorMessage()

const filters = reactive({ action: '', actor_id: '', subject_id: '' })
const entries = ref<AuditEntry[]>([])
const cursor = ref<string | null>(null)
const busy = ref(false)
const error = ref<string | null>(null)

async function load(reset: boolean): Promise<void> {
  busy.value = true
  error.value = null
  try {
    const clean = Object.fromEntries(Object.entries(filters).filter(([, v]) => v.trim() !== ''))
    const page = await adminApi.auditLogs(clean, reset ? null : cursor.value)
    entries.value = reset ? page.data : [...entries.value, ...page.data]
    cursor.value = page.meta.next_cursor
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

onMounted(() => load(true))
</script>

<template>
  <h1 class="mb-4 text-2xl font-bold">{{ t('nav.audit') }}</h1>
  <form class="mb-4 flex flex-wrap gap-2" @submit.prevent="load(true)">
    <input
      v-model="filters.action"
      :placeholder="t('audit.action')"
      class="rounded-lg border border-ink/40 bg-white px-3 py-2"
    />
    <input
      v-model="filters.actor_id"
      :placeholder="t('audit.actor')"
      class="rounded-lg border border-ink/40 bg-white px-3 py-2"
    />
    <input
      v-model="filters.subject_id"
      :placeholder="t('audit.subject')"
      class="rounded-lg border border-ink/40 bg-white px-3 py-2"
    />
    <button type="submit" class="rounded-lg bg-brand px-4 py-2 font-semibold">
      {{ t('audit.apply') }}
    </button>
  </form>
  <ErrorBanner :message="error" class="mb-4" />
  <table class="w-full rounded-xl bg-white text-left text-sm shadow">
    <thead class="bg-surface">
      <tr>
        <th class="p-3">{{ t('audit.time') }}</th>
        <th class="p-3">{{ t('audit.who') }}</th>
        <th class="p-3">{{ t('audit.what') }}</th>
        <th class="p-3">{{ t('audit.details') }}</th>
      </tr>
    </thead>
    <tbody>
      <tr v-for="entry in entries" :key="entry.id" class="border-t border-line align-top">
        <td class="whitespace-nowrap p-3">{{ formatDateTime(entry.created_at, locale) }}</td>
        <td class="p-3">
          <div>{{ entry.actor_type ?? '—' }}</div>
          <code class="text-xs">{{ entry.actor_id }}</code>
        </td>
        <td class="p-3">
          <div class="font-medium">{{ entry.action }}</div>
          <code v-if="entry.subject_id" class="text-xs"
            >{{ entry.subject_type }}: {{ entry.subject_id }}</code
          >
        </td>
        <td class="p-3">
          <code class="text-xs">{{
            entry.context && Object.keys(entry.context).length ? JSON.stringify(entry.context) : ''
          }}</code>
        </td>
      </tr>
      <tr v-if="!busy && entries.length === 0">
        <td colspan="4" class="p-6 text-center">{{ t('audit.empty') }}</td>
      </tr>
    </tbody>
  </table>
  <button
    v-if="cursor"
    class="mt-4 text-brand hover:underline"
    :disabled="busy"
    @click="load(false)"
  >
    {{ t('users.more') }}
  </button>
</template>
