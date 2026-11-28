import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'

import { adminApi } from '@/api/admin'
import { ApiError } from '@/api/http'
import type { Admin } from '@/api/types'
import { useAuthStore } from '@/stores/auth'

const admin: Admin = {
  id: '1',
  email: 'boss@example.com',
  name: 'Boss',
  roles: ['super_admin'],
  permissions: ['users.view', 'admins.manage'],
  two_factor_enabled: true,
  disabled: false,
  last_login_at: null,
  created_at: '2026-11-28T00:00:00Z',
}

describe('auth store', () => {
  beforeEach(() => {
    setActivePinia(createPinia())
    vi.restoreAllMocks()
  })

  it('treats 401 on session check as signed out', async () => {
    vi.spyOn(adminApi, 'me').mockRejectedValue(new ApiError(401, 'unauthenticated'))
    const auth = useAuthStore()

    await auth.check()

    expect(auth.isSignedIn).toBe(false)
    expect(auth.checked).toBe(true)
  })

  it('signs in after the second factor and exposes permissions', async () => {
    vi.spyOn(adminApi, 'twoFactor').mockResolvedValue(admin)
    const auth = useAuthStore()

    await auth.completeTwoFactor('123456')

    expect(auth.isSignedIn).toBe(true)
    expect(auth.can('admins.manage')).toBe(true)
    expect(auth.can('audit.view')).toBe(false)
  })

  it('clears the admin on sign-out even if the request fails', async () => {
    vi.spyOn(adminApi, 'twoFactor').mockResolvedValue(admin)
    vi.spyOn(adminApi, 'logout').mockRejectedValue(new ApiError(0, 'network_error'))
    const auth = useAuthStore()
    await auth.completeTwoFactor('123456')

    await expect(auth.logout()).rejects.toBeInstanceOf(ApiError)
    expect(auth.isSignedIn).toBe(false)
  })
})
