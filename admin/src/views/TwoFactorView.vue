<script setup lang="ts">
import QRCode from 'qrcode'
import { onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'

import { adminApi } from '@/api/admin'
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

const setup = route.query.setup === '1'
const qr = ref<string | null>(null)
const secret = ref<string | null>(null)
const code = ref('')
const busy = ref(false)
const error = ref<string | null>(null)

onMounted(async () => {
  if (!setup) {
    return
  }
  try {
    const data = await adminApi.twoFactorSetup()
    secret.value = data.secret
    qr.value = await QRCode.toDataURL(data.otpauth_url, { width: 220, margin: 1 })
  } catch (e) {
    error.value = errorMessage(e)
  }
})

async function submit(): Promise<void> {
  busy.value = true
  error.value = null
  try {
    await auth.completeTwoFactor(code.value.trim())
    const redirect = typeof route.query.redirect === 'string' ? route.query.redirect : '/'
    await router.push(redirect.startsWith('/') ? redirect : '/')
  } catch (e) {
    error.value = errorMessage(e)
    code.value = ''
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
      <h1 class="text-2xl font-bold">
        {{ setup ? t('twoFactor.setupTitle') : t('twoFactor.title') }}
      </h1>
      <p class="text-sm">{{ setup ? t('twoFactor.setupHint') : t('twoFactor.hint') }}</p>
      <div v-if="setup && qr" class="space-y-2 text-center">
        <img
          :src="qr"
          alt="QR"
          class="mx-auto rounded-lg border border-line"
          width="220"
          height="220"
        />
        <p class="text-xs">{{ t('twoFactor.secret') }}</p>
        <code class="block break-all rounded bg-surface p-2 text-sm">{{ secret }}</code>
      </div>
      <ErrorBanner :message="error" />
      <FormField
        v-model="code"
        :label="t('twoFactor.code')"
        inputmode="numeric"
        autocomplete="one-time-code"
        pattern="[0-9]{6}"
        maxlength="6"
        required
      />
      <PrimaryButton type="submit" :busy="busy" class="w-full">{{
        t('twoFactor.submit')
      }}</PrimaryButton>
      <RouterLink to="/login" class="block text-center text-sm hover:underline">{{
        t('twoFactor.back')
      }}</RouterLink>
    </form>
  </div>
</template>
