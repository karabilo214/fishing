import { useI18n } from 'vue-i18n'

import { ApiError } from '@/api/http'

/** Localised message for an API error, chosen by its stable code. */
export function useErrorMessage() {
  const { t, te } = useI18n()

  return (error: unknown): string => {
    const code = error instanceof ApiError ? error.code : 'unknown'
    const key = `errors.${code}`
    return te(key) ? t(key) : t('errors.unknown')
  }
}
