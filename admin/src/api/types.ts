export type AdminRole =
  'super_admin' | 'support' | 'moderator' | 'data_manager' | 'finance' | 'technical_administrator'

export type AdminPermission =
  | 'users.view'
  | 'users.block'
  | 'features.manage'
  | 'audit.view'
  | 'admins.manage'
  | 'data.view'
  | 'providers.manage'
  | 'ai.view'
  | 'ai.manage'
  | 'ai.budget.manage'
  | 'ai.usage.view'
  | 'catalogues.view'
  | 'catalogues.manage'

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

export interface ProviderUse {
  requests: number
  failures: number
  skipped: number
}

/** An external data provider from the registry (roadmap 2.5.1). */
export interface DataProvider {
  id: string
  kind: string
  name: string
  licence: string
  attribution: string
  commercial_use: boolean
  terms_url: string | null
  cost_model: 'free' | 'free_tier' | 'paid'
  cost_note: string | null
  enabled: boolean
  priority: number
  daily_quota: number | null
  endpoint: string | null
  coverage: {
    country_code: string | null
    regional: boolean
    quality: string | null
    data_date: string | null
  }[]
  today: ProviderUse
  week: ProviderUse
  circuit_open: boolean
}

/** One section of imported open data (roadmap 2.5.2). */
export interface DataSection {
  section: string
  figures: Record<string, number | string | null>
  datasets: Record<string, number | string | boolean | null>[]
}
