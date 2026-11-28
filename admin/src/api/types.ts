export type AdminRole =
  'super_admin' | 'support' | 'moderator' | 'data_manager' | 'finance' | 'technical_administrator'

export type AdminPermission =
  'users.view' | 'users.block' | 'features.manage' | 'audit.view' | 'admins.manage'

export const ADMIN_ROLES: AdminRole[] = [
  'super_admin',
  'support',
  'moderator',
  'data_manager',
  'finance',
  'technical_administrator',
]

export interface Admin {
  id: string
  email: string
  name: string
  roles: AdminRole[]
  permissions: AdminPermission[]
  two_factor_enabled: boolean
  disabled: boolean
  last_login_at: string | null
  created_at: string
}

export interface AppUser {
  id: string
  email: string
  email_verified: boolean
  locale: string
  sign_in_methods: string[]
  active_devices: number
  blocked_at: string | null
  deletion_scheduled_for: string | null
  created_at: string | null
}

export interface AuditEntry {
  id: string
  action: string
  actor_type: string | null
  actor_id: string | null
  subject_type: string | null
  subject_id: string | null
  context: Record<string, unknown> | null
  ip_address: string | null
  request_id: string | null
  created_at: string
}

export interface CursorPage<T> {
  data: T[]
  meta: { next_cursor: string | null }
}

export type LoginStep = 'two_factor' | 'two_factor_setup'
