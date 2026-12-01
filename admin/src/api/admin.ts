import { http } from './http'
import type {
  Admin,
  AdminRole,
  AppUser,
  AuditEntry,
  CursorPage,
  DataProvider,
  DataSection,
  LoginStep,
} from './types'

/** Admin panel API (/admin-api/v1), see docs/ADMIN_PANEL.md. */
export const adminApi = {
  async csrf(): Promise<void> {
    await http.get('/auth/csrf')
  },
  async login(email: string, password: string): Promise<LoginStep> {
    await adminApi.csrf()
    const { data } = await http.post<{ data: { next: LoginStep } }>('/auth/login', {
      email,
      password,
    })
    return data.data.next
  },
  async twoFactorSetup(): Promise<{ secret: string; otpauth_url: string }> {
    const { data } = await http.get<{ data: { secret: string; otpauth_url: string } }>(
      '/auth/two-factor/setup',
    )
    return data.data
  },
  async twoFactor(code: string): Promise<Admin> {
    const { data } = await http.post<{ data: Admin }>('/auth/two-factor', { code })
    return data.data
  },
  async me(): Promise<Admin> {
    const { data } = await http.get<{ data: Admin }>('/auth/me')
    return data.data
  },
  async logout(): Promise<void> {
    await http.post('/auth/logout')
  },
  async changePassword(currentPassword: string, password: string): Promise<void> {
    await http.post('/auth/password', { current_password: currentPassword, password })
  },

  async users(query: string, cursor: string | null): Promise<CursorPage<AppUser>> {
    const { data } = await http.get<CursorPage<AppUser>>('/users', {
      params: { q: query || undefined, cursor: cursor ?? undefined },
    })
    return data
  },
  async user(id: string): Promise<AppUser> {
    const { data } = await http.get<{ data: AppUser }>(`/users/${id}`)
    return data.data
  },
  async blockUser(id: string, reason: string): Promise<AppUser> {
    const { data } = await http.post<{ data: AppUser }>(`/users/${id}/block`, { reason })
    return data.data
  },
  async unblockUser(id: string): Promise<AppUser> {
    const { data } = await http.post<{ data: AppUser }>(`/users/${id}/unblock`)
    return data.data
  },

  async admins(): Promise<Admin[]> {
    const { data } = await http.get<{ data: Admin[] }>('/admins')
    return data.data
  },
  async createAdmin(input: {
    email: string
    name: string
    password: string
    roles: AdminRole[]
  }): Promise<Admin> {
    const { data } = await http.post<{ data: Admin }>('/admins', input)
    return data.data
  },
  async updateAdmin(
    id: string,
    input: { roles?: AdminRole[]; disabled?: boolean; name?: string },
  ): Promise<Admin> {
    const { data } = await http.patch<{ data: Admin }>(`/admins/${id}`, input)
    return data.data
  },
  async resetTwoFactor(id: string): Promise<Admin> {
    const { data } = await http.post<{ data: Admin }>(`/admins/${id}/reset-two-factor`)
    return data.data
  },

  async auditLogs(
    filters: { action?: string; actor_id?: string; subject_id?: string },
    cursor: string | null,
  ): Promise<CursorPage<AuditEntry>> {
    const { data } = await http.get<CursorPage<AuditEntry>>('/audit-logs', {
      params: { ...filters, cursor: cursor ?? undefined },
    })
    return data
  },

  async providers(): Promise<DataProvider[]> {
    const { data } = await http.get<{ data: DataProvider[] }>('/providers')
    return data.data
  },
  async setProviderEnabled(id: string, enabled: boolean, reason: string): Promise<DataProvider> {
    const { data } = await http.patch<{ data: DataProvider }>(`/providers/${id}`, {
      enabled,
      reason,
    })
    return data.data
  },
  async data(): Promise<DataSection[]> {
    const { data } = await http.get<{ data: DataSection[] }>('/data')
    return data.data
  },
}
