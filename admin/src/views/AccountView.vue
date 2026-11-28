<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import { ApiError } from '@/api/http'
import ErrorBanner from '@/components/ErrorBanner.vue'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { useErrorMessage } from '@/composables/useErrorMessage'

const { t } = useI18n()
const errorMessage = useErrorMessage()

const current = ref('')
const next = ref('')
const busy = ref(false)
const error = ref<string | null>(null)
const passwordError = ref<string | undefined>()
const done = ref(false)

async function submit(): Promise<void> {
  busy.value = true
  error.value = null
  passwordError.value = undefined
  done.value = false
  try {
    await adminApi.changePassword(current.value, next.value)
    current.value = ''
    next.value = ''
    done.value = true
  } catch (e) {
    error.value = errorMessage(e)
    passwordError.value = e instanceof ApiError ? e.errors.password?.[0] : undefined
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <form class="max-w-md space-y-4 rounded-xl bg-white p-6 shadow" @submit.prevent="submit">
    <h1 class="text-xl font-bold">{{ t('account.title') }}</h1>
    <ErrorBanner :message="error" />
    <p v-if="done" class="rounded bg-success/20 p-3 text-sm">{{ t('account.done') }}</p>
    <FormField
      v-model="current"
      :label="t('account.current')"
      type="password"
      autocomplete="current-password"
      required
    />
    <FormField
      v-model="next"
      :label="t('account.new')"
      type="password"
      autocomplete="new-password"
      minlength="12"
      :error="passwordError"
      required
    />
    <PrimaryButton type="submit" :busy="busy">{{ t('account.submit') }}</PrimaryButton>
  </form>
</template>
