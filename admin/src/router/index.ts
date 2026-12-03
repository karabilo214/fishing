import { createRouter, createWebHistory, type RouteLocationNormalized } from 'vue-router'

import type { Admin, AdminPermission, AdminRole } from '@/api/types'
import { useAuthStore } from '@/stores/auth'

declare module 'vue-router' {
  interface RouteMeta {
    /** Screen available without signing in. */
    public?: boolean
    /** Permission required to open the screen. */
    permission?: AdminPermission
    superAdmin?: boolean
    roles?: AdminRole[]
  }
}

/** Where to go instead of the requested route (pure; covered by tests). */
export function redirectFor(to: RouteLocationNormalized, admin: Admin | null): string | null {
  if (to.meta.public) {
    return admin && to.name === 'login' ? '/' : null
  }
  if (!admin) {
    return `/login?redirect=${encodeURIComponent(to.fullPath)}`
  }
  if (to.meta.superAdmin && !admin.roles.includes('super_admin')) {
    return '/'
  }
  if (to.meta.roles && !to.meta.roles.some((role) => admin.roles.includes(role))) {
    return '/'
  }
  if (to.meta.permission && !admin.permissions.includes(to.meta.permission)) {
    return '/'
  }
  return null
}

const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: [
    {
      path: '/login',
      name: 'login',
      component: () => import('@/views/LoginView.vue'),
      meta: { public: true },
    },
    {
      path: '/two-factor',
      name: 'two-factor',
      component: () => import('@/views/TwoFactorView.vue'),
      meta: { public: true },
    },
    {
      path: '/',
      component: () => import('@/components/AppLayout.vue'),
      children: [
        { path: '', name: 'dashboard', component: () => import('@/views/DashboardView.vue') },
        {
          path: 'users',
          name: 'users',
          component: () => import('@/views/UsersView.vue'),
          meta: { permission: 'users.view' },
        },
        {
          path: 'users/:id',
          name: 'user',
          component: () => import('@/views/UserDetailView.vue'),
          meta: { permission: 'users.view' },
          props: true,
        },
        {
          path: 'admins',
          name: 'admins',
          component: () => import('@/views/AdminsView.vue'),
          meta: { permission: 'admins.manage' },
        },
        {
          path: 'audit',
          name: 'audit',
          component: () => import('@/views/AuditLogView.vue'),
          meta: { permission: 'audit.view' },
        },
        {
          path: 'providers',
          name: 'providers',
          component: () => import('@/views/ProvidersView.vue'),
          meta: { permission: 'data.view' },
        },
        {
          path: 'data',
          name: 'data',
          component: () => import('@/views/DataView.vue'),
          meta: { permission: 'data.view' },
        },
        {
          path: 'ai',
          name: 'ai',
          component: () => import('@/views/AiView.vue'),
          meta: { superAdmin: true },
        },
        {
          path: 'catalogues',
          name: 'catalogues',
          component: () => import('@/views/CataloguesView.vue'),
          meta: { permission: 'catalogues.view', roles: ['super_admin', 'data_manager'] },
        },
        { path: 'account', name: 'account', component: () => import('@/views/AccountView.vue') },
      ],
    },
    { path: '/:pathMatch(.*)*', redirect: '/' },
  ],
})

router.beforeEach(async (to) => {
  const auth = useAuthStore()
  await auth.check()
  return redirectFor(to, auth.admin) ?? true
})

export default router
