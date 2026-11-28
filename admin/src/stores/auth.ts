import { defineStore } from 'pinia'
import { computed, ref } from 'vue'

import { adminApi } from '@/api/admin'
import { ApiError, setUnauthenticatedHandler } from '@/api/http'
import type { Admin, AdminPermission, LoginStep } from '@/api/types'

/** Signed-in admin and the two-step sign-in (ADR-0006). */
export const useAuthStore = defineStore('auth', () => {
  const admin = ref<Admin | null>(null)
  const checked = ref(false)

  const isSignedIn = computed(() => admin.value !== null)

  function can(permission: AdminPermission): boolean {
    return admin.value?.permissions.includes(permission) ?? false
  }

  /** Restores the session once per page load. */
  async function check(): Promise<void> {
    if (checked.value) {
      return
    }
    try {
      admin.value = await adminApi.me()
    } catch (error) {
      if (!(error instanceof ApiError) || error.status !== 401) {
        throw error
      }
      admin.value = null
    } finally {
      checked.value = true
    }
  }

  async function login(email: string, password: string): Promise<LoginStep> {
    return adminApi.login(email, password)
  }

  async function completeTwoFactor(code: string): Promise<void> {
    admin.value = await adminApi.twoFactor(code)
    checked.value = true
  }

  async function logout(): Promise<void> {
    try {
      await adminApi.logout()
    } finally {
      admin.value = null
    }
  }

  function reset(): void {
    admin.value = null
  }

  setUnauthenticatedHandler(reset)

  return { admin, checked, isSignedIn, can, check, login, completeTwoFactor, logout, reset }
})
