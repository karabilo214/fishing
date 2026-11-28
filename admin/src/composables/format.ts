/** Date and time in the admin's locale; empty for missing values. */
export function formatDateTime(value: string | null | undefined, locale: string): string {
  if (!value) {
    return '—'
  }
  return new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeStyle: 'short' }).format(
    new Date(value),
  )
}
