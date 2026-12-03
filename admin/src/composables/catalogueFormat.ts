/** External links are user initiated and never accept executable schemes. */
export function catalogueSourceUrl(value: string | null | undefined): string | null {
  if (!value) return null
  try {
    const url = new URL(value)
    const hosts = [
      'api.checklistbank.org',
      'www.fishbase.se',
      'data.source.coop',
      'creativecommons.org',
      'fishbaseapi.readme.io',
    ]
    if (
      url.protocol !== 'https:' ||
      url.username ||
      url.password ||
      url.hash ||
      url.port ||
      !hosts.includes(url.hostname)
    )
      return null
    const authority = value.match(/^https:\/\/([^/?#]+)/)?.[1]
    return authority === url.hostname ? url.href : null
  } catch {
    return null
  }
}
