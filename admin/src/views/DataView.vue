<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import type { DataSection } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import { formatDateTime } from '@/composables/format'
import { useErrorMessage } from '@/composables/useErrorMessage'

const { t, te, locale } = useI18n()
const errorMessage = useErrorMessage()

const sections = ref<DataSection[]>([])
const error = ref<string | null>(null)

function title(section: string): string {
  return te(`data.sections.${section}`) ? t(`data.sections.${section}`) : section
}

/** Numbers grouped by thousands, timestamps in the admin's locale. */
function show(value: unknown): string {
  if (typeof value === 'number') {
    return new Intl.NumberFormat(locale.value).format(value)
  }
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}[ T]\d{2}:/.test(value)) {
    return formatDateTime(value, locale.value)
  }
  if (typeof value === 'boolean') {
    return value ? '✓' : '—'
  }
  return value === null || value === undefined || value === '' ? '—' : String(value)
}

function label(key: string | number): string {
  return te(`data.labels.${key}`) ? t(`data.labels.${key}`) : String(key)
}

function columns(section: DataSection): string[] {
  const first = section.datasets[0]
  return first ? Object.keys(first) : []
}

onMounted(async () => {
  try {
    sections.value = await adminApi.data()
  } catch (e) {
    error.value = errorMessage(e)
  }
})
</script>

<template>
  <h1 class="mb-2 text-2xl font-bold">{{ t('nav.data') }}</h1>
  <p class="mb-4 text-sm">{{ t('data.hint') }}</p>
  <ErrorBanner :message="error" class="mb-4" />
  <section v-for="s in sections" :key="s.section" class="mb-6">
    <h2 class="mb-2 text-lg font-semibold">{{ title(s.section) }}</h2>
    <dl class="mb-3 flex flex-wrap gap-3">
      <div
        v-for="(value, key) in s.figures"
        :key="key"
        class="rounded-xl bg-white px-4 py-2 shadow"
      >
        <dt class="text-xs">{{ label(key) }}</dt>
        <dd class="text-lg font-semibold">{{ show(value) }}</dd>
      </div>
    </dl>
    <table v-if="s.datasets.length" class="w-full rounded-xl bg-white text-left text-sm shadow">
      <thead class="bg-surface">
        <tr>
          <th v-for="c in columns(s)" :key="c" class="p-3">{{ label(c) }}</th>
        </tr>
      </thead>
      <tbody>
        <tr v-for="(row, i) in s.datasets" :key="i" class="border-t border-line">
          <td v-for="c in columns(s)" :key="c" class="p-3">{{ show(row[c]) }}</td>
        </tr>
      </tbody>
    </table>
    <p v-else class="text-sm">{{ t('data.empty') }}</p>
  </section>
</template>
