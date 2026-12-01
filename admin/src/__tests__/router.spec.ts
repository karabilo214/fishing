import { describe, expect, it } from 'vitest'
import type { RouteLocationNormalized } from 'vue-router'

import type { Admin } from '@/api/types'
import { redirectFor } from '@/router'

const support: Admin = {
  id: '1',
  email: 's@example.com',
  name: 'Support',
  roles: ['support'],
  permissions: ['users.view', 'users.block'],
  two_factor_enabled: true,
  disabled: false,
  last_login_at: null,
  created_at: '2026-11-28T00:00:00Z',
}

function route(name: string, fullPath: string, meta: RouteLocationNormalized['meta']) {
  return { name, fullPath, meta } as RouteLocationNormalized
}

describe('redirectFor', () => {
  it('sends anonymous visitors to the sign-in page and remembers the target', () => {
    expect(redirectFor(route('users', '/users', { permission: 'users.view' }), null)).toBe(
      '/login?redirect=%2Fusers',
    )
  })

  it('lets anonymous visitors open public pages', () => {
    expect(redirectFor(route('login', '/login', { public: true }), null)).toBeNull()
  })

  it('keeps signed-in admins out of the sign-in page', () => {
    expect(redirectFor(route('login', '/login', { public: true }), support)).toBe('/')
  })

  it('blocks sections without the permission', () => {
    expect(redirectFor(route('admins', '/admins', { permission: 'admins.manage' }), support)).toBe(
      '/',
    )
    expect(redirectFor(route('users', '/users', { permission: 'users.view' }), support)).toBeNull()
  })

  it('opens the data screens only with the data permission', () => {
    const dataManager: Admin = {
      ...support,
      roles: ['data_manager'],
      permissions: ['data.view', 'providers.manage'],
    }
    const providers = route('providers', '/providers', { permission: 'data.view' })
    expect(redirectFor(providers, dataManager)).toBeNull()
    expect(redirectFor(route('data', '/data', { permission: 'data.view' }), dataManager)).toBeNull()
    expect(redirectFor(providers, support)).toBe('/')
  })
})
