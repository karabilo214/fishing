<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import type { AppUser } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import { formatDateTime } from '@/composables/format'
import { useErrorMessage } from '@/composables/useErrorMessage'

const { t, locale } = useI18n()
const errorMessage = useErrorMessage()

const query = ref('')
const users = ref<AppUser[]>([])
const cursor = ref<string | null>(null)
const busy = ref(false)
const error = ref<string | null>(null)

async function load(reset: boolean): Promise<void> {
  busy.value = true
  error.value = null
  try {
    const page = await adminApi.users(query.value.trim(), reset ? null : cursor.value)
    users.value = reset ? page.data : [...users.value, ...page.data]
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
  <h1 class="mb-4 text-2xl font-bold">{{ t('nav.users') }}</h1>
  <form class="mb-4 flex gap-2" @submit.prevent="load(true)">
    <input
      v-model="query"
      type="search"
      :placeholder="t('users.search')"
      class="w-96 rounded-lg border border-ink/40 bg-white px-3 py-2"
    />
  </form>
  <ErrorBanner :message="error" />
  <table class="w-full overflow-hidden rounded-xl bg-white text-left text-sm shadow">
    <thead class="bg-surface">
      <tr>
        <th class="p-3">{{ t('users.email') }}</th>
        <th class="p-3">{{ t('users.methods') }}</th>
        <th class="p-3">{{ t('users.devices') }}</th>
        <th class="p-3">{{ t('users.created') }}</th>
        <th class="p-3">{{ t('users.status') }}</th>
      </tr>
    </thead>
    <tbody>
      <tr v-for="user in users" :key="user.id" class="border-t border-line">
        <td class="p-3">
          <RouterLink :to="`/users/${user.id}`" class="font-medium hover:underline">{{
            user.email
          }}</RouterLink>
        </td>
        <td class="p-3">{{ user.sign_in_methods.join(', ') }}</td>
        <td class="p-3">{{ user.active_devices }}</td>
        <td class="p-3">{{ formatDateTime(user.created_at, locale) }}</td>
        <td class="p-3">
          <span v-if="user.blocked_at" class="rounded bg-danger/15 px-2 py-0.5">{{
            t('users.blocked')
          }}</span>
          <span v-else-if="user.deletion_scheduled_for" class="rounded bg-warning/20 px-2 py-0.5">
            {{ t('users.deletion', { date: formatDateTime(user.deletion_scheduled_for, locale) }) }}
          </span>
          <span v-else-if="!user.email_verified" class="rounded bg-warning/20 px-2 py-0.5">{{
            t('users.unverified')
          }}</span>
          <span v-else class="rounded bg-success/20 px-2 py-0.5">{{ t('users.active') }}</span>
        </td>
      </tr>
      <tr v-if="!busy && users.length === 0">
        <td colspan="5" class="p-6 text-center">{{ t('users.empty') }}</td>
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
