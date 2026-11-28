import type { ErrorEvent } from '@sentry/vue'
import { describe, expect, it } from 'vitest'

import { scrubBreadcrumb, scrubEvent, stripQuery } from '../observability'

describe('error reporting scrubbing', () => {
  it('strips query strings and fragments', () => {
    expect(stripQuery('/admin-api/v1/users?search=a@example.com#top')).toBe('/admin-api/v1/users')
    expect(stripQuery('/users')).toBe('/users')
  })

  it('removes the user and keeps only the bare request url', () => {
    const event = {
      type: undefined,
      user: { email: 'admin@example.com', ip_address: '203.0.113.7' },
      request: {
        url: 'https://admin.test/users?search=bob',
        headers: { Cookie: 'session=abc' },
        query_string: 'search=bob',
      },
    } as ErrorEvent

    const result = scrubEvent(event)

    expect(result.user).toBeUndefined()
    expect(result.request).toEqual({ url: 'https://admin.test/users' })
  })

  it('drops click and console breadcrumbs, strips urls of the rest', () => {
    expect(scrubBreadcrumb({ category: 'ui.click', message: 'button' })).toBeNull()
    expect(scrubBreadcrumb({ category: 'console', message: 'x' })).toBeNull()
    expect(
      scrubBreadcrumb({
        category: 'xhr',
        data: { url: '/admin-api/v1/users?search=bob', method: 'GET' },
      }),
    ).toEqual({ category: 'xhr', data: { url: '/admin-api/v1/users', method: 'GET' } })
    expect(
      scrubBreadcrumb({ category: 'navigation', data: { from: '/users?q=a', to: '/audit?q=b' } }),
    ).toEqual({
      category: 'navigation',
      data: { from: '/users', to: '/audit' },
    })
  })
})
