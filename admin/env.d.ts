/// <reference types="vite/client" />

interface ImportMetaEnv {
  /** Sentry DSN of the admin project; empty disables error reporting. Set at build time only. */
  readonly VITE_SENTRY_DSN?: string
  readonly VITE_SENTRY_ENVIRONMENT?: string
  readonly VITE_SENTRY_RELEASE?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
