import { AxiosError, AxiosHeaders } from 'axios'
import { describe, expect, it } from 'vitest'

import { ApiError, toApiError } from '@/api/http'

function axiosError(status: number | null, data?: unknown): AxiosError {
  const config = { headers: new AxiosHeaders() }
  return new AxiosError(
    'failed',
    undefined,
    config,
    undefined,
    status === null ? undefined : { status, statusText: '', headers: {}, config, data },
  )
}

describe('toApiError', () => {
  it('keeps the stable code and field errors of problem details', () => {
    const error = toApiError(
      axiosError(422, { code: 'validation_failed', errors: { email: ['taken'] } }),
    )

    expect(error).toBeInstanceOf(ApiError)
    expect(error.status).toBe(422)
    expect(error.code).toBe('validation_failed')
    expect(error.errors.email).toEqual(['taken'])
  })

  it('reports a missing response as a network error', () => {
    expect(toApiError(axiosError(null)).code).toBe('network_error')
  })

  it('falls back to internal_error for bodies without a code', () => {
    expect(toApiError(axiosError(502, '<html>')).code).toBe('internal_error')
  })
})
