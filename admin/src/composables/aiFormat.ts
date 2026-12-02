/** Keep every server decimal digit. No money, count or meter passes through Number. */
export function formatAiDecimal(value: string, locale: string): string {
  if (!/^-?\d+(?:\.\d+)?$/.test(value)) return value
  const [integer = '', fraction] = value.split('.')
  const grouped = new Intl.NumberFormat(locale).format(BigInt(integer))
  if (fraction === undefined) return grouped
  const separator =
    new Intl.NumberFormat(locale).formatToParts(1.1).find((part) => part.type === 'decimal')
      ?.value ?? '.'
  return `${grouped}${separator}${fraction}`
}

export function formatAiUtc(value: string, locale: string): string {
  return new Intl.DateTimeFormat(locale, {
    dateStyle: 'medium',
    timeStyle: 'medium',
    timeZone: 'UTC',
  }).format(new Date(value))
}
