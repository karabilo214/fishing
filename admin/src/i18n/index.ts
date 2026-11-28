import { createI18n } from 'vue-i18n'

import en from './en'
import ru from './ru'

export type MessageSchema = typeof ru

const saved = (() => {
  try {
    return localStorage.getItem('admin.locale')
  } catch {
    return null
  }
})()

export const i18n = createI18n({
  legacy: false,
  locale: saved === 'en' ? 'en' : 'ru',
  fallbackLocale: 'en',
  messages: { ru, en },
})

export function setLocale(locale: 'ru' | 'en'): void {
  i18n.global.locale.value = locale
  try {
    localStorage.setItem('admin.locale', locale)
  } catch {
    // Storage unavailable: the choice lasts until reload.
  }
}
