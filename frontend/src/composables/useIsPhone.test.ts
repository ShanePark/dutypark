import { afterEach, describe, expect, it, vi } from 'vitest'
import { effectScope } from 'vue'
import { PHONE_MEDIA_QUERY, useIsPhone } from './useIsPhone'

type ChangeListener = (event: { matches: boolean }) => void

function installMatchMedia(matches: boolean) {
  const listeners = new Set<ChangeListener>()
  const query = {
    matches,
    addEventListener: vi.fn((_event: string, listener: ChangeListener) => listeners.add(listener)),
    removeEventListener: vi.fn((_event: string, listener: ChangeListener) => listeners.delete(listener)),
  }
  const matchMedia = vi.fn(() => query)
  Object.defineProperty(globalThis, 'window', { value: { matchMedia }, configurable: true })
  return {
    matchMedia,
    query,
    listeners,
    change(next: boolean) {
      listeners.forEach(listener => listener({ matches: next }))
    },
  }
}

afterEach(() => {
  Reflect.deleteProperty(globalThis, 'window')
})

describe('useIsPhone', () => {
  it('matches the phone breakpoint used by the stylesheet', () => {
    expect(PHONE_MEDIA_QUERY).toBe('(max-width: 639px)')
  })

  it('is false without a window', () => {
    expect(useIsPhone().value).toBe(false)
  })

  it('is false when matchMedia is unavailable', () => {
    Object.defineProperty(globalThis, 'window', { value: {}, configurable: true })
    expect(useIsPhone().value).toBe(false)
  })

  it('follows the media query and stops listening when its scope ends', () => {
    const media = installMatchMedia(true)
    const scope = effectScope()
    const isPhone = scope.run(() => useIsPhone())!

    expect(media.matchMedia).toHaveBeenCalledWith('(max-width: 639px)')
    expect(isPhone.value).toBe(true)

    media.change(false)
    expect(isPhone.value).toBe(false)

    scope.stop()
    expect(media.listeners.size).toBe(0)
  })
})
