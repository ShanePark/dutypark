import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import axios, { type AxiosAdapter, type InternalAxiosRequestConfig } from 'axios'
import apiClient, {
  adminApiClient,
  resetRefreshState,
  setAuthFailureHandler,
  setImpersonationHandlers,
  setSessionChecker,
} from './client'
import { authApi } from './auth'

function unauthorized(config: InternalAxiosRequestConfig) {
  return {
    config,
    isAxiosError: true,
    response: {
      status: 401,
      data: {},
      headers: {},
      config,
    },
  }
}

describe('api client session recovery', () => {
  const originalAdapter = apiClient.defaults.adapter

  beforeEach(() => {
    resetRefreshState()
    setAuthFailureHandler(vi.fn())
    setImpersonationHandlers(() => false, vi.fn())
  })

  afterEach(() => {
    apiClient.defaults.adapter = originalAdapter
    setImpersonationHandlers(() => false, vi.fn())
    vi.restoreAllMocks()
  })

  it.each([
    [400, false], [403, false], [400, true], [403, true],
  ])('keeps the session for business status %i with impersonation %s', async (status, impersonating) => {
    const authFailure = vi.fn()
    const impersonationExpired = vi.fn()
    setAuthFailureHandler(authFailure)
    setImpersonationHandlers(() => impersonating, impersonationExpired)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => {
      throw { ...unauthorized(config), response: {
        ...unauthorized(config).response, status,
        data: { code: status === 400 ? 'auth.password.currentMismatch' : 'auth.reauth.impersonationForbidden' },
      } }
    }) as AxiosAdapter
    apiClient.defaults.adapter = adapter
    const log = vi.spyOn(console, 'error').mockImplementation(() => {})

    await expect(apiClient.put('/auth/password', {})).rejects.toMatchObject({ response: { status } })

    expect(adapter).toHaveBeenCalledOnce()
    expect(refresh).not.toHaveBeenCalled()
    expect(authFailure).not.toHaveBeenCalled()
    expect(impersonationExpired).not.toHaveBeenCalled()
    log.mockRestore()
  })

  it('still refreshes a genuine session 401 and replays the request once', async () => {
    const authFailure = vi.fn()
    setAuthFailureHandler(authFailure)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    let attempt = 0
    const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => {
      if (++attempt === 1) throw unauthorized(config)
      return { data: { id: 1 }, status: 200, statusText: 'OK', headers: {}, config }
    }) as AxiosAdapter
    apiClient.defaults.adapter = adapter

    await expect(apiClient.get('/members/me')).resolves.toMatchObject({ status: 200 })

    expect(refresh).toHaveBeenCalledOnce()
    expect(adapter).toHaveBeenCalledTimes(2)
    expect(authFailure).not.toHaveBeenCalled()
  })

  it('still expires an impersonation session once for genuine concurrent 401 responses', async () => {
    const authFailure = vi.fn()
    const impersonationExpired = vi.fn()
    setAuthFailureHandler(authFailure)
    setImpersonationHandlers(() => true, impersonationExpired)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    apiClient.defaults.adapter = vi.fn(async (config) => { throw unauthorized(config) }) as AxiosAdapter

    await Promise.allSettled([apiClient.get('/members/me'), apiClient.get('/todos/board')])

    expect(impersonationExpired).toHaveBeenCalledOnce()
    expect(refresh).not.toHaveBeenCalled()
    expect(authFailure).not.toHaveBeenCalled()
  })

  it('lets the auth store handle status 401 without interceptor refresh or redirect', async () => {
    const authFailure = vi.fn()
    setAuthFailureHandler(authFailure)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    apiClient.defaults.adapter = vi.fn(async (config) => {
      throw unauthorized(config)
    }) as AxiosAdapter

    await expect(apiClient.get('/auth/status')).rejects.toMatchObject({
      response: { status: 401 },
    })

    expect(refresh).not.toHaveBeenCalled()
    expect(authFailure).not.toHaveBeenCalled()
  })

  it('marks every concurrent 401 request before its single replay', async () => {
    let finishRefresh: (() => void) | undefined
    const refresh = vi.spyOn(axios, 'post').mockImplementation(() => new Promise((resolve) => {
      finishRefresh = () => resolve({ data: {} })
    }))
    const attempts = new Map<string, number>()
    const replayRetryFlags: Array<boolean | undefined> = []
    apiClient.defaults.adapter = vi.fn(async (config) => {
      const url = config.url ?? ''
      const attempt = (attempts.get(url) ?? 0) + 1
      attempts.set(url, attempt)
      if (attempt === 1) throw unauthorized(config)
      replayRetryFlags.push((config as InternalAxiosRequestConfig & { _retry?: boolean })._retry)
      return {
        data: {},
        status: 200,
        statusText: 'OK',
        headers: {},
        config,
      }
    }) as AxiosAdapter

    const first = apiClient.get('/members/me')
    await vi.waitFor(() => expect(refresh).toHaveBeenCalledTimes(1))
    const second = apiClient.get('/todos')
    await vi.waitFor(() => expect(attempts.get('/todos')).toBe(1))
    finishRefresh?.()

    await expect(Promise.all([first, second])).resolves.toHaveLength(2)
    expect(refresh).toHaveBeenCalledTimes(1)
    expect(replayRetryFlags).toEqual([true, true])
  })

  it('reports auth failure once when concurrent requests remain unauthorized after refresh', async () => {
    const authFailure = vi.fn()
    setAuthFailureHandler(authFailure)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    const attempts = new Map<string, number>()
    apiClient.defaults.adapter = vi.fn(async (config) => {
      const url = config.url ?? ''
      attempts.set(url, (attempts.get(url) ?? 0) + 1)
      throw unauthorized(config)
    }) as AxiosAdapter

    const requests = [
      apiClient.get('/members/me'),
      apiClient.get('/todos'),
      apiClient.get('/notifications'),
    ]

    await expect(Promise.all(requests)).rejects.toMatchObject({ response: { status: 401 } })
    await Promise.allSettled(requests)

    expect(refresh).toHaveBeenCalledTimes(1)
    expect(attempts.get('/members/me')).toBe(2)
    expect(attempts.get('/todos')).toBe(2)
    expect(attempts.get('/notifications')).toBe(2)
    expect(authFailure).toHaveBeenCalledTimes(1)
  })

  it.each([
    [{ code: 'ERR_NETWORK' }, 'offline'],
    [{ code: 'ECONNABORTED' }, 'timeout'],
    [{ response: { status: 503 } }, 'server error'],
  ])('allows a later request to retry refresh after a transient %s (%s)', async (refreshError, _label) => {
    const refresh = vi.spyOn(axios, 'post')
      .mockRejectedValueOnce(refreshError)
      .mockResolvedValueOnce({ data: {} })
    const attempts = new Map<string, number>()
    apiClient.defaults.adapter = vi.fn(async (config) => {
      const url = config.url ?? ''
      const attempt = (attempts.get(url) ?? 0) + 1
      attempts.set(url, attempt)
      if (attempt === 1) throw unauthorized(config)
      return {
        data: {},
        status: 200,
        statusText: 'OK',
        headers: {},
        config,
      }
    }) as AxiosAdapter

    await expect(apiClient.get('/members/me')).rejects.toBe(refreshError)
    await expect(apiClient.get('/todos')).resolves.toMatchObject({ status: 200 })

    expect(refresh).toHaveBeenCalledTimes(2)
  })

  describe('admin API client', () => {
    const originalAdminAdapter = adminApiClient.defaults.adapter
    const ok = (config: InternalAxiosRequestConfig) => ({ data: {}, status: 200, statusText: 'OK', headers: {}, config })

    afterEach(() => {
      adminApiClient.defaults.adapter = originalAdminAdapter
    })

    it('talks to the admin API base path with cookies', () => {
      expect(adminApiClient.defaults.baseURL).toBe('/admin/api')
      expect(adminApiClient.defaults.withCredentials).toBe(true)
    })

    it('refreshes an expired session and replays the admin request once', async () => {
      const authFailure = vi.fn()
      setAuthFailureHandler(authFailure)
      const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
      let attempt = 0
      const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => {
        if (++attempt === 1) throw unauthorized(config)
        return ok(config)
      }) as AxiosAdapter
      adminApiClient.defaults.adapter = adapter

      await expect(adminApiClient.get('/members')).resolves.toMatchObject({ status: 200 })

      expect(refresh).toHaveBeenCalledExactlyOnceWith('/api/auth/refresh', {}, { withCredentials: true, timeout: 30000 })
      expect(adapter).toHaveBeenCalledTimes(2)
      expect(authFailure).not.toHaveBeenCalled()
    })

    it('shares one refresh with the main client when both expire together', async () => {
      const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
      const attempts = new Map<string, number>()
      const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => {
        const key = `${config.baseURL}${config.url}`
        const attempt = (attempts.get(key) ?? 0) + 1
        attempts.set(key, attempt)
        if (attempt === 1) throw unauthorized(config)
        return ok(config)
      }) as AxiosAdapter
      apiClient.defaults.adapter = adapter
      adminApiClient.defaults.adapter = adapter

      await expect(Promise.all([apiClient.get('/notifications/count'), adminApiClient.get('/reports')]))
        .resolves.toHaveLength(2)

      expect(refresh).toHaveBeenCalledTimes(1)
      expect(attempts.get('/admin/api/reports')).toBe(2)
      expect(attempts.get('/api/notifications/count')).toBe(2)
    })
  })
})

describe('api client refresh before expiry', () => {
  const originalAdapter = apiClient.defaults.adapter
  const documentStub = { cookie: '' }
  const ok = (config: InternalAxiosRequestConfig) => ({ data: {}, status: 200, statusText: 'OK', headers: {}, config })

  function setTokenExpiry(secondsLeft: number) {
    documentStub.cookie = `access_token_expires_at=${Math.floor(Date.now() / 1000) + secondsLeft}`
  }

  function mockRefresh() {
    return vi.spyOn(axios, 'post').mockImplementation(async () => {
      setTokenExpiry(1800)
      return { data: {} }
    })
  }

  beforeEach(() => {
    resetRefreshState()
    setAuthFailureHandler(vi.fn())
    setImpersonationHandlers(() => false, vi.fn())
    setSessionChecker(() => true)
    vi.stubGlobal('document', documentStub)
    setTokenExpiry(-10)
  })

  afterEach(() => {
    apiClient.defaults.adapter = originalAdapter
    setImpersonationHandlers(() => false, vi.fn())
    setSessionChecker(() => false)
    vi.unstubAllGlobals()
    vi.restoreAllMocks()
  })

  it('refreshes once before concurrent requests are sent', async () => {
    let finishRefresh: (() => void) | undefined
    const refresh = vi.spyOn(axios, 'post').mockImplementation(() => new Promise((resolve) => {
      finishRefresh = () => {
        setTokenExpiry(1800)
        resolve({ data: {} })
      }
    }))
    const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => ok(config)) as AxiosAdapter
    apiClient.defaults.adapter = adapter

    const requests = Promise.all([apiClient.get('/schedules'), apiClient.get('/duty')])
    await vi.waitFor(() => expect(refresh).toHaveBeenCalled())
    expect(adapter).not.toHaveBeenCalled()
    finishRefresh?.()

    await expect(requests).resolves.toHaveLength(2)
    expect(refresh).toHaveBeenCalledExactlyOnceWith('/api/auth/refresh', {}, { withCredentials: true, timeout: 30000 })
    expect(adapter).toHaveBeenCalledTimes(2)
  })

  it('refreshes before a one-time request that a 401 could not replay', async () => {
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.post('/members/me/deletion', {})

    expect(refresh).toHaveBeenCalledOnce()
  })

  it('sends the request directly while the token stays valid', async () => {
    setTokenExpiry(600)
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.get('/schedules')

    expect(refresh).not.toHaveBeenCalled()
  })

  it.each([
    '/auth/token', '/auth/status', '/auth/refresh', '/auth/logout', '/auth/restore', '/auth/impersonate/3',
  ])('leaves the session endpoint %s alone', async (url) => {
    const refresh = mockRefresh()
    const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => ok(config)) as AxiosAdapter
    apiClient.defaults.adapter = adapter

    await apiClient.request({ url, method: 'post' })

    expect(refresh).not.toHaveBeenCalled()
    expect(adapter).toHaveBeenCalledOnce()
  })

  it.each([
    ['get', '/auth/refresh-tokens'], ['delete', '/auth/refresh-tokens/3'], ['delete', '/auth/refresh-tokens/others'],
  ])('refreshes before the signed-in device request %s %s', async (method, url) => {
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.request({ url, method })

    expect(refresh).toHaveBeenCalledOnce()
  })

  it('does not swap an impersonated session for the original account', async () => {
    setImpersonationHandlers(() => true, vi.fn())
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.get('/schedules')

    expect(refresh).not.toHaveBeenCalled()
  })

  it.each([
    ['is active', 30_000, 0],
    ['has ended', -1, 1],
  ])('checks whether an impersonation started in another window %s', async (_label, msLeft, refreshes) => {
    vi.stubGlobal('localStorage', {
      getItem: (key: string) => key === 'dp-impersonation-expires' ? String(Date.now() + msLeft) : null,
    })
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.get('/schedules')

    expect(refresh).toHaveBeenCalledTimes(refreshes)
  })

  it('switches the account only after a running refresh has finished', async () => {
    const events: (string | undefined)[] = []
    let finishRefresh: (() => void) | undefined
    vi.spyOn(axios, 'post').mockImplementation(() => new Promise((resolve) => {
      finishRefresh = () => {
        events.push('refreshed')
        setTokenExpiry(1800)
        resolve({ data: {} })
      }
    }))
    apiClient.defaults.adapter = vi.fn(async (config) => {
      events.push(config.url)
      return ok(config)
    }) as AxiosAdapter

    const request = apiClient.get('/schedules')
    await vi.waitFor(() => expect(finishRefresh).toBeDefined())
    const accountSwitch = authApi.impersonate(3)
    await new Promise(resolve => setTimeout(resolve))
    finishRefresh?.()
    await Promise.all([request, accountSwitch])

    expect(events[0]).toBe('refreshed')
    expect(events).toContain('/auth/impersonate/3')
  })

  it('does not start a refresh while the account is being switched', async () => {
    const refresh = mockRefresh()
    let finishSwitch: (() => void) | undefined
    apiClient.defaults.adapter = vi.fn((config: InternalAxiosRequestConfig) => {
      if (config.url !== '/auth/impersonate/3') return Promise.resolve(ok(config))
      return new Promise((resolve) => { finishSwitch = () => resolve(ok(config)) })
    }) as AxiosAdapter

    const accountSwitch = authApi.impersonate(3)
    await vi.waitFor(() => expect(finishSwitch).toBeDefined())
    await apiClient.get('/schedules')
    const refreshesDuringSwitch = refresh.mock.calls.length
    finishSwitch?.()
    await accountSwitch
    await apiClient.get('/schedules')

    expect(refreshesDuringSwitch).toBe(0)
    expect(refresh).toHaveBeenCalledOnce()
  })

  it('does not renew a session the app has not confirmed', async () => {
    setSessionChecker(() => false)
    const refresh = mockRefresh()
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await apiClient.get('/public/banned-words')

    expect(refresh).not.toHaveBeenCalled()
  })

  it('ends the session without sending the requests when the refresh is rejected', async () => {
    const authFailure = vi.fn()
    setAuthFailureHandler(authFailure)
    const refreshError = { response: { status: 401 } }
    const refresh = vi.spyOn(axios, 'post').mockRejectedValue(refreshError)
    const adapter = vi.fn(async (config: InternalAxiosRequestConfig) => ok(config)) as AxiosAdapter
    apiClient.defaults.adapter = adapter

    const results = await Promise.allSettled([apiClient.get('/schedules'), apiClient.get('/duty')])

    expect(results.map(result => result.status === 'rejected' && result.reason)).toEqual([refreshError, refreshError])
    expect(refresh).toHaveBeenCalledOnce()
    expect(adapter).not.toHaveBeenCalled()
    expect(authFailure).toHaveBeenCalledOnce()

    await apiClient.get('/schedules')
    expect(refresh).toHaveBeenCalledOnce()
  })

  it.each([
    [{ code: 'ERR_NETWORK' }, 'offline'],
    [{ code: 'ECONNABORTED' }, 'timeout'],
    [{ response: { status: 503 } }, 'server error'],
  ])('still sends the request after a transient refresh failure %s (%s)', async (refreshError, _label) => {
    const authFailure = vi.fn()
    setAuthFailureHandler(authFailure)
    vi.spyOn(axios, 'post').mockRejectedValue(refreshError)
    apiClient.defaults.adapter = vi.fn(async (config) => ok(config)) as AxiosAdapter

    await expect(apiClient.get('/schedules')).resolves.toMatchObject({ status: 200 })

    expect(authFailure).not.toHaveBeenCalled()
  })

  it('does not refresh again before the replay of a 401', async () => {
    setTokenExpiry(600)
    const refresh = vi.spyOn(axios, 'post').mockImplementation(async () => {
      setTokenExpiry(-10)
      return { data: {} }
    })
    let attempt = 0
    apiClient.defaults.adapter = vi.fn(async (config) => {
      if (++attempt === 1) throw unauthorized(config)
      return ok(config)
    }) as AxiosAdapter

    await expect(apiClient.get('/schedules')).resolves.toMatchObject({ status: 200 })

    expect(refresh).toHaveBeenCalledOnce()
  })

  it('falls back to refreshing on 401 when the device clock runs ahead', async () => {
    vi.resetModules()
    const client = await import('./client')
    client.setSessionChecker(() => true)
    const refresh = vi.spyOn(axios, 'post').mockResolvedValue({ data: {} })
    let unauthorizedOnce = false
    client.default.defaults.adapter = vi.fn(async (config) => {
      if (unauthorizedOnce) {
        unauthorizedOnce = false
        throw unauthorized(config)
      }
      return ok(config)
    }) as AxiosAdapter

    await client.default.get('/schedules')
    await client.default.get('/duty')
    expect(refresh).toHaveBeenCalledTimes(1)

    unauthorizedOnce = true
    await expect(client.default.get('/todos')).resolves.toMatchObject({ status: 200 })
    expect(refresh).toHaveBeenCalledTimes(2)
  })
})
