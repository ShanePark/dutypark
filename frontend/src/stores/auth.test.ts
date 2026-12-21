import { beforeEach, describe, expect, it, vi } from 'vitest'
import { createPinia, setActivePinia } from 'pinia'
import { authApi } from '@/api/auth'
import { resetRefreshState } from '@/api/client'

const push = vi.fn()
const currentRoute = {
  value: {
    fullPath: '/duty/5?month=2',
  },
}

let authFailureHandler: (() => void) | null = null
let impersonationExpiredHandler: (() => void) | null = null
let hasConfirmedSession: (() => boolean) | null = null

const localStorageMock = {
  getItem: vi.fn<(key: string) => string | null>(() => null),
  setItem: vi.fn(),
  removeItem: vi.fn(),
}

Object.defineProperty(globalThis, 'localStorage', {
  value: localStorageMock,
  configurable: true,
})

vi.mock('@/api/auth', () => ({
  authApi: {
    login: vi.fn(),
    logout: vi.fn(),
    refresh: vi.fn(),
    getStatus: vi.fn(),
    impersonate: vi.fn(),
    restore: vi.fn(),
  },
}))

vi.mock('@/api/client', () => ({
  setAuthFailureHandler: vi.fn((handler: () => void) => {
    authFailureHandler = handler
  }),
  setImpersonationHandlers: vi.fn((_checker: () => boolean, handler: () => void) => {
    impersonationExpiredHandler = handler
  }),
  setSessionChecker: vi.fn((checker: () => boolean) => {
    hasConfirmedSession = checker
  }),
  resetRefreshState: vi.fn(),
}))

vi.mock('@/router', () => ({
  default: {
    push,
    currentRoute,
  },
}))

const documentStub = { cookie: '' }
vi.stubGlobal('document', documentStub)

describe('auth store redirect handling', async () => {
  const { useAuthStore } = await import('./auth')

  const member = {
    id: 1,
    email: 'member@example.com',
    name: 'Member',
    teamId: null,
    team: null,
    isAdmin: false,
    isImpersonating: false,
    originalMemberId: null,
  }

  beforeEach(() => {
    setActivePinia(createPinia())
    push.mockReset()
    currentRoute.value.fullPath = '/duty/5?month=2'
    authFailureHandler = null
    impersonationExpiredHandler = null
    hasConfirmedSession = null
    documentStub.cookie = 'access_token_expires_at=0'
    localStorageMock.getItem.mockReset()
    const storage = new Map<string, string>()
    localStorageMock.getItem.mockImplementation(key => storage.get(key) ?? null)
    localStorageMock.setItem.mockImplementation((key: string, value: string) => storage.set(key, value))
    localStorageMock.removeItem.mockImplementation((key: string) => storage.delete(key))
    localStorageMock.setItem.mockClear()
    localStorageMock.removeItem.mockClear()
    vi.mocked(authApi.login).mockReset()
    vi.mocked(authApi.logout).mockReset()
    vi.mocked(authApi.refresh).mockReset()
    vi.mocked(authApi.getStatus).mockReset()
    vi.mocked(authApi.impersonate).mockReset()
    vi.mocked(authApi.restore).mockReset()
    vi.mocked(resetRefreshState).mockClear()
  })

  it('redirects auth failures back to the original page after login', () => {
    const store = useAuthStore()
    store.setUser(member)
    localStorageMock.removeItem.mockClear()

    expect(authFailureHandler).not.toBeNull()
    authFailureHandler?.()

    expect(store.user).toBeNull()
    expect(store.isLoggedIn).toBe(false)
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-login-member')
    expect(push).toHaveBeenCalledWith({
      name: 'login',
      query: {
        redirect: '/duty/5?month=2',
      },
    })
    expect(useAuthStore().isInitialized).toBe(true)
  })

  it('redirects expired impersonation sessions with the current path', () => {
    useAuthStore()

    expect(impersonationExpiredHandler).not.toBeNull()
    impersonationExpiredHandler?.()

    expect(push).toHaveBeenCalledWith({
      name: 'login',
      query: {
        redirect: '/duty/5?month=2',
      },
    })
    expect(useAuthStore().isInitialized).toBe(true)
  })

  it('completes account deletion locally without redirecting or persisting completion state', async () => {
    const { resetRefreshState } = await import('@/api/client')
    vi.mocked(resetRefreshState).mockClear()
    const store = useAuthStore()
    store.setUser(member)

    store.completeAccountDeletion()

    expect(store.user).toBeNull()
    expect(store.isLoggedIn).toBe(false)
    expect(store.isInitialized).toBe(true)
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-login-member')
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-impersonation-expires')
    expect(resetRefreshState).toHaveBeenCalled()
    expect(push).not.toHaveBeenCalled()
    expect(localStorageMock.setItem).not.toHaveBeenCalledWith(
      expect.stringContaining('deletion'),
      expect.anything(),
    )
  })

  it.each([
    [{ code: 'ERR_NETWORK' }, 'offline'],
    [{ code: 'ECONNABORTED' }, 'timeout'],
    [{ response: { status: 503 } }, 'server error'],
  ])('uses a safe guest state when the startup session check fails due to %s (%s)', async (error, _label) => {
    localStorageMock.setItem('dp-login-member', JSON.stringify(member))
    vi.mocked(authApi.getStatus).mockRejectedValue(error)
    const store = useAuthStore()

    expect(store.isLoggedIn).toBe(true)
    await store.initialize()

    expect(store.user).toBeNull()
    expect(store.isLoggedIn).toBe(false)
    expect(store.sessionCheckFailed).toBe(true)
    expect(authApi.refresh).not.toHaveBeenCalled()
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-login-member')

    vi.mocked(authApi.getStatus).mockResolvedValue(member)
    setActivePinia(createPinia())
    const reloadedStore = useAuthStore()
    await reloadedStore.initialize()
    expect(reloadedStore.user).toEqual(member)
    expect(reloadedStore.sessionCheckFailed).toBe(false)
  })

  it('treats an invalid or missing refresh session as a normal guest state', async () => {
    vi.mocked(authApi.getStatus).mockRejectedValue({ response: { status: 401 } })
    vi.mocked(authApi.refresh).mockRejectedValue({ response: { status: 401 } })
    const store = useAuthStore()

    await store.initialize()

    expect(store.isLoggedIn).toBe(false)
    expect(store.sessionCheckFailed).toBe(false)
    expect(authApi.refresh).toHaveBeenCalledTimes(1)
  })

  it('does not try to refresh for a visitor without a session', async () => {
    documentStub.cookie = ''
    vi.mocked(authApi.getStatus).mockResolvedValue(null)
    const store = useAuthStore()

    await store.initialize()

    expect(store.isLoggedIn).toBe(false)
    expect(store.sessionCheckFailed).toBe(false)
    expect(authApi.refresh).not.toHaveBeenCalled()
  })

  it('refreshes a session whose expiry cookie arrives with the status response', async () => {
    documentStub.cookie = ''
    vi.mocked(authApi.getStatus)
      .mockImplementationOnce(async () => {
        documentStub.cookie = 'access_token_expires_at=0'
        return null
      })
      .mockResolvedValueOnce(member)
    vi.mocked(authApi.refresh).mockResolvedValue({ expiresIn: 1800 })
    const store = useAuthStore()

    await store.initialize()

    expect(store.user).toEqual(member)
  })

  it('refreshes a remembered member while the server does not send the expiry cookie yet', async () => {
    documentStub.cookie = ''
    localStorageMock.setItem('dp-login-member', JSON.stringify(member))
    vi.mocked(authApi.getStatus).mockResolvedValueOnce(null).mockResolvedValueOnce(member)
    vi.mocked(authApi.refresh).mockResolvedValue({ expiresIn: 1800 })
    const store = useAuthStore()

    await store.initialize()

    expect(store.user).toEqual(member)
  })

  it('confirms a session only after the startup check found a member', async () => {
    localStorageMock.setItem('dp-login-member', JSON.stringify(member))
    vi.mocked(authApi.getStatus).mockResolvedValue(member)
    const store = useAuthStore()

    expect(store.isLoggedIn).toBe(true)
    expect(hasConfirmedSession?.()).toBe(false)

    await store.initialize()
    expect(hasConfirmedSession?.()).toBe(true)

    authFailureHandler?.()
    expect(hasConfirmedSession?.()).toBe(false)
  })

  it('stays in guest state after a transient refresh failure and retries on reload', async () => {
    vi.mocked(authApi.getStatus).mockResolvedValueOnce(null)
    vi.mocked(authApi.refresh).mockRejectedValue({ response: { status: 500 } })
    const store = useAuthStore()

    await store.initialize()

    expect(store.isLoggedIn).toBe(false)
    expect(store.sessionCheckFailed).toBe(true)

    vi.mocked(authApi.getStatus).mockResolvedValueOnce(null).mockResolvedValueOnce(member)
    vi.mocked(authApi.refresh).mockResolvedValueOnce({ expiresIn: 3600 })
    await store.initialize()

    expect(store.isLoggedIn).toBe(false)
    expect(authApi.getStatus).toHaveBeenCalledTimes(1)
    expect(authApi.refresh).toHaveBeenCalledTimes(1)

    setActivePinia(createPinia())
    const reloadedStore = useAuthStore()
    await reloadedStore.initialize()
    expect(authApi.refresh).toHaveBeenCalledTimes(2)
    expect(authApi.getStatus).toHaveBeenCalledTimes(3)
    expect(reloadedStore.user).toEqual(member)
    expect(reloadedStore.sessionCheckFailed).toBe(false)
  })

  it('rechecks the session on reload after a transient checkAuth failure', async () => {
    const store = useAuthStore()
    const error = { code: 'ERR_NETWORK' }
    vi.mocked(authApi.getStatus).mockRejectedValueOnce(error).mockResolvedValue(member)

    await expect(store.checkAuth()).rejects.toEqual(error)
    expect(store.sessionCheckFailed).toBe(true)

    setActivePinia(createPinia())
    const reloadedStore = useAuthStore()
    await reloadedStore.initialize()
    expect(reloadedStore.user).toEqual(member)
    expect(reloadedStore.sessionCheckFailed).toBe(false)
  })

  it('allows refreshes again once checkAuth confirms a new sign-in', async () => {
    const store = useAuthStore()
    vi.mocked(authApi.getStatus).mockResolvedValueOnce(null).mockResolvedValueOnce(member)

    await store.checkAuth()
    expect(resetRefreshState).not.toHaveBeenCalled()

    await store.checkAuth()
    expect(resetRefreshState).toHaveBeenCalledOnce()
  })

  it('keeps a browser with an existing explicit-login requirement in guest state on reload', async () => {
    localStorageMock.getItem.mockImplementation((key: string) => {
      if (key === 'dp-login-member') return JSON.stringify(member)
      if (key === 'dp-session-recovery-login-required') return 'true'
      return null
    })
    vi.mocked(authApi.getStatus).mockResolvedValue(member)
    const store = useAuthStore()

    await store.initialize()

    expect(store.isLoggedIn).toBe(false)
    expect(store.sessionCheckFailed).toBe(true)
    expect(authApi.getStatus).not.toHaveBeenCalled()
    expect(authApi.refresh).not.toHaveBeenCalled()
  })

  it('clears the startup warning after an explicit successful login', async () => {
    vi.mocked(authApi.getStatus).mockRejectedValueOnce({ code: 'ERR_NETWORK' })
    const store = useAuthStore()
    await store.initialize()
    expect(store.sessionCheckFailed).toBe(true)

    localStorageMock.removeItem.mockClear()
    vi.mocked(authApi.login).mockResolvedValue({ expiresIn: 3600 })
    vi.mocked(authApi.getStatus).mockResolvedValue(member)
    await store.login({ email: 'member@example.com', password: 'password', rememberMe: false })

    expect(store.user).toEqual(member)
    expect(store.sessionCheckFailed).toBe(false)
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-session-recovery-login-required')
  })

  it.each([
    [{ code: 'ERR_NETWORK' }, 'offline'],
    [{ code: 'ECONNABORTED' }, 'timeout'],
    [{ response: { status: 401 } }, 'unauthorized'],
    [{ response: { status: 503 } }, 'server error'],
  ])('clears all local auth state even when server logout fails due to %s (%s)', async (logoutError, _label) => {
    const { resetRefreshState } = await import('@/api/client')
    vi.mocked(resetRefreshState).mockClear()
    localStorageMock.getItem.mockImplementation((key: string) => {
      if (key === 'dp-impersonation-expires') return '123456789'
      return null
    })
    vi.mocked(authApi.logout).mockRejectedValue(logoutError)
    const store = useAuthStore()
    store.setUser({ ...member, isImpersonating: true })
    localStorageMock.setItem.mockClear()
    localStorageMock.removeItem.mockClear()

    await expect(store.logout()).resolves.toBe(false)

    expect(store.user).toBeNull()
    expect(store.isLoggedIn).toBe(false)
    expect(store.impersonationExpiresAt).toBeNull()
    expect(store.isInitialized).toBe(true)
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-login-member')
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-impersonation-expires')
    expect(localStorageMock.setItem).toHaveBeenCalledWith('dp-session-recovery-login-required', 'true')
    expect(resetRefreshState).toHaveBeenCalled()
  })

  it('reports a confirmed server logout after clearing local auth state', async () => {
    vi.mocked(authApi.logout).mockResolvedValue()
    const store = useAuthStore()
    store.setUser(member)
    localStorageMock.removeItem.mockClear()

    await expect(store.logout()).resolves.toBe(true)

    expect(store.isLoggedIn).toBe(false)
    expect(store.isInitialized).toBe(true)
    expect(localStorageMock.removeItem).toHaveBeenCalledWith('dp-session-recovery-login-required')
  })
})
