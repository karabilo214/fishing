import * as Sentry from '@sentry/vue'
import type { App } from 'vue'
import type { Router } from 'vue-router'

/**
 * Error reporting for the admin panel (docs/ADMIN_PANEL.md, "Ошибки").
 *
 * Off unless the build sets VITE_SENTRY_DSN. Errors only: no tracing, no replay.
 * Private by Default: no user, request data, console output or click breadcrumbs;
 * URLs lose their query strings (they carry user search terms such as emails).
 */
export function initErrorReporting(app: App, router: Router): void {
  const dsn = import.meta.env.VITE_SENTRY_DSN
  if (!dsn) {
    return
  }

  Sentry.init({
    app,
    dsn,
    environment: import.meta.env.VITE_SENTRY_ENVIRONMENT || import.meta.env.MODE,
    release: import.meta.env.VITE_SENTRY_RELEASE || undefined,
    dataCollection: {
      userInfo: false,
      cookies: false,
      httpHeaders: false,
      httpBodies: [],
      urlQueryParams: false,
    },
    integrations: (defaults) =>
      defaults
        .filter((integration) => integration.name !== 'Breadcrumbs')
        .concat(Sentry.breadcrumbsIntegration({ dom: false })),
    beforeSend: scrubEvent,
    beforeBreadcrumb: scrubBreadcrumb,
  })

  router.onError((error) => Sentry.captureException(error))
}

export function stripQuery(url: string): string {
  return url.split(/[?#]/, 1)[0] ?? url
}

export function scrubEvent<T extends Sentry.ErrorEvent>(event: T): T {
  delete event.user
  if (event.request) {
    event.request = event.request.url ? { url: stripQuery(event.request.url) } : {}
  }
  return event
}

export function scrubBreadcrumb(breadcrumb: Sentry.Breadcrumb): Sentry.Breadcrumb | null {
  if (breadcrumb.category === 'ui.click' || breadcrumb.category === 'console') {
    return null
  }
  const data = breadcrumb.data
  if (data) {
    for (const key of ['url', 'from', 'to']) {
      const value = data[key]
      if (typeof value === 'string') {
        data[key] = stripQuery(value)
      }
    }
  }
  return breadcrumb
}
