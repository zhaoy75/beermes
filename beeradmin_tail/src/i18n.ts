import { createI18n } from 'vue-i18n'
import en from './locales/en.json'
import ja from './locales/ja.json'

export type SupportedLocale = 'en' | 'ja'

const localeStorageKey = 'beeradmin.locale'
const fallbackLocale: SupportedLocale = 'en'

export function normalizeSupportedLocale(value: string | null | undefined): SupportedLocale | null {
  const locale = value?.toLowerCase()
  if (!locale) return null
  if (locale.startsWith('ja')) return 'ja'
  if (locale.startsWith('en')) return 'en'
  return null
}

export function storeLocale(value: string | null | undefined) {
  const locale = normalizeSupportedLocale(value)
  if (!locale || typeof window === 'undefined') return
  window.localStorage.setItem(localeStorageKey, locale)
}

const stored = typeof window !== 'undefined' ? window.localStorage.getItem(localeStorageKey) : null
const browser = (typeof navigator !== 'undefined' && navigator.language) || 'en'
const initial = normalizeSupportedLocale(stored) ?? normalizeSupportedLocale(browser) ?? fallbackLocale

export const i18n = createI18n({
  legacy: false,
  globalInjection: true,
  locale: initial,
  fallbackLocale,
  messages: { en, ja },
})

export default i18n
