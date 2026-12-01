import { ref, shallowRef, watch } from 'vue'
import { useLocaleStore } from '@/stores/locale'
import type { SupportedLocale } from '@/i18n/localeUtils'

/**
 * Loads server content in the current UI locale and reloads it whenever the locale changes.
 * The previous data stays visible until the new locale's response arrives, and a response for a
 * locale that is no longer current is dropped.
 */
export function useLocalizedResource<T>(
  request: (locale: SupportedLocale) => Promise<T>,
  options: { enabled?: () => boolean } = {},
) {
  const localeStore = useLocaleStore()
  const data = shallowRef<T | null>(null)
  const isLoading = ref(false)
  const error = shallowRef<unknown>(null)
  // Locale of the latest request that succeeded or is still in flight; cleared on failure so the
  // next trigger retries.
  let requestedLocale: SupportedLocale | null = null
  let requestId = 0

  async function load(locale: SupportedLocale) {
    const id = ++requestId
    requestedLocale = locale
    isLoading.value = true
    error.value = null
    try {
      const response = await request(locale)
      if (id === requestId) data.value = response
    } catch (caught) {
      if (id === requestId) {
        error.value = caught
        requestedLocale = null
      }
    } finally {
      if (id === requestId) isLoading.value = false
    }
  }

  watch(
    () => [options.enabled?.() ?? true, localeStore.locale] as const,
    ([enabled, locale]) => {
      if (enabled && requestedLocale !== locale) void load(locale)
    },
    { immediate: true },
  )

  return { data, isLoading, error }
}
