import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { hasRefreshableSession, isAccessTokenExpiring } from './accessTokenExpiry'

const NOW = new Date('2026-12-22T00:00:00Z')

function cookieExpiringIn(seconds: number) {
  return `access_token_expires_at=${NOW.getTime() / 1000 + seconds}`
}

describe('access token expiry cookie', () => {
  const documentStub = { cookie: '' }

  beforeEach(() => {
    vi.useFakeTimers({ now: NOW })
    documentStub.cookie = ''
    vi.stubGlobal('document', documentStub)
  })

  afterEach(() => {
    vi.useRealTimers()
    vi.unstubAllGlobals()
  })

  it.each([
    ['', 'no cookies'],
    ['theme=dark; other_access_token_expires_at=1', 'only unrelated cookies'],
  ])('finds no session in "%s" (%s)', (cookie) => {
    documentStub.cookie = cookie

    expect(hasRefreshableSession()).toBe(false)
    expect(isAccessTokenExpiring()).toBe(false)
  })

  it.each([
    [1800, false],
    [61, false],
    [60, true],
    [0, true],
    [-3600, true],
  ])('with %i seconds left reports expiring %s', (seconds, expiring) => {
    documentStub.cookie = `theme=dark; ${cookieExpiringIn(seconds)}; lang=ko`

    expect(hasRefreshableSession()).toBe(true)
    expect(isAccessTokenExpiring()).toBe(expiring)
  })

  it.each(['', 'soon'])('treats the malformed value "%s" as an expiring session', (value) => {
    documentStub.cookie = `access_token_expires_at=${value}`

    expect(hasRefreshableSession()).toBe(true)
    expect(isAccessTokenExpiring()).toBe(true)
  })
})
