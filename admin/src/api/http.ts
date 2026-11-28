import axios, { AxiosError } from 'axios'

/** Error of the admin API, carrying the stable problem-details code (docs/API_CONTRACTS.md). */
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly errors: Record<string, string[]> = {},
  ) {
    super(code)
  }
}

interface ProblemDetails {
  code?: string
  errors?: Record<string, string[]>
}

export function toApiError(error: unknown): ApiError {
  if (error instanceof ApiError) {
    return error
  }
  if (error instanceof AxiosError) {
    if (!error.response) {
      return new ApiError(0, 'network_error')
    }
    const body = error.response.data as ProblemDetails | undefined
    return new ApiError(error.response.status, body?.code ?? 'internal_error', body?.errors ?? {})
  }
  return new ApiError(0, 'internal_error')
}

/**
 * Same-origin client: the session cookie is sent automatically and axios copies the
 * XSRF-TOKEN cookie into the X-XSRF-TOKEN header for state-changing requests.
 */
export const http = axios.create({
  baseURL: '/admin-api/v1',
  withCredentials: true,
  withXSRFToken: true,
  headers: { Accept: 'application/json' },
})

let onUnauthenticated: (() => void) | null = null

/** Lets the auth store react when the session ends on the server. */
export function setUnauthenticatedHandler(handler: () => void): void {
  onUnauthenticated = handler
}

http.interceptors.response.use(undefined, (error: unknown) => {
  const apiError = toApiError(error)
  if (apiError.status === 401 && apiError.code === 'unauthenticated') {
    onUnauthenticated?.()
  }
  return Promise.reject(apiError)
})
