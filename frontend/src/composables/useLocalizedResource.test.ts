import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createPinia, setActivePinia } from 'pinia'
import { effectScope, nextTick, ref } from 'vue'
import { useLocaleStore } from '@/stores/locale'
import { useLocalizedResource } from './useLocalizedResource'
import type { SupportedLocale } from '@/i18n/localeUtils'

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (error: unknown) => void
  const promise = new Promise<T>((res, rej) => {
    resolve = res
    reject = rej
  })
  return { promise, resolve, reject }
}

async function flush() {
  await nextTick()
  await Promise.resolve()
  await Promise.resolve()
}

describe('useLocalizedResource', () => {
  beforeEach(() => {
    setActivePinia(createPinia())
  })

  it('loads in the current locale and reloads when the locale changes', async () => {
    const request = vi.fn(async (locale: SupportedLocale) => `content-${locale}`)
    const localeStore = useLocaleStore()
    const scope = effectScope()
    const resource = scope.run(() => useLocalizedResource(request))!

    expect(request).toHaveBeenCalledWith('ko')
    expect(resource.isLoading.value).toBe(true)
    await flush()
    expect(resource.data.value).toBe('content-ko')
    expect(resource.isLoading.value).toBe(false)

    localeStore.locale = 'en'
    await flush()

    expect(request).toHaveBeenLastCalledWith('en')
    expect(resource.data.value).toBe('content-en')
    scope.stop()
  })

  it('ignores a response for a locale that is no longer current', async () => {
    const ko = deferred<string>()
    const en = deferred<string>()
    const request = vi.fn((locale: SupportedLocale) => (locale === 'ko' ? ko.promise : en.promise))
    const localeStore = useLocaleStore()
    const scope = effectScope()
    const resource = scope.run(() => useLocalizedResource(request))!

    localeStore.locale = 'en'
    await flush()
    en.resolve('content-en')
    await flush()
    ko.resolve('content-ko')
    await flush()

    expect(resource.data.value).toBe('content-en')
    expect(resource.isLoading.value).toBe(false)
    scope.stop()
  })

  it('loads only while enabled and not again for a locale already loaded', async () => {
    const request = vi.fn(async (locale: SupportedLocale) => `content-${locale}`)
    const localeStore = useLocaleStore()
    const enabled = ref(false)
    const scope = effectScope()
    const resource = scope.run(() => useLocalizedResource(request, { enabled: () => enabled.value }))!

    localeStore.locale = 'en'
    await flush()
    expect(request).not.toHaveBeenCalled()

    enabled.value = true
    await flush()
    expect(request).toHaveBeenCalledOnce()
    expect(resource.data.value).toBe('content-en')

    enabled.value = false
    await flush()
    enabled.value = true
    await flush()
    expect(request).toHaveBeenCalledOnce()
    scope.stop()
  })

  it('keeps the error for the current locale and retries on the next trigger', async () => {
    const request = vi.fn<(locale: SupportedLocale) => Promise<string>>()
      .mockRejectedValueOnce(new Error('network'))
      .mockResolvedValueOnce('content-ko')
    const enabled = ref(true)
    const scope = effectScope()
    const resource = scope.run(() => useLocalizedResource(request, { enabled: () => enabled.value }))!

    await flush()
    expect(resource.error.value).toBeInstanceOf(Error)
    expect(resource.isLoading.value).toBe(false)

    enabled.value = false
    await flush()
    enabled.value = true
    await flush()

    expect(request).toHaveBeenCalledTimes(2)
    expect(resource.error.value).toBeNull()
    expect(resource.data.value).toBe('content-ko')
    scope.stop()
  })
})
