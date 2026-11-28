<script setup lang="ts">
import { ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'

import ErrorBanner from '@/components/ErrorBanner.vue'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'

const { t } = useI18n()
const auth = useAuthStore()
const router = useRouter()
const route = useRoute()
const errorMessage = useErrorMessage()

const email = ref('')
const password = ref('')
const busy = ref(false)
const error = ref<string | null>(null)

async function submit(): Promise<void> {
  busy.value = true
  error.value = null
  try {
    const next = await auth.login(email.value.trim(), password.value)
    await router.push({
      name: 'two-factor',
      query: {
        setup: next === 'two_factor_setup' ? '1' : undefined,
        redirect: route.query.redirect,
      },
    })
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div class="flex min-h-screen items-center justify-center bg-night p-4">
    <form
      class="w-full max-w-sm space-y-4 rounded-2xl bg-white p-8 shadow-xl"
      @submit.prevent="submit"
    >
      <h1 class="text-2xl font-bold">{{ t('login.title') }}</h1>
      <ErrorBanner :message="error" />
      <FormField
        v-model="email"
        :label="t('login.email')"
        type="email"
        autocomplete="username"
        required
      />
      <FormField
        v-model="password"
        :label="t('login.password')"
        type="password"
        autocomplete="current-password"
        required
      />
      <PrimaryButton type="submit" :busy="busy" class="w-full">{{
        t('login.submit')
      }}</PrimaryButton>
    </form>
  </div>
</template>
