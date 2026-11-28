<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import type { AppUser } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { formatDateTime } from '@/composables/format'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'

const props = defineProps<{ id: string }>()
const { t, locale } = useI18n()
const auth = useAuthStore()
const errorMessage = useErrorMessage()

const user = ref<AppUser | null>(null)
const blocking = ref(false)
const reason = ref('')
const busy = ref(false)
const error = ref<string | null>(null)

async function run(action: () => Promise<AppUser>): Promise<void> {
  busy.value = true
  error.value = null
  try {
    user.value = await action()
    blocking.value = false
    reason.value = ''
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

onMounted(() => run(() => adminApi.user(props.id)))
</script>

<template>
  <RouterLink to="/users" class="text-sm hover:underline">← {{ t('user.back') }}</RouterLink>
  <ErrorBanner :message="error" class="mt-4" />
  <section v-if="user" class="mt-4 max-w-2xl space-y-4 rounded-xl bg-white p-6 shadow">
    <h1 class="text-2xl font-bold">{{ user.email }}</h1>
    <dl class="grid grid-cols-[12rem_1fr] gap-y-2 text-sm">
      <dt>{{ t('user.id') }}</dt>
      <dd>
        <code>{{ user.id }}</code>
      </dd>
      <dt>{{ t('users.methods') }}</dt>
      <dd>{{ user.sign_in_methods.join(', ') }}</dd>
      <dt>{{ t('users.devices') }}</dt>
      <dd>{{ user.active_devices }}</dd>
      <dt>{{ t('user.locale') }}</dt>
      <dd>{{ user.locale }}</dd>
      <dt>{{ t('users.created') }}</dt>
      <dd>{{ formatDateTime(user.created_at, locale) }}</dd>
    </dl>
    <p v-if="user.blocked_at" class="rounded bg-danger/15 p-3">
      {{ t('user.blockedAt', { date: formatDateTime(user.blocked_at, locale) }) }}
    </p>
    <template v-if="auth.can('users.block')">
      <PrimaryButton
        v-if="user.blocked_at"
        :busy="busy"
        @click="run(() => adminApi.unblockUser(user!.id))"
      >
        {{ t('user.unblock') }}
      </PrimaryButton>
      <template v-else>
        <button
          v-if="!blocking"
          class="rounded-lg border border-danger px-4 py-2 font-semibold text-danger"
          @click="blocking = true"
        >
          {{ t('user.block') }}
        </button>
        <form
          v-else
          class="space-y-3"
          @submit.prevent="run(() => adminApi.blockUser(user!.id, reason))"
        >
          <label class="block text-sm font-medium">
            {{ t('user.reason') }}
            <textarea
              v-model="reason"
              required
              minlength="3"
              maxlength="500"
              class="mt-1 w-full rounded-lg border border-ink/40 p-2"
            />
          </label>
          <div class="flex gap-2">
            <button
              type="submit"
              :disabled="busy"
              class="rounded-lg bg-danger px-4 py-2 font-semibold text-white"
            >
              {{ t('user.confirmBlock') }}
            </button>
            <button type="button" class="px-4 py-2" @click="blocking = false">
              {{ t('user.cancel') }}
            </button>
          </div>
        </form>
      </template>
    </template>
  </section>
</template>
