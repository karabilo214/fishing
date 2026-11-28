<script setup lang="ts">
import { onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'

import { adminApi } from '@/api/admin'
import { ApiError } from '@/api/http'
import { ADMIN_ROLES, type Admin, type AdminRole } from '@/api/types'
import ErrorBanner from '@/components/ErrorBanner.vue'
import FormField from '@/components/FormField.vue'
import PrimaryButton from '@/components/PrimaryButton.vue'
import { formatDateTime } from '@/composables/format'
import { useErrorMessage } from '@/composables/useErrorMessage'
import { useAuthStore } from '@/stores/auth'

const { t, locale } = useI18n()
const auth = useAuthStore()
const errorMessage = useErrorMessage()

const admins = ref<Admin[]>([])
const error = ref<string | null>(null)
const fieldErrors = ref<Record<string, string[]>>({})
const busy = ref(false)
const form = reactive({ email: '', name: '', password: '', roles: [] as AdminRole[] })

async function guarded(action: () => Promise<void>): Promise<void> {
  busy.value = true
  error.value = null
  fieldErrors.value = {}
  try {
    await action()
  } catch (e) {
    error.value = errorMessage(e)
    if (e instanceof ApiError) {
      fieldErrors.value = e.errors
    }
  } finally {
    busy.value = false
  }
}

const reload = () => guarded(async () => void (admins.value = await adminApi.admins()))

function replace(updated: Admin): void {
  admins.value = admins.value.map((a) => (a.id === updated.id ? updated : a))
}

const create = () =>
  guarded(async () => {
    admins.value = [...admins.value, await adminApi.createAdmin({ ...form })]
    Object.assign(form, { email: '', name: '', password: '', roles: [] })
  })

const toggleRole = (admin: Admin, role: AdminRole) =>
  guarded(async () => {
    const roles = admin.roles.includes(role)
      ? admin.roles.filter((r) => r !== role)
      : [...admin.roles, role]
    replace(await adminApi.updateAdmin(admin.id, { roles }))
  })

const toggleDisabled = (admin: Admin) =>
  guarded(async () => replace(await adminApi.updateAdmin(admin.id, { disabled: !admin.disabled })))

const resetTwoFactor = (admin: Admin) =>
  guarded(async () => replace(await adminApi.resetTwoFactor(admin.id)))

onMounted(reload)
</script>

<template>
  <h1 class="mb-4 text-2xl font-bold">{{ t('nav.admins') }}</h1>
  <ErrorBanner :message="error" class="mb-4" />
  <table class="w-full rounded-xl bg-white text-left text-sm shadow">
    <thead class="bg-surface">
      <tr>
        <th class="p-3">{{ t('admins.name') }}</th>
        <th class="p-3">{{ t('admins.roles') }}</th>
        <th class="p-3">{{ t('admins.twoFactor') }}</th>
        <th class="p-3">{{ t('admins.lastLogin') }}</th>
        <th class="p-3" />
      </tr>
    </thead>
    <tbody>
      <tr
        v-for="admin in admins"
        :key="admin.id"
        class="border-t border-line align-top"
        :class="{ 'opacity-60': admin.disabled }"
      >
        <td class="p-3">
          <div class="font-medium">
            {{ admin.name }} <span v-if="admin.id === auth.admin?.id">({{ t('admins.you') }})</span>
          </div>
          <div>{{ admin.email }}</div>
          <div v-if="admin.disabled" class="text-danger">{{ t('admins.disabled') }}</div>
        </td>
        <td class="p-3">
          <label
            v-for="role in ADMIN_ROLES"
            :key="role"
            class="mr-3 inline-flex items-center gap-1"
          >
            <input
              type="checkbox"
              :checked="admin.roles.includes(role)"
              :disabled="busy"
              @change="toggleRole(admin, role)"
            />
            {{ t(`roles.${role}`) }}
          </label>
        </td>
        <td class="p-3">{{ admin.two_factor_enabled ? t('admins.yes') : t('admins.no') }}</td>
        <td class="p-3">{{ formatDateTime(admin.last_login_at, locale) }}</td>
        <td class="space-y-1 p-3 text-right">
          <button
            class="block w-full text-brand hover:underline"
            :disabled="busy"
            @click="toggleDisabled(admin)"
          >
            {{ admin.disabled ? t('admins.enable') : t('admins.disable') }}
          </button>
          <button
            class="block w-full text-brand hover:underline"
            :disabled="busy"
            @click="resetTwoFactor(admin)"
          >
            {{ t('admins.resetTwoFactor') }}
          </button>
        </td>
      </tr>
    </tbody>
  </table>

  <form class="mt-8 max-w-xl space-y-3 rounded-xl bg-white p-6 shadow" @submit.prevent="create">
    <h2 class="text-lg font-bold">{{ t('admins.create') }}</h2>
    <FormField
      v-model="form.name"
      :label="t('admins.name')"
      :error="fieldErrors.name?.[0]"
      required
    />
    <FormField
      v-model="form.email"
      :label="t('admins.email')"
      type="email"
      :error="fieldErrors.email?.[0]"
      required
    />
    <FormField
      v-model="form.password"
      :label="t('admins.password')"
      type="password"
      autocomplete="new-password"
      :error="fieldErrors.password?.[0]"
      required
    />
    <fieldset>
      <legend class="mb-1 text-sm font-medium">{{ t('admins.roles') }}</legend>
      <label v-for="role in ADMIN_ROLES" :key="role" class="mr-3 inline-flex items-center gap-1">
        <input v-model="form.roles" type="checkbox" :value="role" />
        {{ t(`roles.${role}`) }}
      </label>
    </fieldset>
    <PrimaryButton type="submit" :busy="busy">{{ t('admins.save') }}</PrimaryButton>
  </form>
</template>
