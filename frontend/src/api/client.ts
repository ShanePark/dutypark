import axios, {
  type AxiosInstance,
  type AxiosError,
  type InternalAxiosRequestConfig,
} from 'axios'
import type { ApiError } from '@/types'
import { isAccessTokenExpiring } from './accessTokenExpiry'
import { isImpersonatedInAnyWindow } from './impersonationExpiry'
import { shouldSkipUnauthorizedRefresh } from './unauthorizedRetryPolicy'

type SessionRequestConfig = InternalAxiosRequestConfig & { _retry?: boolean }

const SESSION_ENDPOINTS = [
  '/auth/token',
  '/auth/login',
  '/auth/status',
  '/auth/refresh',
  '/auth/logout',
  '/auth/restore',
  '/auth/impersonate',
]

let refreshPromise: Promise<void> | null = null
let refreshFailed = false
let isSwitchingAccount = false
let deviceClockUnreliable = false
let authFailureHandled = false
let impersonationExpiredHandled = false

let onAuthFailure: (() => void) | null = null

let hasConfirmedSession: (() => boolean) | null = null

let isImpersonatingChecker: (() => boolean) | null = null

let onImpersonationExpired: (() => void) | null = null

export function setAuthFailureHandler(handler: () => void) {
  onAuthFailure = handler
}

export function setSessionChecker(checker: () => boolean) {
  hasConfirmedSession = checker
}

export function setImpersonationHandlers(
  checker: () => boolean,
  onExpired: () => void
) {
  isImpersonatingChecker = checker
  onImpersonationExpired = onExpired
}

export function resetRefreshState() {
  refreshFailed = false
  authFailureHandled = false
  impersonationExpiredHandled = false
}

function handleAuthFailureOnce() {
  if (authFailureHandled || !onAuthFailure) return
  authFailureHandled = true
  onAuthFailure()
}

function isSessionEndpoint(url: string | undefined): boolean {
  const path = url?.split('?', 1)[0]
  // Whole segments only: `/auth/refresh-tokens` is an ordinary request.
  return SESSION_ENDPOINTS.some(endpoint => path === endpoint || path?.startsWith(`${endpoint}/`))
}

function isTransientError(error: unknown): boolean {
  const { code, response } = error as AxiosError
  return code === 'ERR_NETWORK' || !response || response.status >= 500
}

function refreshSession(): Promise<void> {
  refreshPromise ??= requestRefresh().finally(() => {
    refreshPromise = null
  })
  return refreshPromise
}

async function requestRefresh(): Promise<void> {
  try {
    await axios.post(
      '/api/auth/refresh',
      {},
      {
        withCredentials: true,
        timeout: 30000,
      }
    )
    refreshFailed = false
  } catch (error) {
    // Keep session when server is down or returning 5xx
    if (!isTransientError(error)) {
      // Mark refresh as failed to prevent infinite loops
      refreshFailed = true
      handleAuthFailureOnce()
    }
    throw error
  }
}

/** A refresh returns the original account's token, so finishing after the switch would undo it. */
export async function withoutConcurrentRefresh<T>(switchAccount: () => Promise<T>): Promise<T> {
  isSwitchingAccount = true
  try {
    await refreshPromise?.catch(() => {})
    return await switchAccount()
  } finally {
    isSwitchingAccount = false
  }
}

/**
 * Endpoints open to guests answer an expired token with guest data instead of a 401, so waiting
 * for the 401 would miss them. Until the app has confirmed a session, a rejected refresh must not
 * send a visitor of a public page to the login.
 */
async function refreshExpiringSession(config: SessionRequestConfig): Promise<void> {
  if (
    config._retry ||
    refreshFailed ||
    deviceClockUnreliable ||
    isSessionEndpoint(config.url) ||
    !hasConfirmedSession?.() ||
    // The refresh token belongs to the original account.
    isSwitchingAccount ||
    isImpersonatingChecker?.() ||
    isImpersonatedInAnyWindow() ||
    !isAccessTokenExpiring()
  ) {
    return
  }

  try {
    await refreshSession()
    // A new token that already looks expired means the device clock runs ahead.
    deviceClockUnreliable = isAccessTokenExpiring()
  } catch (error) {
    if (!isTransientError(error)) throw error
  }
}

/**
 * Every client shares the refresh state above, so concurrent 401s from the
 * user and admin APIs still trigger a single refresh.
 */
function createSessionClient(baseURL: string): AxiosInstance {
  const client = axios.create({
    baseURL,
    timeout: 30000,
    headers: {
      'Content-Type': 'application/json',
    },
    withCredentials: true,
  })

  client.interceptors.request.use(async (config) => {
    if (config.data instanceof FormData) {
      delete config.headers['Content-Type']
    }

    await refreshExpiringSession(config)
    return config
  })

  client.interceptors.response.use((response) => response, (error) => handleResponseError(client, error))
  return client
}

async function handleResponseError(client: AxiosInstance, error: AxiosError<ApiError>) {
  const originalRequest = error.config as SessionRequestConfig

  const isAuthEndpoint = shouldSkipUnauthorizedRefresh(originalRequest?.method, originalRequest?.url) ||
                         isSessionEndpoint(originalRequest?.url)

  if (error.response?.status === 401 && originalRequest) {
    // A replay that is still unauthorized cannot be recovered by refreshing again.
    if (originalRequest._retry) {
      refreshFailed = true
      handleAuthFailureOnce()
      return Promise.reject(error)
    }

    if (isAuthEndpoint) {
      return Promise.reject(error)
    }

    if (isImpersonatingChecker?.()) {
      if (onImpersonationExpired && !impersonationExpiredHandled) {
        impersonationExpiredHandled = true
        onImpersonationExpired()
      }
      return Promise.reject(error)
    }

    if (refreshFailed) {
      return Promise.reject(error)
    }

    // One replay only, or another 401 could loop.
    originalRequest._retry = true
    await refreshSession()
    return client(originalRequest)
  }

  if (error.response?.status === 403) {
    console.error('Access denied')
  }

  return Promise.reject(error)
}

const apiClient = createSessionClient('/api')

export const adminApiClient = createSessionClient('/admin/api')

export default apiClient
