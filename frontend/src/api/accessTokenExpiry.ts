const COOKIE_PREFIX = 'access_token_expires_at='
const REFRESH_MARGIN_MS = 60_000

/** The token itself is HttpOnly, so the server publishes only its expiry (epoch seconds) here. */
function readExpiryCookie(): string | null {
  const cookie = document.cookie.split('; ').find(entry => entry.startsWith(COOKIE_PREFIX))
  return cookie === undefined ? null : cookie.slice(COOKIE_PREFIX.length)
}

/** The cookie lives as long as the refresh token, not the access token. */
export function hasRefreshableSession(): boolean {
  return readExpiryCookie() !== null
}

export function isAccessTokenExpiring(): boolean {
  const expiresAt = readExpiryCookie()
  if (expiresAt === null) return false
  // Negated so that an unreadable value (NaN) counts as expiring.
  return !(Number(expiresAt) * 1000 - Date.now() > REFRESH_MARGIN_MS)
}
