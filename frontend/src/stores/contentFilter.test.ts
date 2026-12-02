import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createPinia, setActivePinia } from 'pinia'

vi.mock('@/api/publicContent', () => ({
  publicContentApi: {
    getBannedWords: vi.fn(),
  },
}))

import { publicContentApi } from '@/api/publicContent'
import { useContentFilterStore } from './contentFilter'

// Earlier versions persisted the list under this key.
const CACHE_KEY = 'dp-banned-words'

const storage = new Map<string, string>()
const localStorageMock = {
  getItem: (key: string) => storage.get(key) ?? null,
  setItem: (key: string, value: string) => void storage.set(key, value),
  removeItem: (key: string) => void storage.delete(key),
  clear: () => storage.clear(),
}
Object.defineProperty(globalThis, 'localStorage', { value: localStorageMock, writable: true })

function bannedWords(words: string[]) {
  return { schemaVersion: 1, contentVersion: 'abc', words }
}

describe('content filter store', () => {
  beforeEach(() => {
    setActivePinia(createPinia())
    localStorage.clear()
    vi.clearAllMocks()
  })

  it('loads the list once per session without persisting it to the browser', async () => {
    vi.mocked(publicContentApi.getBannedWords).mockResolvedValue(bannedWords(['시발']))
    const store = useContentFilterStore()

    await Promise.all([store.load(), store.load()])

    expect(publicContentApi.getBannedWords).toHaveBeenCalledTimes(1)
    expect(store.isBlocked('오늘 시발 회식')).toBe(true)
    expect(localStorage.getItem(CACHE_KEY)).toBeNull()
  })

  it('ignores and removes a list an earlier version saved to the browser', () => {
    localStorage.setItem(CACHE_KEY, JSON.stringify(['시발']))
    vi.mocked(publicContentApi.getBannedWords).mockResolvedValue(bannedWords(['시발']))

    const store = useContentFilterStore()

    expect(store.isBlocked('시발')).toBe(false)
    expect(localStorage.getItem(CACHE_KEY)).toBeNull()
  })

  it('blocks nothing until a response is available', async () => {
    vi.mocked(publicContentApi.getBannedWords).mockRejectedValue(new Error('offline'))
    const store = useContentFilterStore()

    await store.load()

    expect(store.isBlocked('시발')).toBe(false)
  })

  it('reports the first blocked field across every value it is given', async () => {
    vi.mocked(publicContentApi.getBannedWords).mockResolvedValue(bannedWords(['시발']))
    const store = useContentFilterStore()
    await store.load()

    expect(store.findBlockedWord(['제목', null, undefined, '본문 시.발'])).toBe('시발')
    expect(store.isBlocked('제목', '본문')).toBe(false)
  })
})
